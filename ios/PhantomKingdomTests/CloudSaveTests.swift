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

private final class FakeLinkTransport: LinkTransport {
    var remote: LinkRemote?
    var puts: [(Data, String?)] = []
    var failPut = false
    var getError: Error?
    var getCount = 0
    var beforePut: (() -> Void)?
    var afterGet: (() -> Void)?
    func get(_ settings: AppSettings) async throws -> LinkRemote? {
        getCount += 1
        if let error = getError { throw error }
        let result = remote
        afterGet?()
        return result
    }
    func put(_ settings: AppSettings, data: Data, etag: String?) async throws -> String {
        puts.append((data, etag))
        beforePut?()
        if failPut { throw SaveError("write failed") }
        guard remote?.etag == etag else { throw SaveError("precondition failed") }
        let tag = "\"\(puts.count + 1)\""
        remote = LinkRemote(data: data, etag: tag)
        return tag
    }
}

@MainActor final class LinkSaveTests: XCTestCase {
    private var dir: URL!
    private var paths: AppPaths!
    private var defaults: UserDefaults!
    private var suite = ""
    private var transport: FakeLinkTransport!
    private var link: LinkSave!
    private var settings: AppSettings!
    private let identity = Data("imei=490154203237518\n".utf8)

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("link-tests-\(UUID().uuidString)")
        paths = AppPaths(support: dir.appendingPathComponent("support"), documents: dir.appendingPathComponent("docs"), state: dir.appendingPathComponent("state"))
        paths.prepare()
        suite = "link-tests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
        transport = FakeLinkTransport()
        link = LinkSave(transport: transport, backup: SaveBackup(paths: paths, gameRunning: { false }), defaults: defaults)
        settings = AppSettings()
        settings.linkSave = true
        settings.linkSaveURL = "https://example.org"
        settings.arenaUser = "King"
        settings.arenaPass = "password"
    }
    override func tearDownWithError() throws {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: dir)
    }
    private func archive(_ points: UInt8) -> SaveArchive {
        var data = Data(repeating: 0, count: SaveArchive.saveSize)
        data[11] = points
        let crc = zipCRC32(data.prefix(data.count - 4))
        for i in 0..<4 { data[data.count - 4 + i] = UInt8(truncatingIfNeeded: crc >> (8 * UInt32(i))) }
        return SaveArchive(save: data, identity: identity)
    }
    private func writeLocal(_ a: SaveArchive) throws {
        try a.save.write(to: paths.save); try a.identity.write(to: paths.identity)
    }
    func testEndpointAndETagValidation() throws {
        XCTAssertEqual(try LinkHTTP.endpoint("https://example.org:8443/").absoluteString, "https://example.org:8443/v1/phantom-kingdom/save")
        for value in ["http://example.org", "https://user@example.org", "https://example.org/path", "https://example.org/?x=1", "https://example.org/#x"] {
            XCTAssertThrowsError(try LinkHTTP.endpoint(value), value)
        }
        for value in ["1", "W/\"1\"", "\"0\"", "\"01\"", "\"1\",\"2\"", "\"18446744073709551616\""] {
            XCTAssertNil(LinkHTTP.validETag(value), value)
        }
        XCTAssertEqual(LinkHTTP.validETag("\"18446744073709551615\""), "\"18446744073709551615\"")
    }
    func testRequestsAndRedirects() throws {
        let get = try LinkHTTP.makeRequest(settings, method: "GET")
        XCTAssertEqual(get.value(forHTTPHeaderField: "Authorization"), "Basic " + Data("King:password".utf8).base64EncodedString())
        let create = try LinkHTTP.makeRequest(settings, method: "PUT", data: Data([1]))
        XCTAssertEqual(create.value(forHTTPHeaderField: "If-None-Match"), "*")
        XCTAssertEqual(create.value(forHTTPHeaderField: "Content-Length"), "1")
        let replace = try LinkHTTP.makeRequest(settings, method: "PUT", data: Data([1]), etag: "\"3\"")
        XCTAssertEqual(replace.value(forHTTPHeaderField: "If-Match"), "\"3\"")
        settings.arenaUser = "bad:name"
        XCTAssertThrowsError(try LinkHTTP.makeRequest(settings, method: "GET"))
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let task = session.dataTask(with: get)
        let response = HTTPURLResponse(url: get.url!, statusCode: 302, httpVersion: nil, headerFields: nil)!
        var redirected: URLRequest? = get
        LinkRedirectGuard().urlSession(session, task: task, willPerformHTTPRedirection: response,
                                        newRequest: URLRequest(url: URL(string: "https://attacker.example/")!)) { redirected = $0 }
        XCTAssertNil(redirected)
    }
    func testSwitchingAccountDoesNotReuseBase() async throws {
        try writeLocal(archive(1))
        _ = await link.sync(settings, valid: { true })
        settings.arenaUser = "another"
        transport.remote = LinkRemote(data: archive(2).write(), etag: "\"4\"")
        guard case .conflict = await link.sync(settings, valid: { true }) else { return XCTFail("Base leaked across accounts") }
        XCTAssertEqual(try Data(contentsOf: paths.save), archive(1).save)
    }
    func testConditionalWritesAndRemoteRestore() async throws {
        try writeLocal(archive(1))
        let first = await link.sync(settings, valid: { true })
        XCTAssertEqual(first, .uploaded)
        XCTAssertNil(transport.puts[0].1)
        try writeLocal(archive(2))
        let second = await link.sync(settings, valid: { true })
        XCTAssertEqual(second, .uploaded)
        XCTAssertEqual(transport.puts[1].1, "\"2\"")
        transport.remote = LinkRemote(data: archive(3).write(), etag: "\"4\"")
        let third = await link.sync(settings, valid: { true })
        XCTAssertEqual(third, .downloaded)
        XCTAssertEqual(try Data(contentsOf: paths.save), archive(3).save)
        let previous = try SaveArchive.read(Data(contentsOf: paths.state.appendingPathComponent("save-before-phantomlink.zip")))
        XCTAssertEqual(previous.save, archive(2).save)
    }
    func testSeparateBackupsSurviveBothServices() async throws {
        let cloudStore = MemoryCloudStore()
        let backup = SaveBackup(paths: paths, gameRunning: { false })
        let cloud = CloudSave(store: cloudStore, backup: backup, defaults: defaults, gameRunning: { false })
        try writeLocal(archive(1))
        XCTAssertEqual(cloud.sync(), .uploaded)
        cloudStore.stored = (archive(2).write(), Date())
        XCTAssertEqual(cloud.sync(), .downloaded)
        transport.remote = LinkRemote(data: archive(3).write(), etag: "\"1\"")
        guard case .conflict = await link.sync(settings, valid: { true }) else { return XCTFail("Expected conflict") }
        let outcome = await link.keep(settings, local: false, valid: { true })
        XCTAssertEqual(outcome, .downloaded)
        let cloudURL = paths.state.appendingPathComponent("save-before-cloud.zip")
        let linkURL = paths.state.appendingPathComponent("save-before-phantomlink.zip")
        XCTAssertEqual(try SaveArchive.read(Data(contentsOf: cloudURL)).save, archive(1).save)
        XCTAssertEqual(try SaveArchive.read(Data(contentsOf: linkURL)).save, archive(2).save)
        cloudStore.stored = (archive(4).write(), Date())
        guard case .conflict = cloud.sync() else { return XCTFail("Expected iCloud conflict") }
        XCTAssertEqual(cloud.keep(local: false), .downloaded)
        XCTAssertEqual(try SaveArchive.read(Data(contentsOf: cloudURL)).save, archive(3).save)
        XCTAssertEqual(try SaveArchive.read(Data(contentsOf: linkURL)).save, archive(2).save)
    }
    func testKeepLocalUsesDisplayedRevision() async throws {
        try writeLocal(archive(1))
        transport.remote = LinkRemote(data: archive(2).write(), etag: "\"7\"")
        guard case .conflict = await link.sync(settings, valid: { true }) else { return XCTFail("Expected conflict") }
        let outcome = await link.keep(settings, local: true, valid: { true })
        XCTAssertEqual(outcome, .uploaded)
        XCTAssertEqual(transport.puts.last?.1, "\"7\"")
        XCTAssertEqual(try SaveArchive.read(transport.remote!.data).save, archive(1).save)
    }
    func testConflictChoiceRejectedWhenServerChanges() async throws {
        try writeLocal(archive(1))
        _ = await link.sync(settings, valid: { true })
        try writeLocal(archive(2))
        transport.remote = LinkRemote(data: archive(3).write(), etag: "\"5\"")
        guard case .conflict = await link.sync(settings, valid: { true }) else { return XCTFail("Expected conflict") }
        transport.remote = LinkRemote(data: archive(4).write(), etag: "\"6\"")
        guard case .failed = await link.keep(settings, local: true, valid: { true }) else { return XCTFail("Expected stale conflict") }
        XCTAssertEqual(transport.puts.count, 1)
        XCTAssertEqual(try Data(contentsOf: paths.save), archive(2).save)
    }
    func testUncertainWriteForgetsBaseAndAccountDoesNotReuseBase() async throws {
        try writeLocal(archive(1))
        _ = await link.sync(settings, valid: { true })
        try writeLocal(archive(2))
        transport.failPut = true
        guard case .failed = await link.sync(settings, valid: { true }) else { return XCTFail("Expected failed upload") }
        transport.failPut = false
        guard case .conflict = await link.sync(settings, valid: { true }) else { return XCTFail("Expected reconciliation") }
        try writeLocal(archive(1))
        settings.arenaUser = "another"
        transport.remote = LinkRemote(data: archive(3).write(), etag: "\"9\"")
        guard case .conflict = await link.sync(settings, valid: { true }) else { return XCTFail("Base leaked across accounts") }
    }
    func testSettingsChangeAndCancellationExpireConflict() async throws {
        try writeLocal(archive(1))
        transport.remote = LinkRemote(data: archive(2).write(), etag: "\"1\"")
        guard case .conflict = await link.sync(settings, valid: { true }) else { return XCTFail("Expected conflict") }
        settings.arenaPass = "different"
        guard case .failed = await link.keep(settings, local: true, valid: { true }) else { return XCTFail("Stale credentials accepted") }
        XCTAssertEqual(transport.getCount, 1)
        guard case .conflict = await link.sync(settings, valid: { true }) else { return XCTFail("Expected conflict") }
        link.cancelPending()
        guard case .failed = await link.keep(settings, local: false, valid: { true }) else { return XCTFail("Cancelled choice accepted") }
        XCTAssertEqual(transport.getCount, 2)
        XCTAssertTrue(transport.puts.isEmpty)
        XCTAssertEqual(try Data(contentsOf: paths.save), archive(1).save)
    }
    func testGateInvalidationAndCloudContinuation() {
        let gate = LinkSyncGate()
        gate.setActive(true)
        let token = gate.generation
        XCTAssertTrue(gate.permits(token))
        gate.setActive(false)
        gate.setActive(true)
        XCTAssertFalse(gate.permits(token))
        let settingsToken = gate.generation
        gate.invalidate()
        XCTAssertFalse(gate.permits(settingsToken))
        XCTAssertEqual(LinkSyncGate.afterCloud(play: false, deferredSync: true, linkEnabled: true), .sync(playAfter: false))
        XCTAssertEqual(LinkSyncGate.afterCloud(play: true, deferredSync: true, linkEnabled: true), .sync(playAfter: true))
        XCTAssertEqual(LinkSyncGate.afterCloud(play: true, deferredSync: true, linkEnabled: false), .play)
        XCTAssertEqual(LinkSyncGate.afterCloud(play: false, deferredSync: true, linkEnabled: false), .none)
    }
    func testCancelledInFlightReadDoesNotRestore() async throws {
        try writeLocal(archive(1))
        transport.remote = LinkRemote(data: archive(2).write(), etag: "\"1\"")
        var active = true
        transport.afterGet = { active = false }
        guard case .failed = await link.sync(settings, valid: { active }) else { return XCTFail("Inactive sync accepted") }
        XCTAssertEqual(try Data(contentsOf: paths.save), archive(1).save)
        XCTAssertTrue(transport.puts.isEmpty)
    }
    func testErrorLoggingDoesNotIncludeSecrets() async throws {
        var logs: [String] = []
        let tested = LinkSave(transport: transport, backup: SaveBackup(paths: paths, gameRunning: { false }),
                              defaults: defaults, logFailure: { logs.append($0) })
        try writeLocal(archive(1))
        transport.getError = NSError(domain: "password", code: 123, userInfo: [NSLocalizedDescriptionKey: "password Authorization Basic secret"])
        guard case .failed(let text) = await tested.sync(settings, valid: { true }) else { return XCTFail("Expected failure") }
        XCTAssertEqual(logs, ["PhantomLink save sync failed."])
        XCTAssertFalse(text.contains("password"))
        transport.getError = URLError(.notConnectedToInternet, userInfo: [NSLocalizedDescriptionKey: "password"])
        _ = await tested.sync(settings, valid: { true })
        XCTAssertEqual(logs.count, 2)
        XCTAssertFalse(logs[1].contains("password"))
    }
    func testMissingIdentityDoesNotOverwriteExistingSave() async throws {
        try archive(1).save.write(to: paths.save)
        transport.remote = LinkRemote(data: archive(2).write(), etag: "\"1\"")
        guard case .failed = await link.sync(settings, valid: { true }) else { return XCTFail("Expected missing identity error") }
        XCTAssertEqual(transport.getCount, 0)
        XCTAssertEqual(try Data(contentsOf: paths.save), archive(1).save)
    }
    func testPreconditionRaceRequiresReconciliation() async throws {
        try writeLocal(archive(1))
        _ = await link.sync(settings, valid: { true })
        try writeLocal(archive(2))
        transport.beforePut = { self.transport.remote = LinkRemote(data: self.archive(3).write(), etag: "\"8\"") }
        guard case .failed = await link.sync(settings, valid: { true }) else { return XCTFail("Expected precondition failure") }
        transport.beforePut = nil
        guard case .conflict = await link.sync(settings, valid: { true }) else { return XCTFail("Expected conflict after failed write") }
    }
    func testNoNetworkWhenBusyOrInactive() async throws {
        try writeLocal(archive(1))
        let busy = LinkSave(transport: transport, backup: SaveBackup(paths: paths, gameRunning: { true }), defaults: defaults)
        guard case .failed = await busy.sync(settings, valid: { true }) else { return XCTFail("Expected busy failure") }
        guard case .failed = await link.sync(settings, valid: { false }) else { return XCTFail("Expected inactive failure") }
        XCTAssertEqual(transport.getCount, 0)
        XCTAssertTrue(transport.puts.isEmpty)
    }
    func testBadRemoteAndChangedLocalNeverOverwrite() async throws {
        try writeLocal(archive(1))
        transport.remote = LinkRemote(data: Data("broken".utf8), etag: "\"1\"")
        guard case .failed = await link.sync(settings, valid: { true }) else { return XCTFail("Invalid remote accepted") }
        XCTAssertTrue(transport.puts.isEmpty)
        transport.remote = LinkRemote(data: archive(2).write(), etag: "\"2\"")
        transport.afterGet = { try? self.writeLocal(self.archive(3)) }
        guard case .failed = await link.sync(settings, valid: { true }) else { return XCTFail("Local change accepted") }
        XCTAssertTrue(transport.puts.isEmpty)
        XCTAssertEqual(try Data(contentsOf: paths.save), archive(3).save)
    }
}
