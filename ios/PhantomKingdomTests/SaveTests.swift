/* SPDX-License-Identifier: MIT */
import XCTest
@testable import PhantomKingdom

/** The Android app's PhoneSaveTest and SaveArchiveTest. */
final class SaveTests: XCTestCase {
    private let imei = "490154203237518"
    private var identity: Data { Data("imei=\(imei)\n".utf8) }
    private let salt = Data([0, 1, 2, 3])

    private func save() -> Data {
        var data = Data((0..<0x2958).map { UInt8(truncatingIfNeeded: $0 * 17) })
        let crc = zipCRC32(data.prefix(data.count - 4))
        for i in 0..<4 { data[data.count - 4 + i] = UInt8(truncatingIfNeeded: crc >> (8 * UInt32(i))) }
        return data
    }

    private func backup(_ save: Data, _ id: Data? = nil) -> Data {
        SaveArchive(save: save, identity: id ?? identity).write()
    }

    private func zip(_ entries: [(String, Data)]) -> Data {
        var w = ZipWriter()
        for (n, d) in entries { w.add(n, d) }
        return w.finish()
    }

    // MARK: PhoneSave

    func testEncryptsPhoneFormatWithKnownIndependentBlowfishVector() throws {
        let data = save()
        let encrypted = try PhoneSave.encrypt(data, imei: imei, salt: salt)
        XCTAssertEqual(encrypted.count, 0x295c)
        // OpenSSL Blowfish ECB of 3322110077665544 under ASCII IMEI + 00010203,
        // reversed per 32-bit word as in pk_blowfish_ecb.
        XCTAssertEqual(Array(encrypted.prefix(8)), [0x74, 0xac, 0xf9, 0xe0, 0x10, 0x29, 0x52, 0x9d])
        XCTAssertEqual(encrypted.suffix(4), salt)
        XCTAssertEqual(try PhoneSave.decrypt(encrypted, imei: imei), data)
    }

    func testRejectsWrongIdentityCorruptionAndPlaintext() throws {
        let encrypted = try PhoneSave.encrypt(save(), imei: imei, salt: salt)
        XCTAssertTrue(PhoneSave.isPhoneSave(encrypted))
        XCTAssertFalse(PhoneSave.isPhoneSave(save()))
        XCTAssertThrowsError(try PhoneSave.decrypt(encrypted, imei: "490154203237526"))
        var corrupt = encrypted
        corrupt[100] = corrupt[100] &+ 1
        XCTAssertThrowsError(try PhoneSave.decrypt(corrupt, imei: imei))
        XCTAssertThrowsError(try PhoneSave.decrypt(save(), imei: imei))
        XCTAssertThrowsError(try PhoneSave.encrypt(save(), imei: "490154203237519", salt: salt))
        var broken = save()
        broken[1] = 0
        XCTAssertThrowsError(try PhoneSave.encrypt(broken, imei: imei, salt: salt))
    }

    func testReportsUnsupportedPhoneSaveSize() throws {
        XCTAssertThrowsError(try PhoneSave.requirePhoneSave(Data(count: 0x2958))) { error in
            let text = error.localizedDescription
            XCTAssertTrue(text.contains("10584 bytes"))
            XCTAssertTrue(text.contains("10588 bytes"))
        }
        XCTAssertNoThrow(try PhoneSave.requirePhoneSave(Data(count: 0x295c)))
    }

    func testImportsSplitPhoneSaveAndSalt() throws {
        let encrypted = try PhoneSave.encrypt(save(), imei: imei, salt: salt)
        let phoneFile = encrypted.prefix(PhoneSave.phoneFileSize)
        XCTAssertFalse(SaveArchive.isPlainSave(Data(phoneFile)))
        XCTAssertTrue(SaveArchive.isPlainSave(save()))
        XCTAssertEqual(try PhoneSave.joinPhoneFiles(Data(phoneFile), salt), encrypted)
        XCTAssertEqual(try PhoneSave.decrypt(try PhoneSave.joinPhoneFiles(Data(phoneFile), salt), imei: imei), save())
        XCTAssertThrowsError(try PhoneSave.joinPhoneFiles(Data(phoneFile), Data(count: 3)))
        XCTAssertThrowsError(try PhoneSave.decrypt(try PhoneSave.joinPhoneFiles(Data(phoneFile), Data([4, 3, 2, 1])), imei: imei))
    }

    func testImportAcceptsEncryptedBackupsOnlyAndChecksMatchingIdentity() throws {
        let encrypted = try PhoneSave.encrypt(save(), imei: imei, salt: salt)
        let zip = backup(encrypted)
        XCTAssertTrue(SaveArchive.isZip(zip))
        let archive = try SaveArchive.readImport(zip)
        XCTAssertEqual(archive.save, encrypted)
        XCTAssertEqual(archive.identity, identity)
        XCTAssertThrowsError(try SaveArchive.readImport(backup(save())))
        XCTAssertThrowsError(try SaveArchive.readImport(backup(encrypted, Data("imei=490154203237526\n".utf8))))
    }

    // MARK: SaveArchive

    func testRoundTripPreservesSaveAndIdentity() throws {
        let id = Data("# identity\nimei=490154203237518\n".utf8)
        let archive = try SaveArchive.validate(save(), id)
        let result = try SaveArchive.read(archive.write())
        XCTAssertEqual(result.save, archive.save)
        XCTAssertEqual(result.identity, id)
    }

    func testRejectsCorruptSaveAndInvalidIdentity() {
        var broken = save()
        broken[0] = broken[0] &+ 1
        XCTAssertThrowsError(try SaveArchive.validate(broken, identity))
        XCTAssertThrowsError(try SaveArchive.validate(save(), Data("imei=490154203237519\n".utf8)))
        XCTAssertThrowsError(try SaveArchive.validate(save(), Data("imei=490154203237518 \n".utf8)))
    }

    func testRejectsMissingUnexpectedAndOversizedEntries() {
        let cases = [
            zip([("save.dat", save())]),
            zip([("save.dat", save()), ("identity.cfg", identity), ("other", Data())]),
            zip([("save.dat", Data(count: 0x295d)), ("identity.cfg", identity)]),
            Data([1, 2, 3]),
        ]
        for bytes in cases { XCTAssertThrowsError(try SaveArchive.read(bytes)) }
    }

    func testRejectsDuplicateEntriesAndOversizedIdentity() {
        XCTAssertThrowsError(try SaveArchive.read(zip([("save.dat", save()), ("save.dat", save()), ("identity.cfg", identity)])))
        XCTAssertThrowsError(try SaveArchive.read(zip([("save.dat", save()), ("identity.cfg", Data(count: 4097))])))
    }

    func testPreservesEncryptedPhoneSaveWithoutClaimingToValidateIt() throws {
        let encrypted = Data((0..<0x295c).map { UInt8(truncatingIfNeeded: $0) })
        let result = try SaveArchive.read(zip([("save.dat", encrypted), ("identity.cfg", identity)]))
        XCTAssertEqual(result.save, encrypted)
    }

    // MARK: SaveBackup

    private func backupFixture() throws -> (SaveBackup, AppPaths) {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("backup-\(UUID().uuidString)")
        let paths = AppPaths(support: base.appendingPathComponent("support"), documents: base.appendingPathComponent("docs"),
                             state: base.appendingPathComponent("state"))
        paths.prepare()
        addTeardownBlock { try? FileManager.default.removeItem(at: base) }
        return (SaveBackup(paths: paths, gameRunning: { false }), paths)
    }

    func testExportAndRestoreRoundTrip() throws {
        let (backup, paths) = try backupFixture()
        XCTAssertThrowsError(try backup.exportData())
        try save().write(to: paths.save)
        try identity.write(to: paths.identity)
        let exported = try backup.exportData()
        let archive = try SaveArchive.readImport(exported)
        XCTAssertEqual(try PhoneSave.decrypt(archive.save, imei: imei), save())
        try Data(count: 3).write(to: paths.save)
        try backup.restore(archive)
        XCTAssertFalse(backup.hasPending)
        XCTAssertEqual(try Data(contentsOf: paths.save), archive.save)
        XCTAssertEqual(try Data(contentsOf: paths.identity), identity)

        let phone = try SaveArchive.read(try backup.exportData())
        XCTAssertEqual(phone.identity, identity)
        let zipURL = paths.state.appendingPathComponent("phone.zip")
        try backup.exportPhoneData().write(to: zipURL)
        let entries = try ZipReader(url: zipURL).entries
        XCTAssertEqual(entries.map(\.name), ["save.dat", "101fd3dd.ini"])
        XCTAssertEqual(entries.map(\.size), [UInt64(PhoneSave.phoneFileSize), 4])
    }

    func testPendingRestoreIsCompleted() throws {
        let (backup, paths) = try backupFixture()
        let archive = try SaveArchive.validate(try PhoneSave.encrypt(save(), imei: imei, salt: salt), identity)
        try archive.write().write(to: paths.journal)
        XCTAssertTrue(backup.hasPending)
        try backup.recover()
        XCTAssertFalse(backup.hasPending)
        XCTAssertEqual(try Data(contentsOf: paths.save), archive.save)
    }

    func testRefusesWhileTheGameRuns() throws {
        let (_, paths) = try backupFixture()
        let running = SaveBackup(paths: paths, gameRunning: { true })
        XCTAssertThrowsError(try running.exportData())
        XCTAssertThrowsError(try running.recover())
    }
}
