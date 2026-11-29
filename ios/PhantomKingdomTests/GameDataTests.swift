/* SPDX-License-Identifier: MIT */
import XCTest
@testable import PhantomKingdom

final class GameDataTests: XCTestCase {
    private var base: URL!
    private var paths: AppPaths!
    private var defaults: UserDefaults!
    private var suite = ""

    override func setUpWithError() throws {
        base = FileManager.default.temporaryDirectory.appendingPathComponent("gamedata-\(UUID().uuidString)")
        paths = AppPaths(support: base.appendingPathComponent("support"), documents: base.appendingPathComponent("docs"),
                         state: base.appendingPathComponent("state"))
        paths.prepare()
        suite = "gamedata-test-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: base)
        defaults.removePersistentDomain(forName: suite)
    }

    /** A synthetic data set (no game content): every required file, some in other letter case. */
    private func dataSet(prefix: String, skip: String? = nil) -> [(String, Data)] {
        GameData.required.enumerated().compactMap { i, name in
            name == skip ? nil : (prefix + (i % 3 == 0 ? name.uppercased() : name), Data(name.utf8))
        } + [("E/game.id", Data("ID".utf8)), ("__MACOSX/E/._6rah.app", Data("x".utf8))]
    }

    private func zipFile(_ entries: [(String, Data)]) throws -> URL {
        var w = ZipWriter()
        for (n, d) in entries { w.add(n, d) }
        let url = base.appendingPathComponent("data-\(UUID().uuidString).zip")
        try w.finish().write(to: url)
        return url
    }

    private func waitForImport(_ data: GameData) {
        let done = expectation(description: "import")
        func poll() {
            if case .running = data.state {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: poll)
            } else if data.busy {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: poll)
            } else {
                done.fulfill()
            }
        }
        DispatchQueue.main.async(execute: poll)
        wait(for: [done], timeout: 30)
    }

    func testImportsZipAndFindsTheDataFolder() throws {
        let data = GameData(paths: paths, defaults: defaults)
        data.importZip(try zipFile(dataSet(prefix: "E/System/Apps/6RAH/")))
        waitForImport(data)
        guard case .done(let info) = data.state else { return XCTFail("state \(data.state)") }
        XCTAssertEqual(info.files, GameData.required.count + 1) // __MACOSX is skipped, game.id kept
        XCTAssertTrue(info.dataDir.hasSuffix("/game/E/System/Apps/6RAH"))
        XCTAssertEqual(GameData.missingFiles(URL(fileURLWithPath: info.dataDir)), [])
        XCTAssertEqual(data.info, info)
        XCTAssertFalse(FileManager.default.fileExists(atPath: paths.staging.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: paths.game.appendingPathComponent("E/game.id").path))

        // read back after a restart
        let again = GameData(paths: paths, defaults: defaults)
        again.refresh()
        let exp = expectation(description: "refresh")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { exp.fulfill() }
        wait(for: [exp], timeout: 5)
        XCTAssertEqual(again.info?.dataDir, info.dataDir)
    }

    func testIncompleteDataKeepsThePreviousImport() throws {
        let data = GameData(paths: paths, defaults: defaults)
        data.importZip(try zipFile(dataSet(prefix: "")))
        waitForImport(data)
        guard case .done(let first) = data.state else { return XCTFail("state \(data.state)") }
        data.dismissResult()

        data.importZip(try zipFile(dataSet(prefix: "x/", skip: "unit.dat")))
        waitForImport(data)
        guard case .failed(let message) = data.state else { return XCTFail("state \(data.state)") }
        XCTAssertTrue(message.contains("unit.dat"), message)
        XCTAssertEqual(data.info, first)
        XCTAssertEqual(GameData.missingFiles(URL(fileURLWithPath: first.dataDir)), [])

        data.importZip(try zipFile([("readme.txt", Data("x".utf8))]))
        waitForImport(data)
        guard case .failed(let m2) = data.state else { return XCTFail("state \(data.state)") }
        XCTAssertTrue(m2.contains("6rah.app was not found"), m2)
    }

    func testRejectsUnsafeArchives() throws {
        let data = GameData(paths: paths, defaults: defaults)
        let url = base.appendingPathComponent("evil.zip")
        try XCTUnwrap(Data(base64Encoded: ZipArchiveTests.unsafePath)).write(to: url)
        data.importZip(url)
        waitForImport(data)
        guard case .failed(let message) = data.state else { return XCTFail("state \(data.state)") }
        XCTAssertTrue(message.contains("unsafe path"), message)
    }

    func testImportsAFolderAndRemovesIt() throws {
        let folder = base.appendingPathComponent("Card")
        for (name, content) in dataSet(prefix: "System/Apps/6RAH/") {
            let url = folder.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try content.write(to: url)
        }
        let data = GameData(paths: paths, defaults: defaults)
        data.importFolder(folder)
        waitForImport(data)
        guard case .done(let info) = data.state else { return XCTFail("state \(data.state)") }
        XCTAssertEqual(info.source, "Card")
        XCTAssertTrue(info.dataDir.hasSuffix("/game/System/Apps/6RAH"))

        data.remove()
        waitForImport(data)
        XCTAssertNil(data.info)
        XCTAssertFalse(FileManager.default.fileExists(atPath: paths.game.path))
    }

    func testRecognisesDataCopiedWithTheFilesApp() throws {
        let dir = paths.documents.appendingPathComponent("6RAH")
        for (name, content) in dataSet(prefix: "") {
            let url = dir.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try content.write(to: url)
        }
        let data = GameData(paths: paths, defaults: defaults)
        data.refresh()
        let exp = expectation(description: "refresh")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { exp.fulfill() }
        wait(for: [exp], timeout: 5)
        XCTAssertEqual(data.info?.inFilesApp, true)
        XCTAssertEqual(data.info.map { URL(fileURLWithPath: $0.dataDir).lastPathComponent }, "6RAH")
    }
}
