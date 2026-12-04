/*
 * Start screen settings: PhantomLink server, N-Gage Arena account,
 * vibration, smooth rendering, appearance. The server and account go to
 * the game as --arena-host, --arena-user and --arena-pass on every start;
 * the game keeps them in its arena.cfg. The password is kept in the
 * keychain, everything else in UserDefaults.
 *
 * SPDX-License-Identifier: MIT
 */
import Foundation
import Security

enum ThemeMode: String, CaseIterable {
    case light = "LIGHT", dark = "DARK", system = "SYSTEM"

    var label: String {
        switch self {
        case .light: return "Light"
        case .dark: return "Dark"
        case .system: return "System"
        }
    }
}

/** The public PhantomLink server. */
let defaultServerHost = "phantom-kingdom.de"

/** The Arena's Community service (SOAP over HTTP), see src/net/pk_online.c. */
let arenaPort: UInt16 = 80

/** Field limits of the game's account buffers (user[32], pass[64] in scene_arena.c). */
let arenaUserMax = 31
let arenaPassMax = 63
/** The game keeps 127 characters of the host (scene_arena.c). */
let serverHostMax = 127

struct AppSettings: Equatable {
    var serverHost: String = defaultServerHost
    var arenaUser: String = ""
    var arenaPass: String = ""
    /** Vibration when the game takes a tap, swipe or back gesture; off = --no-haptics. */
    var haptics: Bool = true
    var smooth: Bool = true
    /** Keep the save and N-Gage ID in iCloud (CloudSave.swift); off by default. */
    var cloudSave: Bool = false
    var linkSave: Bool = false
    var linkSaveURL: String = ""
    var theme: ThemeMode = .light

    /** The address the game connects to; falls back to the default when the field is empty. */
    var effectiveHost: String {
        let h = serverHost.trimmingCharacters(in: .whitespacesAndNewlines)
        return h.isEmpty ? defaultServerHost : h
    }
    var serverLabel: String { effectiveHost }
    var hasAccount: Bool {
        !arenaUser.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !arenaPass.isEmpty
    }
}

/** host:port, with brackets around IPv6 addresses. */
func formatAddress(_ host: String, _ port: Int) -> String {
    host.contains(":") ? "[\(host)]:\(port)" : "\(host):\(port)"
}

/** Loose check: a host name, an IPv4 or an IPv6 address, no spaces or URL parts. */
func isValidHost(_ host: String) -> Bool {
    let h = host.trimmingCharacters(in: .whitespacesAndNewlines)
    if h.isEmpty || h.count > serverHostMax { return false }
    if h.contains(":") {
        return h.allSatisfy { $0.isLetter || $0.isNumber || $0 == ":" || $0 == "." || $0 == "%" }
    }
    let labels = h.split(separator: ".", omittingEmptySubsequences: false)
    return labels.allSatisfy { label in
        !label.isEmpty && label.count <= 63 && !label.hasPrefix("-") && !label.hasSuffix("-") &&
            label.allSatisfy { c in c.isASCII && (c.isLetter || c.isNumber || c == "-") }
    }
}

/** Where the Arena password is kept. */
protocol SecretStore: AnyObject {
    func read(_ key: String) -> String?
    func write(_ key: String, _ value: String)
}

/** The keychain (generic password, this device only, readable after the first unlock). */
final class KeychainStore: SecretStore {
    private let service = "de.ngagesdk.phantomkingdom"

    private func query(_ key: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: key]
    }

    func read(_ key: String) -> String? {
        var q = query(key)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let data = item as? Data else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    func write(_ key: String, _ value: String) {
        let q = query(key)
        if value.isEmpty {
            SecItemDelete(q as CFDictionary)
            return
        }
        let data = Data(value.utf8)
        let attrs: [String: Any] = [kSecValueData as String: data,
                                    kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        if SecItemUpdate(q as CFDictionary, attrs as CFDictionary) == errSecItemNotFound {
            var add = q
            add.merge(attrs) { $1 }
            let status = SecItemAdd(add as CFDictionary, nil)
            if status != errSecSuccess {
                AppLog.w("Could not store the Arena password in the keychain (\(status))")
            }
        }
    }
}

/** For tests and previews. */
final class MemorySecretStore: SecretStore {
    private var values: [String: String] = [:]
    func read(_ key: String) -> String? { values[key] }
    func write(_ key: String, _ value: String) { values[key] = value.isEmpty ? nil : value }
}

final class SettingsStore: ObservableObject {
    static let shared = SettingsStore(defaults: .standard, secrets: KeychainStore())

    @Published private(set) var settings: AppSettings
    private let defaults: UserDefaults
    private let secrets: SecretStore

    init(defaults: UserDefaults, secrets: SecretStore) {
        self.defaults = defaults
        self.secrets = secrets
        settings = SettingsStore.load(defaults, secrets)
    }

    func update(_ transform: (inout AppSettings) -> Void) {
        var s = settings
        transform(&s)
        if s == settings { return }
        let passChanged = s.arenaPass != settings.arenaPass
        settings = s
        defaults.set(s.serverHost, forKey: "server")
        defaults.set(s.arenaUser, forKey: "arena_user")
        defaults.set(s.haptics, forKey: "haptics")
        defaults.set(s.smooth, forKey: "smooth")
        defaults.set(s.cloudSave, forKey: "cloud_save")
        defaults.set(s.linkSave, forKey: "link_save")
        defaults.set(s.linkSaveURL, forKey: "link_save_url")
        defaults.set(s.theme.rawValue, forKey: "theme")
        if passChanged { secrets.write("arena_pass", s.arenaPass) }
    }

    private static func load(_ d: UserDefaults, _ secrets: SecretStore) -> AppSettings {
        let def = AppSettings()
        var s = AppSettings()
        s.serverHost = d.string(forKey: "server") ?? def.serverHost
        s.arenaUser = d.string(forKey: "arena_user") ?? def.arenaUser
        s.arenaPass = secrets.read("arena_pass") ?? def.arenaPass
        s.haptics = d.object(forKey: "haptics") as? Bool ?? def.haptics
        s.smooth = d.object(forKey: "smooth") as? Bool ?? def.smooth
        s.cloudSave = d.object(forKey: "cloud_save") as? Bool ?? def.cloudSave
        s.linkSave = d.object(forKey: "link_save") as? Bool ?? false
        s.linkSaveURL = d.string(forKey: "link_save_url") ?? ""
        s.theme = ThemeMode(rawValue: d.string(forKey: "theme") ?? "") ?? def.theme
        return s
    }
}

/**
 * The game's synthetic IMEI (src/net/pk_identity.c), which PhantomLink binds
 * the Arena account to. The game creates it on its first start in
 * identity.cfg; this only reads it, for display.
 */
enum Identity {
    static func imei(at url: URL = AppPaths.shared.identity) -> String? {
        guard let data = try? Data(contentsOf: url), let text = String(data: data, encoding: .utf8) else { return nil }
        for line in text.split(whereSeparator: { $0 == "\n" || $0 == "\r" }) where line.hasPrefix("imei=") {
            let v = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            return v.count == 15 && v.allSatisfy({ $0.isASCII && $0.isNumber }) ? v : nil
        }
        return nil
    }
}
