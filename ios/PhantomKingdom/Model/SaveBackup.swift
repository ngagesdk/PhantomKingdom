/*
 * Save backups on the Settings tab: export, restore (backup ZIP or an
 * N-Gage save.dat) and export for the N-Gage. A restore is first written to
 * a journal (save-restore.zip) and then applied, so an interruption leaves
 * either the old or the new save; an unfinished restore is completed
 * before the next game starts.
 *
 * The game runs in this process (GameHost) and the start screen is hidden
 * while it does, so the Android app's file lock is not needed; the
 * functions still refuse to run while a game is active.
 *
 * SPDX-License-Identifier: MIT
 */
import Foundation
import Security

struct SaveBackup {
    let paths: AppPaths
    let gameRunning: () -> Bool

    static let shared = SaveBackup(paths: .shared, gameRunning: { GameHost.shared.running })

    private func unlocked<T>(_ action: () throws -> T) throws -> T {
        if gameRunning() { throw SaveError("Close the game completely before managing saves.") }
        return try action()
    }

    var hasPending: Bool { FileManager.default.fileExists(atPath: paths.journal.path) }

    private func atomicWrite(_ data: Data, _ url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }

    private func recoverUnlocked() throws {
        guard hasPending else { return }
        let backup = try SaveArchive.read(try Data(contentsOf: paths.journal))
        try atomicWrite(backup.identity, paths.identity)
        try atomicWrite(backup.save, paths.save)
        try? FileManager.default.removeItem(at: paths.journal)
        if hasPending { throw SaveError("Could not finish the pending restore.") }
    }

    /** Completes an interrupted restore (also called before every game start). */
    func recover() throws { try unlocked { try recoverUnlocked() } }

    private func currentSave() throws -> SaveArchive {
        let fm = FileManager.default
        guard fm.fileExists(atPath: paths.save.path), fm.fileExists(atPath: paths.identity.path) else {
            throw SaveError("No save and N-Gage ID found. Save a game first.")
        }
        let save = try Data(contentsOf: paths.save)
        let identity = try Data(contentsOf: paths.identity)
        if save.count > PhoneSave.encryptedSize || identity.count > SaveArchive.identityLimit {
            throw SaveError("Save or N-Gage ID is too large.")
        }
        return try SaveArchive.validate(save, identity)
    }

    private func encryptedFor(_ archive: SaveArchive, _ targetImei: String) throws -> Data {
        let plain = try PhoneSave.isPhoneSave(archive.save)
            ? PhoneSave.decrypt(archive.save, imei: SaveArchive.identityImei(archive.identity))
            : archive.save
        var salt = [UInt8](repeating: 0, count: 4)
        if SecRandomCopyBytes(kSecRandomDefault, salt.count, &salt) != errSecSuccess {
            throw SaveError("Could not create a random salt.")
        }
        return try PhoneSave.encrypt(plain, imei: targetImei, salt: Data(salt))
    }

    /** The backup ZIP: the encrypted save with its salt and identity.cfg. */
    func exportData() throws -> Data {
        try unlocked {
            try recoverUnlocked()
            let archive = try currentSave()
            let encrypted = try encryptedFor(archive, try SaveArchive.identityImei(archive.identity))
            return SaveArchive(save: encrypted, identity: archive.identity).write()
        }
    }

    /** For the phone: save.dat (System/Apps/6RAH) and 101fd3dd.ini (System/Shareddata), the salt. */
    func exportPhoneData() throws -> Data {
        try unlocked {
            try recoverUnlocked()
            let archive = try currentSave()
            let encrypted = try encryptedFor(archive, try SaveArchive.identityImei(archive.identity))
            var zip = ZipWriter()
            zip.add("save.dat", encrypted.prefix(PhoneSave.phoneFileSize))
            zip.add("101fd3dd.ini", encrypted.suffix(4))
            return zip.finish()
        }
    }

    /** A file chosen in the file picker, at most 128 KB. */
    static func readSelection(_ url: URL) throws -> Data {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        var coordError: NSError?
        var result: Result<Data, Error> = .failure(SaveError("Cannot open the selected file."))
        NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: [], error: &coordError) { u in
            do {
                let h = try FileHandle(forReadingFrom: u)
                defer { try? h.close() }
                let d = try h.read(upToCount: 128 * 1024 + 1) ?? Data()
                result = d.count > 128 * 1024 ? .failure(SaveError("Backup entry is too large.")) : .success(d)
            } catch {
                result = .failure(SaveError("Cannot open the selected file."))
            }
        }
        if coordError != nil { throw SaveError("Cannot open the selected file.") }
        return try result.get()
    }

    func restore(_ archive: SaveArchive) throws {
        try unlocked {
            try recoverUnlocked()
            try atomicWrite(archive.write(), paths.journal)
            try recoverUnlocked()
        }
    }

    // MARK: - cloud save (CloudSave.swift)

    /** This device's save and N-Gage ID, or nil when there is no saved game yet. */
    func readLocal() throws -> SaveArchive? {
        try unlocked {
            try recoverUnlocked()
            let fm = FileManager.default
            if !fm.fileExists(atPath: paths.save.path) || !fm.fileExists(atPath: paths.identity.path) { return nil }
            return try currentSave()
        }
    }

    func localModified() -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: paths.save.path))?[.modificationDate] as? Date
    }

    enum SyncSource {
        case iCloud, phantomLink
        var backupName: String {
            switch self {
            case .iCloud: return "save-before-cloud.zip"
            case .phantomLink: return "save-before-phantomlink.zip"
            }
        }
    }

    /** Journal a replacement and retain the prior save separately for each service. */
    func replaceFromCloud(_ archive: SaveArchive, source: SyncSource = .iCloud) throws {
        try unlocked {
            try recoverUnlocked()
            let fm = FileManager.default
            if fm.fileExists(atPath: paths.save.path) && fm.fileExists(atPath: paths.identity.path) {
                let previous = SaveArchive(save: try Data(contentsOf: paths.save),
                                           identity: try Data(contentsOf: paths.identity))
                try atomicWrite(previous.write(), paths.state.appendingPathComponent(source.backupName))
            }
            try atomicWrite(archive.write(), paths.journal)
            try recoverUnlocked()
        }
    }
}
