/* SPDX-License-Identifier: MIT */
import XCTest
@testable import PhantomKingdom

/** The Android app's SettingsStoreTest and GameLauncherTest, and the host checks. */
final class SettingsAndLauncherTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suite = ""

    override func setUp() {
        suite = "settings-test-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
    }

    private let game = GameInfo(files: 1, bytes: 1, source: "test", importedAt: Date(), dataDir: "/data/6rah", inFilesApp: false)

    func testExistingSettingsDefaultToSmoothAndPersistBothChoices() {
        defaults.set(false, forKey: "haptics")
        let secrets = MemorySecretStore()
        let store = SettingsStore(defaults: defaults, secrets: secrets)
        XCTAssertTrue(store.settings.smooth)
        XCTAssertFalse(store.settings.haptics)
        store.update { $0.smooth = false }
        XCTAssertFalse(SettingsStore(defaults: defaults, secrets: secrets).settings.smooth)
        store.update { $0.smooth = true }
        XCTAssertTrue(SettingsStore(defaults: defaults, secrets: secrets).settings.smooth)
        XCTAssertFalse(SettingsStore(defaults: defaults, secrets: secrets).settings.haptics)
    }

    func testPhantomLinkSaveIsIndependentAndOffByDefault() {
        let store = SettingsStore(defaults: defaults, secrets: MemorySecretStore())
        XCTAssertFalse(store.settings.linkSave)
        XCTAssertFalse(store.settings.cloudSave)
        store.update { $0.linkSave = true; $0.linkSaveURL = "https://sync.example.org" }
        let loaded = SettingsStore(defaults: defaults, secrets: MemorySecretStore()).settings
        XCTAssertTrue(loaded.linkSave)
        XCTAssertFalse(loaded.cloudSave)
        XCTAssertEqual(loaded.linkSaveURL, "https://sync.example.org")
    }

    func testPasswordStaysOutOfUserDefaults() {
        let secrets = MemorySecretStore()
        let store = SettingsStore(defaults: defaults, secrets: secrets)
        store.update {
            $0.arenaUser = "king"
            $0.arenaPass = "secret"
            $0.theme = .dark
            $0.serverHost = "example.org"
        }
        XCTAssertNil(defaults.string(forKey: "arena_pass"))
        XCTAssertEqual(secrets.read("arena_pass"), "secret")
        let again = SettingsStore(defaults: defaults, secrets: secrets).settings
        XCTAssertEqual(again.arenaUser, "king")
        XCTAssertEqual(again.arenaPass, "secret")
        XCTAssertEqual(again.theme, .dark)
        XCTAssertEqual(again.serverHost, "example.org")
        XCTAssertTrue(again.hasAccount)
    }

    func testEffectiveHostAndAddresses() {
        var s = AppSettings()
        XCTAssertEqual(s.effectiveHost, defaultServerHost)
        s.serverHost = "  "
        XCTAssertEqual(s.effectiveHost, defaultServerHost)
        s.serverHost = " example.org "
        XCTAssertEqual(s.effectiveHost, "example.org")
        XCTAssertEqual(formatAddress("phantom-kingdom.de", 80), "phantom-kingdom.de:80")
        XCTAssertEqual(formatAddress("::1", 80), "[::1]:80")
    }

    func testHostValidation() {
        for h in ["phantom-kingdom.de", "example.org", "my-server.local", "localhost", "::1", "fe80::1%en0"] {
            XCTAssertTrue(isValidHost(h), h)
        }
        for h in ["", "http://example.org", "exa mple.org", "-bad.org", "bad-.org", "a..b", "host/path",
                  String(repeating: "a", count: 128)] {
            XCTAssertFalse(isValidHost(h), h)
        }
    }

    func testIdentityIsReadFromTheGamesFile() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("identity-\(UUID().uuidString).cfg")
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertNil(Identity.imei(at: url))
        try Data("# PhantomKingdom\nimei=490154203237518\n".utf8).write(to: url)
        XCTAssertEqual(Identity.imei(at: url), "490154203237518")
        try Data("imei=12345\n".utf8).write(to: url)
        XCTAssertNil(Identity.imei(at: url))
    }

    func testSmoothRenderingIsEnabledByDefault() {
        let settings = AppSettings()
        XCTAssertTrue(settings.smooth)
        XCTAssertTrue(GameLauncher.arguments(settings, game, prefDir: "/pref").contains("--smooth"))
    }

    func testDisablingSmoothRenderingOmitsOnlyItsFlag() {
        var settings = AppSettings()
        settings.haptics = false
        settings.smooth = false
        let args = GameLauncher.arguments(settings, game, prefDir: "/pref")
        XCTAssertFalse(args.contains("--smooth"))
        XCTAssertTrue(args.contains("--no-haptics"))
        XCTAssertTrue(args.contains("--arena-host"))
        settings.smooth = true
        XCTAssertTrue(GameLauncher.arguments(settings, game, prefDir: "/pref").contains("--smooth"))
    }

    func testCommandLine() {
        var settings = AppSettings()
        settings.arenaUser = " king "
        settings.arenaPass = "secret"
        let args = GameLauncher.arguments(settings, game, prefDir: "/pref")
        XCTAssertEqual(args, ["--data", "/data/6rah", "--pref", "/pref", "--arena-host", defaultServerHost,
                              "--arena-user", "king", "--arena-pass", "secret", "--smooth", "--fullscreen"])
        XCTAssertFalse(GameLauncher.redact(args).contains("secret"))
        XCTAssertEqual(GameLauncher.redact(args).count, args.count)
        XCTAssertEqual(GameLauncher.launch(settings, game: nil), .noData)
    }
}
