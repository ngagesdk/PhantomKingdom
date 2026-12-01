/*
 * Cloud save: keeps the save and the N-Gage ID (the files of a save
 * backup, see SaveArchive) in iCloud, so another iPhone or iPad with the
 * same Apple Account, or a new installation, continues the same kingdom
 * with the same Arena identity. The counterpart of the Android app's
 * Play Games cloud save (android/.../CloudSave.kt), with the same rules.
 *
 * Storage: iCloud key-value storage (NSUbiquitousKeyValueStore). The
 * backup ZIP is about 11 KB, far below its limits (1 MB per app). Keys:
 * "save" (the ZIP) and "modified" (seconds since 1970).
 *
 * Runs only on the start screen, never while the game runs (GameHost), so
 * nothing is synced during an N-Gage Arena session. The game itself is not
 * changed; it reads and writes save.dat as before.
 *
 * The decision compares three fingerprints: this device, iCloud and the
 * state of the last successful sync (the base). Only one side changed:
 * that side wins without asking. Both changed: the player chooses. A save
 * that the cloud save replaces is kept in PhantomKingdom-state/save-before-cloud.zip.
 *
 * SPDX-License-Identifier: MIT
 */
import CryptoKit
import Foundation

/** What a save shows in the conflict dialog: from the save header (docs/FORMATS.md). */
struct SaveSummary: Equatable {
    let name: String
    let points: Int
    let loot: Int
    let modified: Date

    static func of(_ archive: SaveArchive, modified: Date) throws -> SaveSummary {
        let save = PhoneSave.isPhoneSave(archive.save)
            ? try PhoneSave.decrypt(archive.save, imei: try SaveArchive.identityImei(archive.identity))
            : archive.save
        let b = [UInt8](save)
        let nameBytes = b[0x20..<0x34].prefix { $0 != 0 }
        let name = String(decoding: nameBytes.map { UInt16($0) }, as: UTF16.self) // ISO 8859-1
        func be24(_ o: Int) -> Int { Int(b[o]) << 16 | Int(b[o + 1]) << 8 | Int(b[o + 2]) }
        return SaveSummary(name: name, points: be24(9), loot: be24(12), modified: modified)
    }
}

/** Where the cloud copy lives; a protocol so the tests can use memory. */
protocol CloudStore: AnyObject {
    /** Signed in to iCloud with iCloud for this app allowed. */
    var available: Bool { get }
    func read() -> (data: Data, modified: Date)?
    func write(_ data: Data, modified: Date)
}

final class ICloudKeyValueStore: CloudStore {
    private let kvs = NSUbiquitousKeyValueStore.default

    var available: Bool { FileManager.default.ubiquityIdentityToken != nil }

    func read() -> (data: Data, modified: Date)? {
        kvs.synchronize()
        guard let data = kvs.data(forKey: "save"), !data.isEmpty else { return nil }
        return (data, Date(timeIntervalSince1970: kvs.double(forKey: "modified")))
    }

    func write(_ data: Data, modified: Date) {
        kvs.set(data, forKey: "save")
        kvs.set(modified.timeIntervalSince1970, forKey: "modified")
        kvs.synchronize()
    }
}

final class MemoryCloudStore: CloudStore {
    var available = true
    var stored: (data: Data, modified: Date)?
    func read() -> (data: Data, modified: Date)? { stored }
    func write(_ data: Data, modified: Date) { stored = (data, modified) }
}

enum CloudAction: Equatable { case none, upload, download, conflict }

enum CloudOutcome: Equatable {
    case disabled
    /** Not signed in to iCloud, or iCloud is off for this app. */
    case unavailable
    /** The game is running; try again later. */
    case busy
    case inSync
    case uploaded
    case downloaded
    /** Both sides changed; resolve with keep(local:). */
    case conflict(local: SaveSummary, cloud: SaveSummary)
    case failed(String)
}

final class CloudSave: ObservableObject {
    static let shared = CloudSave(store: ICloudKeyValueStore(), backup: .shared, defaults: .standard,
                                  gameRunning: { GameHost.shared.running })

    /** Changes when another device changed the iCloud copy. */
    @Published private(set) var externalChanges = 0
    @Published private(set) var lastSync: Date?

    private let store: CloudStore
    private let backup: SaveBackup
    private let defaults: UserDefaults
    private let gameRunning: () -> Bool
    private var observer: NSObjectProtocol?

    init(store: CloudStore, backup: SaveBackup, defaults: UserDefaults, gameRunning: @escaping () -> Bool) {
        self.store = store
        self.backup = backup
        self.defaults = defaults
        self.gameRunning = gameRunning
        let t = defaults.double(forKey: "cloud_last_sync")
        lastSync = t > 0 ? Date(timeIntervalSince1970: t) : nil
        if store is ICloudKeyValueStore {
            observer = NotificationCenter.default.addObserver(
                forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
                object: NSUbiquitousKeyValueStore.default, queue: .main) { [weak self] _ in
                self?.externalChanges += 1
            }
        }
    }

    deinit {
        if let o = observer { NotificationCenter.default.removeObserver(o) }
    }

    // MARK: - decision (shared with the Android app)

    static func decide(local: String?, cloud: String?, base: String?) -> CloudAction {
        if local == nil && cloud == nil { return .none }
        if local == cloud { return .none }
        if cloud == nil { return .upload }
        if local == nil { return .download }
        if local == base { return .download }
        if cloud == base { return .upload }
        return .conflict
    }

    /** Content fingerprint: ZIP bytes carry timestamps, so the files are hashed instead. */
    static func fingerprint(_ archive: SaveArchive) -> String {
        var data = archive.save
        data.append(0)
        data.append(archive.identity)
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private var base: String? { defaults.string(forKey: "cloud_base") }

    private func remember(_ fingerprint: String) {
        let now = Date()
        defaults.set(fingerprint, forKey: "cloud_base")
        defaults.set(now.timeIntervalSince1970, forKey: "cloud_last_sync")
        lastSync = now
    }

    /** Forgets the base when cloud save is turned off: the next sync compares from scratch. */
    func forget() {
        defaults.removeObject(forKey: "cloud_base")
        defaults.removeObject(forKey: "cloud_last_sync")
        lastSync = nil
    }

    // MARK: - sync

    /** Brings this device and iCloud together (small files: runs on the main thread). */
    func sync() -> CloudOutcome {
        if gameRunning() { return .busy }
        if !store.available { return .unavailable }
        do {
            let local = try backup.readLocal()
            let stored = store.read()
            let cloud = stored.flatMap { readCloud($0.data) }
            let lf = local.map(CloudSave.fingerprint)
            let cf = cloud.map(CloudSave.fingerprint)
            switch CloudSave.decide(local: lf, cloud: cf, base: base) {
            case .none:
                if let lf = lf { remember(lf) }
                return .inSync
            case .upload:
                try upload(local!)
                return .uploaded
            case .download:
                try download(cloud!)
                return .downloaded
            case .conflict:
                return .conflict(
                    local: try SaveSummary.of(local!, modified: backup.localModified() ?? Date()),
                    cloud: try SaveSummary.of(cloud!, modified: stored!.modified))
            }
        } catch {
            AppLog.e("Cloud save failed: \(error.localizedDescription)")
            return .failed(error.localizedDescription)
        }
    }

    /** Resolves a conflict: local uploads this device's save, else the cloud save replaces it. */
    func keep(local: Bool) -> CloudOutcome {
        if gameRunning() { return .busy }
        if !store.available { return .unavailable }
        do {
            if local {
                guard let archive = try backup.readLocal() else { throw SaveError("No save on this device.") }
                try upload(archive)
                return .uploaded
            }
            guard let stored = store.read(), let archive = readCloud(stored.data) else {
                throw SaveError("No usable cloud save found.")
            }
            try download(archive)
            return .downloaded
        } catch {
            AppLog.e("Cloud save failed: \(error.localizedDescription)")
            return .failed(error.localizedDescription)
        }
    }

    /** An unreadable cloud copy counts as none (it is then replaced by this device's save). */
    private func readCloud(_ data: Data) -> SaveArchive? {
        do {
            return try SaveArchive.read(data)
        } catch {
            AppLog.e("Cloud save ignored, it is damaged: \(error.localizedDescription)")
            return nil
        }
    }

    private func upload(_ archive: SaveArchive) throws {
        store.write(archive.write(), modified: Date())
        remember(CloudSave.fingerprint(archive))
        AppLog.i("Cloud save uploaded.")
    }

    private func download(_ archive: SaveArchive) throws {
        try backup.replaceFromCloud(archive)
        remember(CloudSave.fingerprint(archive))
        AppLog.i("Cloud save downloaded.")
    }
}

// PhantomLink is independent of iCloud. Never follow redirects with Arena credentials.
final class LinkRedirectGuard: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

struct LinkRemote {
    let data: Data
    let etag: String
}

protocol LinkTransport {
    func get(_ settings: AppSettings) async throws -> LinkRemote?
    func put(_ settings: AppSettings, data: Data, etag: String?) async throws -> String
}

struct LinkHTTP: LinkTransport {
    static let limit = 1_048_576

    static func endpoint(_ text: String) throws -> URL {
        guard let c = URLComponents(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              c.scheme?.lowercased() == "https", let host = c.host, !host.isEmpty,
              c.user == nil, c.password == nil, c.query == nil, c.fragment == nil,
              c.path.isEmpty || c.path == "/", c.port.map({ $0 > 0 && $0 <= 65535 }) ?? true,
              let origin = c.url, let url = URL(string: "/v1/phantom-kingdom/save", relativeTo: origin)?.absoluteURL else {
            throw SaveError("Enter an HTTPS server origin, without a path or credentials.")
        }
        return url
    }

    static func validETag(_ value: String?) -> String? {
        guard let v = value, v.count >= 3, v.first == "\"", v.last == "\"" else { return nil }
        let n = v.dropFirst().dropLast()
        guard n.first != "0", n.allSatisfy({ $0.isASCII && $0.isNumber }), UInt64(n) != nil else { return nil }
        return v
    }

    static func makeRequest(_ settings: AppSettings, method: String, data: Data? = nil, etag: String? = nil) throws -> URLRequest {
        let user = settings.arenaUser.trimmingCharacters(in: .whitespacesAndNewlines)
        let password = settings.arenaPass
        guard !user.isEmpty, !user.contains(":"), !user.utf8.contains(0), user.utf8.count <= 32,
              !password.isEmpty, !password.utf8.contains(0), user.utf8.count + password.utf8.count + 1 <= 1026 else {
            throw SaveError("Enter valid existing Arena credentials for save sync.")
        }
        var req = URLRequest(url: try Self.endpoint(settings.linkSaveURL))
        req.httpMethod = method
        req.setValue("Basic " + Data("\(user):\(password)".utf8).base64EncodedString(), forHTTPHeaderField: "Authorization")
        req.setValue("no-store", forHTTPHeaderField: "Cache-Control")
        if let data = data {
            guard data.count <= Self.limit else { throw SaveError("Save archive is too large.") }
            req.httpBody = data
            req.setValue(String(data.count), forHTTPHeaderField: "Content-Length")
            req.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
            req.setValue(etag ?? "*", forHTTPHeaderField: etag == nil ? "If-None-Match" : "If-Match")
        }
        return req
    }

    private func request(_ settings: AppSettings, method: String, data: Data? = nil, etag: String? = nil) async throws -> (HTTPURLResponse, Data) {
        let req = try Self.makeRequest(settings, method: method, data: data, etag: etag)
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        let session = URLSession(configuration: config, delegate: LinkRedirectGuard(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(for: req)
        guard let http = response as? HTTPURLResponse else { throw SaveError("Invalid server response.") }
        if http.expectedContentLength > Int64(Self.limit) { throw SaveError("Server response is too large.") }
        var body = Data()
        for try await byte in bytes {
            guard body.count < Self.limit else { throw SaveError("Server response is too large.") }
            body.append(byte)
        }
        return (http, body)
    }

    func get(_ settings: AppSettings) async throws -> LinkRemote? {
        let (response, data) = try await request(settings, method: "GET")
        if response.statusCode == 404 { return nil }
        guard response.statusCode == 200 else { throw SaveError("Save server returned HTTP \(response.statusCode).") }
        guard let tag = Self.validETag(response.value(forHTTPHeaderField: "ETag")) else { throw SaveError("Save server returned an invalid ETag.") }
        return LinkRemote(data: data, etag: tag)
    }

    func put(_ settings: AppSettings, data: Data, etag: String?) async throws -> String {
        let (response, _) = try await request(settings, method: "PUT", data: data, etag: etag)
        if response.statusCode == 412 { throw SaveError("Server save changed. Sync again to review the conflict.") }
        guard response.statusCode == (etag == nil ? 201 : 200),
              let tag = Self.validETag(response.value(forHTTPHeaderField: "ETag")) else {
            throw SaveError("Upload result uncertain (HTTP \(response.statusCode)); sync again to reconcile.")
        }
        return tag
    }
}

@MainActor final class LinkSyncGate: ObservableObject {
    private(set) var active = false
    private(set) var generation = 0

    func setActive(_ value: Bool) {
        if active != value { active = value; invalidate() }
    }

    func invalidate() { generation &+= 1 }
    func permits(_ token: Int) -> Bool { active && token == generation }

    enum CloudContinuation: Equatable { case none, sync(playAfter: Bool), play }
    static func afterCloud(play: Bool, deferredSync: Bool, linkEnabled: Bool) -> CloudContinuation {
        if linkEnabled && (play || deferredSync) { return .sync(playAfter: play) }
        return play ? .play : .none
    }
}

@MainActor final class LinkSave {
    static let shared = LinkSave(transport: LinkHTTP(), backup: .shared, defaults: .standard)
    private let transport: LinkTransport
    private let backup: SaveBackup
    private let defaults: UserDefaults
    private let logFailure: (String) -> Void
    private var pending: (settings: AppSettings, key: String, local: String, remote: LinkRemote)?

    init(transport: LinkTransport, backup: SaveBackup, defaults: UserDefaults,
         logFailure: @escaping (String) -> Void = { AppLog.e($0) }) {
        self.transport = transport; self.backup = backup; self.defaults = defaults
        self.logFailure = logFailure
    }

    func cancelPending() { pending = nil }

    private func failure(_ error: Error) -> CloudOutcome {
        if let network = error as? URLError {
            logFailure("PhantomLink save sync failed (network error \(network.errorCode)).")
        } else {
            logFailure("PhantomLink save sync failed.")
        }
        // Never expose arbitrary transport or server error descriptions.
        if let safe = error as? SaveError { return .failed(safe.message) }
        return .failed("Sync failed. Check your connection and try again.")
    }

    private func key(_ settings: AppSettings) throws -> String {
        let url = try LinkHTTP.endpoint(settings.linkSaveURL)
        let user = settings.arenaUser.trimmingCharacters(in: .whitespacesAndNewlines)
        // Arena folds ASCII letters only; non-ASCII bytes remain distinct.
        let folded = user.utf8.map { $0 >= 65 && $0 <= 90 ? $0 + 32 : $0 }
        return url.absoluteString.lowercased() + "|" + Data(folded).base64EncodedString()
    }

    func forget() {
        pending = nil
        defaults.removeObject(forKey: "link_base_key")
        defaults.removeObject(forKey: "link_base")
    }

    private func base(for key: String) -> String? {
        if defaults.string(forKey: "link_base_key") != key { forget(); return nil }
        return defaults.string(forKey: "link_base")
    }

    private func remember(_ fingerprint: String, key: String) {
        defaults.set(key, forKey: "link_base_key")
        defaults.set(fingerprint, forKey: "link_base")
    }

    private func checked(_ valid: () -> Bool) throws {
        guard valid(), !GameHost.shared.running else { throw SaveError("Sync cancelled; settings or app state changed.") }
    }

    private func localSave() throws -> SaveArchive? {
        try backup.recover()
        let fm = FileManager.default
        if fm.fileExists(atPath: backup.paths.save.path) && !fm.fileExists(atPath: backup.paths.identity.path) {
            throw SaveError("The local save has no N-Gage ID. Restore or export it before syncing.")
        }
        return try backup.readLocal()
    }

    private func archive(_ remote: LinkRemote) throws -> SaveArchive {
        do {
            let archive = try SaveArchive.read(remote.data)
            if PhoneSave.isPhoneSave(archive.save) {
                _ = try PhoneSave.decrypt(archive.save, imei: SaveArchive.identityImei(archive.identity))
            }
            return archive
        } catch {
            throw SaveError("The server save is invalid; it was not replaced.")
        }
    }

    func sync(_ settings: AppSettings, valid: () -> Bool) async -> CloudOutcome {
        pending = nil
        do {
            try checked(valid)
            let identity = try key(settings)
            let oldBase = base(for: identity)
            let local = try localSave()
            let lf = local.map(CloudSave.fingerprint)
            let remote = try await transport.get(settings)
            try checked(valid)
            guard try localSave().map(CloudSave.fingerprint) == lf else { throw SaveError("Local save changed. Sync again.") }
            let other = try remote.map(archive)
            let rf = other.map(CloudSave.fingerprint)
            switch CloudSave.decide(local: lf, cloud: rf, base: oldBase) {
            case .none:
                if let lf = lf { remember(lf, key: identity) } else { forget() }
                return .inSync
            case .upload:
                // A failed or interrupted PUT can still have committed on the server.
                forget()
                _ = try await transport.put(settings, data: local!.write(), etag: remote?.etag)
                try checked(valid)
                guard try localSave().map(CloudSave.fingerprint) == lf else { throw SaveError("Local save changed. Sync again.") }
                remember(lf!, key: identity)
                return .uploaded
            case .download:
                try backup.replaceFromCloud(other!, source: .phantomLink)
                remember(rf!, key: identity)
                return .downloaded
            case .conflict:
                let localSummary = try SaveSummary.of(local!, modified: backup.localModified() ?? Date())
                let remoteSummary = try SaveSummary.of(other!, modified: Date())
                pending = (settings, identity, lf!, remote!)
                return .conflict(local: localSummary, cloud: remoteSummary)
            }
        } catch { return failure(error) }
    }

    func keep(_ settings: AppSettings, local: Bool, valid: () -> Bool) async -> CloudOutcome {
        do {
            try checked(valid)
            guard let choice = pending, choice.settings == settings, try key(settings) == choice.key else {
                pending = nil
                throw SaveError("Conflict expired. Sync again.")
            }
            pending = nil
            let current = try localSave()
            guard current.map(CloudSave.fingerprint) == choice.local else { throw SaveError("Local save changed. Sync again.") }
            let remote = try await transport.get(settings)
            try checked(valid)
            guard let remote = remote, remote.etag == choice.remote.etag, remote.data == choice.remote.data,
                  try localSave().map(CloudSave.fingerprint) == choice.local else {
                throw SaveError("Save changed since the conflict was shown. Sync again.")
            }
            if local {
                forget()
                _ = try await transport.put(settings, data: current!.write(), etag: remote.etag)
                try checked(valid)
                guard try localSave().map(CloudSave.fingerprint) == choice.local else { throw SaveError("Local save changed. Sync again.") }
                remember(choice.local, key: choice.key)
                return .uploaded
            }
            let other = try archive(remote)
            try backup.replaceFromCloud(other, source: .phantomLink)
            remember(CloudSave.fingerprint(other), key: choice.key)
            return .downloaded
        } catch { pending = nil; return failure(error) }
    }
}
