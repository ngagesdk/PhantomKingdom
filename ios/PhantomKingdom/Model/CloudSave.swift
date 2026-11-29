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
