/*
 * ZIP archives: a reader for the game data import (central directory,
 * stored and deflated entries, ZIP64, UTF-8 or code page 437 names) and a
 * writer for the small save backups (stored entries). Inflating and the
 * CRC-32 use the system zlib.
 *
 * SPDX-License-Identifier: MIT
 */
import Foundation

struct ZipError: Error, LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

func zipCRC32(_ data: Data, initial: UInt32 = 0) -> UInt32 {
    data.withUnsafeBytes { raw -> UInt32 in
        guard let base = raw.bindMemory(to: Bytef.self).baseAddress, raw.count > 0 else { return initial }
        var crc = uLong(initial)
        var offset = 0
        while offset < raw.count { // zlib takes 32-bit lengths
            let n = min(raw.count - offset, 1 << 30)
            crc = crc32(crc, base + offset, uInt(n))
            offset += n
        }
        return UInt32(truncatingIfNeeded: crc)
    }
}

/** Little-endian reads from a byte buffer. */
private extension Data {
    func u16(_ at: Int) -> Int {
        Int(self[startIndex + at]) | Int(self[startIndex + at + 1]) << 8
    }
    func u32(_ at: Int) -> UInt64 {
        var v: UInt64 = 0
        for i in 0..<4 { v |= UInt64(self[startIndex + at + i]) << (8 * UInt64(i)) }
        return v
    }
    func u64(_ at: Int) -> UInt64 {
        var v: UInt64 = 0
        for i in 0..<8 { v |= UInt64(self[startIndex + at + i]) << (8 * UInt64(i)) }
        return v
    }
}

/** DOS code page 437, used by older Windows tools for entry names. */
private let cp437High: [Character] = ([
    0x00C7, 0x00FC, 0x00E9, 0x00E2, 0x00E4, 0x00E0, 0x00E5, 0x00E7,
    0x00EA, 0x00EB, 0x00E8, 0x00EF, 0x00EE, 0x00EC, 0x00C4, 0x00C5,
    0x00C9, 0x00E6, 0x00C6, 0x00F4, 0x00F6, 0x00F2, 0x00FB, 0x00F9,
    0x00FF, 0x00D6, 0x00DC, 0x00A2, 0x00A3, 0x00A5, 0x20A7, 0x0192,
    0x00E1, 0x00ED, 0x00F3, 0x00FA, 0x00F1, 0x00D1, 0x00AA, 0x00BA,
    0x00BF, 0x2310, 0x00AC, 0x00BD, 0x00BC, 0x00A1, 0x00AB, 0x00BB,
    0x2591, 0x2592, 0x2593, 0x2502, 0x2524, 0x2561, 0x2562, 0x2556,
    0x2555, 0x2563, 0x2551, 0x2557, 0x255D, 0x255C, 0x255B, 0x2510,
    0x2514, 0x2534, 0x252C, 0x251C, 0x2500, 0x253C, 0x255E, 0x255F,
    0x255A, 0x2554, 0x2569, 0x2566, 0x2560, 0x2550, 0x256C, 0x2567,
    0x2568, 0x2564, 0x2565, 0x2559, 0x2558, 0x2552, 0x2553, 0x256B,
    0x256A, 0x2518, 0x250C, 0x2588, 0x2584, 0x258C, 0x2590, 0x2580,
    0x03B1, 0x00DF, 0x0393, 0x03C0, 0x03A3, 0x03C3, 0x00B5, 0x03C4,
    0x03A6, 0x0398, 0x03A9, 0x03B4, 0x221E, 0x03C6, 0x03B5, 0x2229,
    0x2261, 0x00B1, 0x2265, 0x2264, 0x2320, 0x2321, 0x00F7, 0x2248,
    0x00B0, 0x2219, 0x00B7, 0x221A, 0x207F, 0x00B2, 0x25A0, 0x00A0,
] as [UInt32]).map { Character(UnicodeScalar($0)!) }

func decodeZipName(_ bytes: Data, utf8Flag: Bool) -> String {
    if utf8Flag || !bytes.contains(where: { $0 >= 0x80 }) {
        return String(decoding: bytes, as: UTF8.self)
    }
    if let s = String(data: bytes, encoding: .utf8) {
        return s
    }
    return String(bytes.map { $0 < 0x80 ? Character(UnicodeScalar($0)) : cp437High[Int($0) - 0x80] })
}

struct ZipEntry {
    let name: String
    let isDirectory: Bool
    let method: Int
    let crc: UInt32
    let compressedSize: UInt64
    let size: UInt64
    let localHeaderOffset: UInt64
}

/** Reads a ZIP file from disk without loading it into memory. */
final class ZipReader {
    let entries: [ZipEntry]
    private let handle: FileHandle
    private let fileSize: UInt64

    init(url: URL) throws {
        let h = try FileHandle(forReadingFrom: url)
        let size = try h.seekToEnd()
        let list = try ZipReader.readDirectory(h, size)
        handle = h
        fileSize = size
        entries = list
    }

    deinit { try? handle.close() }

    private static func read(_ h: FileHandle, at offset: UInt64, count: Int) throws -> Data {
        try h.seek(toOffset: offset)
        let d = try h.read(upToCount: count) ?? Data()
        if d.count != count { throw ZipError("The archive is truncated.") }
        return d
    }

    private static func readDirectory(_ h: FileHandle, _ size: UInt64) throws -> [ZipEntry] {
        guard size >= 22 else { throw ZipError("The archive is empty or not a ZIP file.") }
        // end of central directory: the last 22 bytes plus up to 64 KB of comment
        let tailSize = Int(min(size, 22 + 0xFFFF))
        let tailStart = size - UInt64(tailSize)
        let tail = try read(h, at: tailStart, count: tailSize)
        var eocd = -1
        var i = tailSize - 22
        while i >= 0 {
            if tail[i] == 0x50 && tail[i + 1] == 0x4b && tail[i + 2] == 0x05 && tail[i + 3] == 0x06 {
                eocd = i
                break
            }
            i -= 1
        }
        if eocd < 0 { throw ZipError("The archive is empty or not a ZIP file.") }
        var count = UInt64(tail.u16(eocd + 10))
        var cdSize = tail.u32(eocd + 12)
        var cdOffset = tail.u32(eocd + 16)
        if count == 0xFFFF || cdSize == 0xFFFF_FFFF || cdOffset == 0xFFFF_FFFF {
            // ZIP64 end of central directory locator, just before the record above
            let loc = eocd - 20
            guard loc >= 0, tail.u32(loc) == 0x0706_4b50 else { throw ZipError("The ZIP64 directory is missing.") }
            let recOffset = tail.u64(loc + 8)
            let rec = try read(h, at: recOffset, count: 56)
            guard rec.u32(0) == 0x0606_4b50 else { throw ZipError("The ZIP64 directory is damaged.") }
            count = rec.u64(32)
            cdSize = rec.u64(40)
            cdOffset = rec.u64(48)
        }
        if count == 0 { throw ZipError("The archive is empty or not a ZIP file.") }
        guard cdOffset + cdSize <= size, cdSize < 512 * 1024 * 1024 else { throw ZipError("The archive directory is damaged.") }
        let cd = try read(h, at: cdOffset, count: Int(cdSize))
        var entries: [ZipEntry] = []
        var p = 0
        for _ in 0..<count {
            guard p + 46 <= cd.count, cd.u32(p) == 0x0201_4b50 else { throw ZipError("The archive directory is damaged.") }
            let flags = cd.u16(p + 8)
            let method = cd.u16(p + 10)
            let crc = UInt32(cd.u32(p + 16))
            var csize = cd.u32(p + 20)
            var usize = cd.u32(p + 24)
            let nameLen = cd.u16(p + 28)
            let extraLen = cd.u16(p + 30)
            let commentLen = cd.u16(p + 32)
            var offset = cd.u32(p + 42)
            guard p + 46 + nameLen + extraLen + commentLen <= cd.count else { throw ZipError("The archive directory is damaged.") }
            let nameBytes = cd.subdata(in: (cd.startIndex + p + 46)..<(cd.startIndex + p + 46 + nameLen))
            // ZIP64 extended information: the fields that are 0xFFFFFFFF above, in this order
            var e = p + 46 + nameLen
            let extraEnd = e + extraLen
            while e + 4 <= extraEnd {
                let id = cd.u16(e)
                let len = cd.u16(e + 2)
                if id == 0x0001 {
                    var q = e + 4
                    if usize == 0xFFFF_FFFF, q + 8 <= e + 4 + len { usize = cd.u64(q); q += 8 }
                    if csize == 0xFFFF_FFFF, q + 8 <= e + 4 + len { csize = cd.u64(q); q += 8 }
                    if offset == 0xFFFF_FFFF, q + 8 <= e + 4 + len { offset = cd.u64(q); q += 8 }
                }
                e += 4 + len
            }
            let name = decodeZipName(nameBytes, utf8Flag: flags & 0x0800 != 0)
            if flags & 0x0001 != 0 {
                throw ZipError("The archive is encrypted. Create it again without a password.")
            }
            entries.append(ZipEntry(name: name, isDirectory: name.hasSuffix("/") || name.hasSuffix("\\"),
                                    method: method, crc: crc, compressedSize: csize, size: usize,
                                    localHeaderOffset: offset))
            p += 46 + nameLen + extraLen + commentLen
        }
        return entries
    }

    /**
     * Writes an entry to out, calling progress with the number of bytes
     * written for every chunk; progress may throw to stop.
     */
    func extract(_ entry: ZipEntry, to out: FileHandle, progress: (Int) throws -> Void) throws {
        let header = try ZipReader.read(handle, at: entry.localHeaderOffset, count: 30)
        guard header.u32(0) == 0x0403_4b50 else { throw ZipError("The archive is damaged (\(entry.name)).") }
        let dataStart = entry.localHeaderOffset + 30 + UInt64(header.u16(26)) + UInt64(header.u16(28))
        guard dataStart + entry.compressedSize <= fileSize else { throw ZipError("The archive is truncated (\(entry.name)).") }
        try handle.seek(toOffset: dataStart)
        var remaining = entry.compressedSize
        var crc: UInt32 = 0
        var written: UInt64 = 0
        let chunk = 64 * 1024

        func emit(_ d: Data) throws {
            if d.isEmpty { return }
            written += UInt64(d.count)
            if written > entry.size { throw ZipError("The archive is damaged (\(entry.name)).") }
            crc = zipCRC32(d, initial: crc)
            try out.write(contentsOf: d)
            try progress(d.count)
        }

        switch entry.method {
        case 0:
            while remaining > 0 {
                let n = Int(min(remaining, UInt64(chunk)))
                guard let d = try handle.read(upToCount: n), d.count == n else {
                    throw ZipError("The archive is truncated (\(entry.name)).")
                }
                remaining -= UInt64(n)
                try emit(d)
            }
        case 8:
            var stream = z_stream()
            guard inflateInit2_(&stream, -MAX_WBITS, zlibVersion(), Int32(MemoryLayout<z_stream>.size)) == Z_OK else {
                throw ZipError("Could not start decompressing.")
            }
            defer { inflateEnd(&stream) }
            var outBuf = [UInt8](repeating: 0, count: chunk)
            var finished = false
            while !finished {
                // the input ran out before the end of the deflate stream
                guard remaining > 0 else { throw ZipError("The archive is damaged (\(entry.name)).") }
                let n = Int(min(remaining, UInt64(chunk)))
                guard var input = try handle.read(upToCount: n), input.count == n else {
                    throw ZipError("The archive is truncated (\(entry.name)).")
                }
                remaining -= UInt64(n)
                try input.withUnsafeMutableBytes { (inRaw: UnsafeMutableRawBufferPointer) in
                    stream.next_in = inRaw.bindMemory(to: Bytef.self).baseAddress
                    stream.avail_in = uInt(inRaw.count)
                    repeat {
                        var status: Int32 = Z_OK
                        let produced: Int = outBuf.withUnsafeMutableBufferPointer { outPtr in
                            stream.next_out = outPtr.baseAddress
                            stream.avail_out = uInt(chunk)
                            status = inflate(&stream, Z_NO_FLUSH)
                            return chunk - Int(stream.avail_out)
                        }
                        if status == Z_STREAM_END {
                            finished = true
                        } else if status != Z_OK && status != Z_BUF_ERROR {
                            throw ZipError("The archive is damaged (\(entry.name)).")
                        }
                        if produced > 0 {
                            try emit(Data(outBuf[0..<produced]))
                        }
                    } while !finished && stream.avail_out == 0
                    stream.next_in = nil
                    stream.avail_in = 0
                }
            }
        default:
            throw ZipError("\(entry.name) uses an unsupported compression method (\(entry.method)).")
        }
        if written != entry.size || crc != entry.crc {
            throw ZipError("The archive is damaged (\(entry.name)): checksum mismatch.")
        }
    }

    /** The whole entry in memory, at most limit bytes. */
    func data(_ entry: ZipEntry, limit: Int) throws -> Data {
        if entry.size > UInt64(limit) { throw ZipError("Backup entry is too large.") }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        FileManager.default.createFile(atPath: tmp.path, contents: nil)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let out = try FileHandle(forWritingTo: tmp)
        do {
            try extract(entry, to: out) { _ in }
            try out.close()
        } catch {
            try? out.close()
            throw error
        }
        return try Data(contentsOf: tmp)
    }
}

/** A small archive of stored (uncompressed) entries, built in memory. */
struct ZipWriter {
    private var body = Data()
    private var directory = Data()
    private var count = 0

    private static func le16(_ v: Int) -> Data { Data([UInt8(v & 0xff), UInt8((v >> 8) & 0xff)]) }
    private static func le32(_ v: UInt32) -> Data {
        Data([UInt8(v & 0xff), UInt8((v >> 8) & 0xff), UInt8((v >> 16) & 0xff), UInt8((v >> 24) & 0xff)])
    }

    mutating func add(_ name: String, _ data: Data) {
        let nameBytes = Data(name.utf8)
        let crc = zipCRC32(data)
        let offset = UInt32(body.count)
        let size = UInt32(data.count)
        // DOS date 1980-01-01 00:00, like a timestamp-free build
        let time = 0, date = (0 << 9) | (1 << 5) | 1
        var local = ZipWriter.le32(0x0403_4b50)
        local += ZipWriter.le16(20) + ZipWriter.le16(0x0800) + ZipWriter.le16(0)
        local += ZipWriter.le16(time) + ZipWriter.le16(date)
        local += ZipWriter.le32(crc) + ZipWriter.le32(size) + ZipWriter.le32(size)
        local += ZipWriter.le16(nameBytes.count) + ZipWriter.le16(0)
        body += local + nameBytes + data

        var central = ZipWriter.le32(0x0201_4b50)
        central += ZipWriter.le16(20) + ZipWriter.le16(20) + ZipWriter.le16(0x0800) + ZipWriter.le16(0)
        central += ZipWriter.le16(time) + ZipWriter.le16(date)
        central += ZipWriter.le32(crc) + ZipWriter.le32(size) + ZipWriter.le32(size)
        central += ZipWriter.le16(nameBytes.count) + ZipWriter.le16(0) + ZipWriter.le16(0)
        central += ZipWriter.le16(0) + ZipWriter.le16(0) + ZipWriter.le32(0) + ZipWriter.le32(offset)
        directory += central + nameBytes
        count += 1
    }

    func finish() -> Data {
        var end = ZipWriter.le32(0x0605_4b50)
        end += ZipWriter.le16(0) + ZipWriter.le16(0) + ZipWriter.le16(count) + ZipWriter.le16(count)
        end += ZipWriter.le32(UInt32(directory.count)) + ZipWriter.le32(UInt32(body.count)) + ZipWriter.le16(0)
        return body + directory + end
    }
}
