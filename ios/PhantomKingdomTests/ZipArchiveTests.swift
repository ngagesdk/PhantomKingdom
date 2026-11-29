/* SPDX-License-Identifier: MIT */
import XCTest
@testable import PhantomKingdom

final class ZipArchiveTests: XCTestCase {
    /** Made with Python's zipfile (deflated): dir/, dir/text.txt ("PhantomKingdom " x 5000), dir/bytes.bin (i * 7, 70000 bytes). */
    static let deflated = "UEsDBBQAAAAIAPw7fV0AAAAAAgAAAAAAAAAEAAAAZGlyLwMAUEsDBBQAAAAIAPw7fV2v5f7GtgAAAPgkAQAMAAAAZGlyL3RleHQudHh07cexCQAgDACwV/zHpS8IgjpoF//HO4RkS8x2bu66zui5S6iqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqr+0AdQSwMEFAAAAAgA/Dt9XTtGMRNVAgAAcBEBAA0AAABkaXIvYnl0ZXMuYmlu7c9DAhgGAACw2rZt27bN1bZt27a51Vpt27Ztu6/oLflBAgQPFzVO4lQZc+QvVrZKrYYt2nfrO2T0pJkLlq/5f+eB4+eu3nn86uOPwKEixoifLG2W3IVKVqhet0nrTj0HDB83dc7iFeu37jl86uKN+8/efvkdLGyU2IlSZsier2iZyv80aN6ua5/BoybOmL9s9aYd+4+dvXL70csP3wOFjBA9XtI0mXMVLFG+Wp3GrTr26D9s7JTZi/5bt2X3oZMXrt97+ubzr6BhIsdKmCJ9trxFSleqWb9Z2y69B42cMH3e0lUbt+87eubyrYcv3n8LGCJ8tLhJUmfKWaB4uaq1G7Xs0L3f0DGTZy38d+3mXQdPnL9298nrTz+DhI4UM0HydFnzFC5VsUa9pm069xo4Yvy0uUtWbti298jpSzcfPH/3NYC/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v7+/v/9f+P8BUEsBAhQDFAAAAAgA/Dt9XQAAAAACAAAAAAAAAAQAAAAAAAAAAAAQAP1BAAAAAGRpci9QSwECFAMUAAAACAD8O31dr+X+xrYAAAD4JAEADAAAAAAAAAAAAAAAgAEkAAAAZGlyL3RleHQudHh0UEsBAhQDFAAAAAgA/Dt9XTtGMRNVAgAAcBEBAA0AAAAAAAAAAAAAAIABBAEAAGRpci9ieXRlcy5iaW5QSwUGAAAAAAMAAwCnAAAAhAMAAAAA"
    static let unsafePath = "UEsDBBQAAAAAAPg7fV2DFtyMAQAAAAEAAAALAAAALi4vZXZpbC50eHR4UEsBAhQDFAAAAAAA+Dt9XYMW3IwBAAAAAQAAAAsAAAAAAAAAAAAAAIABAAAAAC4uL2V2aWwudHh0UEsFBgAAAAABAAEAOQAAACoAAAAAAA=="
    /** One entry named with the byte 0x81, code page 437 (no UTF-8 flag). */
    static let cp437Name = "UEsDBBQAAAAAAAAAIQCsKpPYAgAAAAIAAAABAAAAgWhpUEsBAhQDFAAAAAAAAAAhAKwqk9gCAAAAAgAAAAEAAAAAAAAAAAAAAIABAAAAAIFQSwUGAAAAAAEAAQAvAAAAIQAAAAAA"

    private var tmp: URL!

    override func setUpWithError() throws {
        tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ziptest-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tmp)
    }

    private func file(_ base64: String) throws -> URL {
        let url = tmp.appendingPathComponent(UUID().uuidString + ".zip")
        try XCTUnwrap(Data(base64Encoded: base64)).write(to: url)
        return url
    }

    func testInflatesDeflatedEntries() throws {
        let zip = try ZipReader(url: try file(ZipArchiveTests.deflated))
        XCTAssertEqual(zip.entries.map(\.name), ["dir/", "dir/text.txt", "dir/bytes.bin"])
        XCTAssertTrue(zip.entries[0].isDirectory)
        let text = try zip.data(zip.entries[1], limit: 1 << 20)
        XCTAssertEqual(text, Data(String(repeating: "PhantomKingdom ", count: 5000).utf8))
        XCTAssertEqual(zipCRC32(text), 3_338_593_711)
        let bytes = try zip.data(zip.entries[2], limit: 1 << 20)
        XCTAssertEqual(bytes, Data((0..<70000).map { UInt8(($0 * 7) & 255) }))
        XCTAssertEqual(zipCRC32(bytes), 321_996_347)
    }

    func testDetectsDamage() throws {
        var data = try XCTUnwrap(Data(base64Encoded: ZipArchiveTests.deflated))
        let entries = try ZipReader(url: try file(ZipArchiveTests.deflated)).entries
        // flip a byte inside the compressed data of dir/bytes.bin
        let offset = Int(entries[2].localHeaderOffset) + 30 + "dir/bytes.bin".utf8.count + 40
        data[offset] ^= 0xff
        let url = tmp.appendingPathComponent("damaged.zip")
        try data.write(to: url)
        let zip = try ZipReader(url: url)
        XCTAssertThrowsError(try zip.data(zip.entries[2], limit: 1 << 20))
        XCTAssertThrowsError(try ZipReader(url: try file("AAAA")))
    }

    func testDecodesCodePage437Names() throws {
        let zip = try ZipReader(url: try file(ZipArchiveTests.cp437Name))
        XCTAssertEqual(zip.entries.first?.name, "\u{00FC}")
        XCTAssertEqual(try zip.data(zip.entries[0], limit: 10), Data("hi".utf8))
    }

    func testWriterRoundTrip() throws {
        var w = ZipWriter()
        w.add("save.dat", Data([1, 2, 3]))
        w.add("identity.cfg", Data("imei=1\n".utf8))
        let url = tmp.appendingPathComponent("w.zip")
        try w.finish().write(to: url)
        let zip = try ZipReader(url: url)
        XCTAssertEqual(zip.entries.map(\.name), ["save.dat", "identity.cfg"])
        XCTAssertEqual(try zip.data(zip.entries[0], limit: 10), Data([1, 2, 3]))
        XCTAssertEqual(try zip.data(zip.entries[1], limit: 10), Data("imei=1\n".utf8))
    }

    func testCleanPath() throws {
        XCTAssertEqual(try GameData.cleanPath("E\\System//Apps/./6RAH/6rah.app"), "E/System/Apps/6RAH/6rah.app")
        XCTAssertNil(try GameData.cleanPath("__MACOSX/E/._6rah.app"))
        XCTAssertNil(try GameData.cleanPath("E/.DS_Store"))
        XCTAssertNil(try GameData.cleanPath("./"))
        XCTAssertThrowsError(try GameData.cleanPath("E/../../etc/passwd"))
    }
}
