/* SPDX-License-Identifier: MIT */
import XCTest
@testable import PhantomKingdom

/** The Android app's CloudSyncTest, plus syncs against a store in memory. */
final class CloudSaveTests: XCTestCase {
    private var dir: URL!
    private var paths: AppPaths!
    private var defaults: UserDefaults!
    private var store: MemoryCloudStore!
    private var cloud: CloudSave!
    private let identity = Data("imei=490154203237518\n".utf8)

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("cloud-\(UUID().uuidString)")
        paths = AppPaths(support: dir.appendingPathComponent("support"), documents: dir.appendingPathComponent("docs"),
                         state: dir.appendingPathComponent("state"))
        paths.prepare()
        defaults = UserDefaults(suiteName: "cloud-tests-\(UUID().uuidString)")
        store = MemoryCloudStore()
        cloud = CloudSave(store: store, backup: SaveBackup(paths: paths, gameRunning: { false }),
                          defaults: defaults, gameRunning: { false })
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private func save(points: Int = 1234, loot: Int = 56789, name: String = "dangerboy") -> Data {
        var b = [UInt8](repeating: 0, count: 0x2958)
        b[9] = UInt8(points >> 16 & 255); b[10] = UInt8(points >> 8 & 255); b[11] = UInt8(points & 255)
        b[12] = UInt8(loot >> 16 & 255); b[13] = UInt8(loot >> 8 & 255); b[14] = UInt8(loot & 255)
        for (i, c) in name.utf8.enumerated() { b[0x20 + i] = c }
        var data = Data(b)
        let crc = zipCRC32(data.prefix(data.count - 4))
        for i in 0..<4 { data[data.count - 4 + i] = UInt8(truncatingIfNeeded: crc >> (8 * UInt32(i))) }
        return data
    }

    private func writeLocal(_ s: Data) throws {
        try s.write(to: paths.save)
        try identity.write(to: paths.identity)
    }

    // MARK: decision

    func testDecide() {
        XCTAssertEqual(CloudSave.decide(local: nil, cloud: nil, base: nil), .none)
        XCTAssertEqual(CloudSave.decide(local: "a", cloud: "a", base: nil), .none)
        XCTAssertEqual(CloudSave.decide(local: "a", cloud: nil, base: nil), .upload)
        XCTAssertEqual(CloudSave.decide(local: nil, cloud: "a", base: "x"), .download)
        XCTAssertEqual(CloudSave.decide(local: "b", cloud: "a", base: "a"), .upload)
        XCTAssertEqual(CloudSave.decide(local: "a", cloud: "b", base: "a"), .download)
        XCTAssertEqual(CloudSave.decide(local: "b", cloud: "c", base: "a"), .conflict)
        XCTAssertEqual(CloudSave.decide(local: "b", cloud: "c", base: nil), .conflict)
    }

    func testSummaryFromHeader() throws {
        let s = try SaveSummary.of(SaveArchive(save: save(), identity: identity), modified: Date(timeIntervalSince1970: 42))
        XCTAssertEqual(s, SaveSummary(name: "dangerboy", points: 1234, loot: 56789, modified: Date(timeIntervalSince1970: 42)))
    }

    // MARK: sync

    func testFirstSyncUploads() throws {
        try writeLocal(save())
        XCTAssertEqual(cloud.sync(), .uploaded)
        XCTAssertEqual(try SaveArchive.read(store.stored!.data).save, save())
        XCTAssertEqual(cloud.sync(), .inSync)
    }

    func testNewDeviceDownloads() throws {
        store.stored = (SaveArchive(save: save(points: 7), identity: identity).write(), Date())
        XCTAssertEqual(cloud.sync(), .downloaded)
        XCTAssertEqual(try Data(contentsOf: paths.save), save(points: 7))
        XCTAssertEqual(try Data(contentsOf: paths.identity), identity)
    }

    func testOnlyLocalChangedUploads() throws {
        try writeLocal(save())
        XCTAssertEqual(cloud.sync(), .uploaded)
        try writeLocal(save(points: 99))
        XCTAssertEqual(cloud.sync(), .uploaded)
    }

    func testOnlyCloudChangedDownloadsAndKeepsBackup() throws {
        try writeLocal(save())
        XCTAssertEqual(cloud.sync(), .uploaded)
        store.stored = (SaveArchive(save: save(points: 99), identity: identity).write(), Date())
        XCTAssertEqual(cloud.sync(), .downloaded)
        XCTAssertEqual(try Data(contentsOf: paths.save), save(points: 99))
        let kept = try SaveArchive.read(try Data(contentsOf: paths.state.appendingPathComponent("save-before-cloud.zip")))
        XCTAssertEqual(kept.save, save())
    }

    func testBothChangedAsksAndKeepResolves() throws {
        try writeLocal(save())
        XCTAssertEqual(cloud.sync(), .uploaded)
        try writeLocal(save(points: 1))
        store.stored = (SaveArchive(save: save(points: 2), identity: identity).write(), Date())
        guard case .conflict(let local, let remote) = cloud.sync() else { return XCTFail("no conflict") }
        XCTAssertEqual(local.points, 1)
        XCTAssertEqual(remote.points, 2)
        XCTAssertEqual(cloud.keep(local: true), .uploaded)
        XCTAssertEqual(cloud.sync(), .inSync)
        XCTAssertEqual(try SaveArchive.read(store.stored!.data).save, save(points: 1))
    }

    func testNotWhileGameRuns() throws {
        let busy = CloudSave(store: store, backup: SaveBackup(paths: paths, gameRunning: { true }),
                             defaults: defaults, gameRunning: { true })
        XCTAssertEqual(busy.sync(), .busy)
    }

    func testUnavailableICloud() {
        store.available = false
        XCTAssertEqual(cloud.sync(), .unavailable)
    }
}
