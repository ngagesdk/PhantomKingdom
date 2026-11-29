/*
 * Save backups: save.dat together with identity.cfg (the N-Gage ID) in a
 * ZIP archive, and the checks shared with the N-Gage save import
 * (PhoneSave). The same format as the Android app's backups.
 *
 * SPDX-License-Identifier: MIT
 */
import Foundation

struct SaveError: Error, LocalizedError, Equatable {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

struct SaveArchive: Equatable {
    let save: Data
    let identity: Data

    static let saveSize = 0x2958
    static let identityLimit = 4096

    static func isZip(_ data: Data) -> Bool {
        data.count >= 4 && data.prefix(4) == Data([0x50, 0x4b, 0x03, 0x04])
    }

    /** An unencrypted save of the port: CRC-32 of the rest in its last four bytes (little-endian). */
    static func isPlainSave(_ save: Data) -> Bool {
        guard save.count == saveSize else { return false }
        let body = save.prefix(saveSize - 4)
        let tail = Array(save.suffix(4))
        let stored = UInt32(tail[0]) | UInt32(tail[1]) << 8 | UInt32(tail[2]) << 16 | UInt32(tail[3]) << 24
        return zipCRC32(Data(body)) == stored
    }

    @discardableResult
    static func validate(_ save: Data, _ identity: Data) throws -> SaveArchive {
        if save.count != saveSize && save.count != saveSize + 4 { throw SaveError("Invalid save size.") }
        if save.count == saveSize && !isPlainSave(save) { throw SaveError("The save checksum is invalid.") }
        _ = try identityImei(identity)
        return SaveArchive(save: save, identity: identity)
    }

    /** The IMEI in identity.cfg: exactly one imei= line, 15 digits, valid check digit. */
    static func identityImei(_ identity: Data) throws -> String {
        if identity.count > identityLimit { throw SaveError("Identity file is too large.") }
        let text = String(decoding: identity, as: UTF8.self)
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "\n" || $0 == "\r" })
        let ids = lines.filter { $0.hasPrefix("imei=") }
        guard ids.count == 1 else { throw SaveError("Invalid N-Gage ID.") }
        let imei = String(ids[0].dropFirst(5))
        let digits = imei.unicodeScalars.compactMap { $0.value >= 48 && $0.value <= 57 ? Int($0.value - 48) : nil }
        guard imei.unicodeScalars.count == 15, digits.count == 15 else { throw SaveError("Invalid N-Gage ID.") }
        var sum = 0
        for (i, d) in digits.enumerated() {
            let n = d * ((i < 14 && i % 2 == 1) ? 2 : 1)
            sum += n > 9 ? n - 9 : n
        }
        if sum % 10 != 0 { throw SaveError("Invalid N-Gage ID check digit.") }
        return imei
    }

    /** A backup to restore: it must hold an encrypted save that matches its N-Gage ID. */
    static func readImport(_ data: Data) throws -> SaveArchive {
        let archive = try read(data)
        if !PhoneSave.isPhoneSave(archive.save) { throw SaveError("The backup does not contain an encrypted save.") }
        _ = try PhoneSave.decrypt(archive.save, imei: try identityImei(archive.identity))
        return archive
    }

    static func read(_ data: Data) throws -> SaveArchive {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("backup-\(UUID().uuidString).zip")
        try data.write(to: tmp)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let zip: ZipReader
        do { zip = try ZipReader(url: tmp) } catch { throw SaveError("The backup is not a valid ZIP archive.") }
        var save: Data?
        var identity: Data?
        for entry in zip.entries {
            switch entry.name {
            case "save.dat":
                if save != nil || entry.isDirectory { throw SaveError("Duplicate save entry.") }
                save = try readEntry(zip, entry, limit: saveSize + 4)
            case "identity.cfg":
                if identity != nil || entry.isDirectory { throw SaveError("Duplicate identity entry.") }
                identity = try readEntry(zip, entry, limit: identityLimit)
            default:
                throw SaveError("Unexpected backup entry: \(entry.name)")
            }
        }
        guard let s = save else { throw SaveError("Backup has no save.") }
        guard let i = identity else { throw SaveError("Backup has no N-Gage ID.") }
        return try validate(s, i)
    }

    private static func readEntry(_ zip: ZipReader, _ entry: ZipEntry, limit: Int) throws -> Data {
        do {
            return try zip.data(entry, limit: limit)
        } catch let e as ZipError {
            throw SaveError(e.message)
        }
    }

    func write() -> Data {
        var zip = ZipWriter()
        zip.add("save.dat", save)
        zip.add("identity.cfg", identity)
        return zip.finish()
    }
}
