/*
 * The user's own game data: import from a ZIP archive or a folder, chosen
 * with the system file picker, into the app's private storage.
 *
 * Layout after an import (AppPaths):
 *   game/                 everything that was selected
 *   game/<root>/          the folder with 6rah.app (the original
 *                         \System\Apps\6RAH\), passed to the game as --data
 * The rest of the support folder belongs to the game (save.dat,
 * identity.cfg, arena.cfg) and is never touched here.
 *
 * Data copied into the app's Documents/6rah folder with the Files app or a
 * computer (the counterpart of the Android app's USB folder) is recognised
 * too and passed to the game as it is. Imported data wins.
 *
 * An import is extracted into game.import/ first and only replaces game/
 * once it has finished and holds a complete data set, so a failed or
 * cancelled import keeps the previous data.
 *
 * SPDX-License-Identifier: MIT
 */
import Foundation

/** What is installed now; dataDir is passed to the game as --data. */
struct GameInfo: Equatable {
    let files: Int
    let bytes: Int64
    let source: String
    let importedAt: Date
    let dataDir: String
    /** Copied into Documents/6rah with the Files app, not imported. */
    let inFilesApp: Bool
}

enum ImportState: Equatable {
    case idle
    case running(source: String, files: Int, bytes: Int64)
    case failed(message: String)
    case done(info: GameInfo)
}

struct ImportError: Error, LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

final class GameData: ObservableObject {
    static let shared = GameData(paths: .shared, defaults: UserDefaults(suiteName: "game") ?? .standard)

    /** Upper limits, so a broken or hostile archive cannot fill the phone. */
    static let maxFiles = 50_000
    static let maxBytes: Int64 = 4 * 1024 * 1024 * 1024
    static let maxDepth = 32

    /** The folder with this file is the data folder (\System\Apps\6RAH\). */
    static let marker = "6rah.app"
    /** How deep below the selection the data folder may be (e/System/Apps/6RAH is 4). */
    static let markerDepth = 8

    /**
     * The minimum data set, the same list as k_required in src/core/pk_fs.c
     * (the game will not start without these). Names only, matched
     * case-insensitively like the game does.
     */
    static let required = [
        "6rah.app", "pokekin.mbm", "pokeport.mbm",
        "mestext.dat", "unit.dat", "itemdata.dat", "mapinfo.dat",
        "partydata.dat", "unitcol.dat", "name.dat",
        "bgm01.pcm", "sys01.pcm",
        "english/mestext.dat",
    ]

    @Published private(set) var state: ImportState = .idle
    /** nil: no game data. */
    @Published private(set) var info: GameInfo?

    private let paths: AppPaths
    private let defaults: UserDefaults
    private let queue = DispatchQueue(label: "de.ngagesdk.phantomkingdom.gamedata", qos: .userInitiated)
    private var cancelled = false
    private(set) var busy = false

    init(paths: AppPaths, defaults: UserDefaults) {
        self.paths = paths
        self.defaults = defaults
    }

    /** Removes leftovers of an interrupted import and reads what is there. */
    func start() {
        queue.async {
            let fm = FileManager.default
            try? fm.removeItem(at: self.paths.staging)
            try? fm.removeItem(at: self.paths.oldGame)
        }
        refresh()
    }

    /**
     * Looks at what is there now: an import, or else data in Documents/6rah.
     * Called at start and whenever the app comes back to the foreground,
     * since files may have been copied in meanwhile.
     */
    func refresh() {
        if busy { return }
        queue.async {
            let found = self.readImport() ?? self.readFilesApp()
            DispatchQueue.main.async {
                if !self.busy { self.info = found }
            }
        }
    }

    private func readImport() -> GameInfo? {
        guard defaults.object(forKey: "files") != nil else { return nil }
        let rel = defaults.string(forKey: "root") ?? ""
        let root = rel.isEmpty ? paths.game : paths.game.appendingPathComponent(rel, isDirectory: true)
        if !GameData.missingFiles(root).isEmpty { return nil }
        return GameInfo(files: defaults.integer(forKey: "files"),
                        bytes: Int64(defaults.integer(forKey: "bytes")),
                        source: defaults.string(forKey: "source") ?? "",
                        importedAt: Date(timeIntervalSince1970: defaults.double(forKey: "time")),
                        dataDir: root.path, inFilesApp: false)
    }

    /** Documents/6rah (any letter case), the folder for the Files app. */
    func filesAppDir() -> URL? {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: paths.documents.path) else { return nil }
        for n in names.sorted() where n.caseInsensitiveCompare(paths.filesAppFolderName) == .orderedSame {
            var isDir: ObjCBool = false
            let url = paths.documents.appendingPathComponent(n, isDirectory: true)
            if fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue { return url }
        }
        return nil
    }

    private func readFilesApp() -> GameInfo? {
        guard let dir = filesAppDir(), GameData.missingFiles(dir).isEmpty else { return nil }
        var files = 0
        var bytes: Int64 = 0
        var newest = Date(timeIntervalSince1970: 0)
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]
        if let e = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: keys) {
            for case let url as URL in e {
                guard let v = try? url.resourceValues(forKeys: Set(keys)), v.isRegularFile == true else { continue }
                files += 1
                bytes += Int64(v.fileSize ?? 0)
                if let m = v.contentModificationDate, m > newest { newest = m }
            }
        }
        return GameInfo(files: files, bytes: bytes, source: "Copied with the Files app",
                        importedAt: newest, dataDir: dir.path, inFilesApp: true)
    }

    /** required entries that are not in dir (case-insensitive, like the game). */
    static func missingFiles(_ dir: URL) -> [String] {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: dir.path, isDirectory: &isDir), isDir.boolValue else {
            return required
        }
        return required.filter { resolve(dir, $0) == nil }
    }

    static func resolve(_ base: URL, _ rel: String) -> URL? {
        var cur = base
        for part in rel.split(separator: "/") {
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: cur.path),
                  let hit = names.first(where: { $0.caseInsensitiveCompare(String(part)) == .orderedSame }) else {
                return nil
            }
            cur = cur.appendingPathComponent(hit)
        }
        return cur
    }

    /** The shallowest folder below top that contains 6rah.app. */
    static func findDataRoot(_ top: URL) -> URL? {
        let fm = FileManager.default
        var level = [top]
        for _ in 0...markerDepth {
            for dir in level {
                let names = (try? fm.contentsOfDirectory(atPath: dir.path)) ?? []
                for n in names where n.caseInsensitiveCompare(marker) == .orderedSame {
                    var isDir: ObjCBool = false
                    if fm.fileExists(atPath: dir.appendingPathComponent(n).path, isDirectory: &isDir), !isDir.boolValue {
                        return dir
                    }
                }
            }
            var next: [URL] = []
            for dir in level {
                let names = (try? fm.contentsOfDirectory(atPath: dir.path)) ?? []
                for n in names {
                    var isDir: ObjCBool = false
                    let u = dir.appendingPathComponent(n, isDirectory: true)
                    if fm.fileExists(atPath: u.path, isDirectory: &isDir), isDir.boolValue { next.append(u) }
                }
            }
            level = next.sorted { $0.path < $1.path }
            if level.isEmpty { return nil }
        }
        return nil
    }

    // MARK: - import

    /** removeAfter: a temporary copy (Documents/Inbox) that is deleted when the import ends. */
    func importZip(_ url: URL, removeAfter: Bool = false) {
        let name = url.lastPathComponent.isEmpty ? "ZIP archive" : url.lastPathComponent
        start(source: name, url: url) { staging, progress in
            defer { if removeAfter { try? FileManager.default.removeItem(at: url) } }
            try GameData.extractZip(url, staging, progress)
        }
    }

    func importFolder(_ url: URL) {
        let name = url.lastPathComponent.isEmpty ? "folder" : url.lastPathComponent
        start(source: name, url: url) { staging, progress in
            try GameData.copyTree(url, staging, 0, progress)
        }
    }

    /** Stops a running import; the worker checks this between chunks. */
    func cancel() {
        cancelled = true
    }

    func dismissResult() {
        if case .running = state { return }
        state = .idle
    }

    /** Deletes the imported data. Data in Documents/6rah is left alone (the user manages that folder). */
    func remove() {
        if busy { return }
        busy = true
        queue.async {
            try? FileManager.default.removeItem(at: self.paths.game)
            for k in ["files", "bytes", "source", "time", "root"] { self.defaults.removeObject(forKey: k) }
            let found = self.readFilesApp()
            AppLog.i("Imported game data removed")
            DispatchQueue.main.async {
                self.busy = false
                self.state = .idle
                self.info = found
            }
        }
    }

    final class ImportProgress {
        let source: String
        private(set) var files = 0
        private(set) var bytes: Int64 = 0
        private var lastReport = DispatchTime.now()
        private let isCancelled: () -> Bool
        private let publish: (Int, Int64) -> Void

        init(source: String, isCancelled: @escaping () -> Bool, publish: @escaping (Int, Int64) -> Void) {
            self.source = source
            self.isCancelled = isCancelled
            self.publish = publish
        }

        func check() throws {
            if isCancelled() { throw CancellationError() }
        }

        func addFile() throws {
            try check()
            files += 1
            if files > GameData.maxFiles {
                throw ImportError("More than \(GameData.maxFiles) files. Is this the right archive?")
            }
        }

        func addBytes(_ n: Int) throws {
            try check()
            bytes += Int64(n)
            if bytes > GameData.maxBytes {
                throw ImportError("The game data is larger than 4 GB. Is this the right archive?")
            }
            let now = DispatchTime.now()
            if now.uptimeNanoseconds - lastReport.uptimeNanoseconds > 150_000_000 {
                lastReport = now
                publish(files, bytes)
            }
        }

        func report() { publish(files, bytes) }
    }

    private func start(source: String, url: URL, work: @escaping (URL, ImportProgress) throws -> Void) {
        if busy { return }
        busy = true
        cancelled = false
        state = .running(source: source, files: 0, bytes: 0)
        AppLog.i("Importing game data from \(source)")
        let paths = self.paths
        queue.async {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let fm = FileManager.default
            let staging = paths.staging
            let progress = ImportProgress(source: source, isCancelled: { [weak self] in self?.cancelled ?? true }) { files, bytes in
                DispatchQueue.main.async {
                    if case .running = self.state { self.state = .running(source: source, files: files, bytes: bytes) }
                }
            }
            var result: ImportState
            var newInfo: GameInfo?
            do {
                try? fm.removeItem(at: staging)
                try fm.createDirectory(at: staging, withIntermediateDirectories: true)
                try work(staging, progress)
                try progress.check()
                if progress.files == 0 { throw ImportError("No files found in \(source).") }
                guard let root = GameData.findDataRoot(staging) else {
                    throw ImportError("6rah.app was not found in \(source). Select the \\System\\Apps\\6RAH folder of your " +
                                      "Pocket Kingdom game card, the whole card, or a ZIP archive of either.")
                }
                let missing = GameData.missingFiles(root)
                if !missing.isEmpty {
                    throw ImportError("Some game files are missing in \(source): \(missing.joined(separator: ", "))")
                }
                let rel = GameData.relativePath(root, staging)
                try self.install(staging)
                let target = rel.isEmpty ? paths.game : paths.game.appendingPathComponent(rel, isDirectory: true)
                let info = GameInfo(files: progress.files, bytes: progress.bytes, source: source,
                                    importedAt: Date(), dataDir: target.path, inFilesApp: false)
                self.defaults.set(info.files, forKey: "files")
                self.defaults.set(Int(info.bytes), forKey: "bytes")
                self.defaults.set(info.source, forKey: "source")
                self.defaults.set(info.importedAt.timeIntervalSince1970, forKey: "time")
                self.defaults.set(rel, forKey: "root")
                newInfo = info
                result = .done(info: info)
                AppLog.i("Imported \(info.files) files (\(info.bytes) bytes) from \(source)")
            } catch is CancellationError {
                result = .idle
                AppLog.w("Import cancelled; the previous game data is unchanged")
            } catch let e as ImportError {
                result = .failed(message: e.message)
                AppLog.e("Import failed: \(e.message)")
            } catch let e as ZipError {
                result = .failed(message: "\(source) is not a valid ZIP archive: \(e.message)")
                AppLog.e("Import failed: \(e.message)")
            } catch {
                result = .failed(message: "Import failed: \(error.localizedDescription)")
                AppLog.e("Import failed: \(error)")
            }
            try? fm.removeItem(at: staging)
            DispatchQueue.main.async {
                self.busy = false
                self.state = result
                if let i = newInfo { self.info = i }
            }
        }
    }

    static func relativePath(_ dir: URL, _ base: URL) -> String {
        let d = dir.standardizedFileURL.resolvingSymlinksInPath().path
        let b = base.standardizedFileURL.resolvingSymlinksInPath().path
        if d == b { return "" }
        return d.hasPrefix(b + "/") ? String(d.dropFirst(b.count + 1)) : ""
    }

    /** Swaps the new data in; the old data is removed only after the new data is in place. */
    private func install(_ staged: URL) throws {
        let fm = FileManager.default
        let target = paths.game
        let old = paths.oldGame
        try? fm.removeItem(at: old)
        if fm.fileExists(atPath: target.path) {
            do { try fm.moveItem(at: target, to: old) } catch { throw ImportError("Could not replace the old game data.") }
        }
        do {
            try fm.moveItem(at: staged, to: target)
        } catch {
            try? fm.moveItem(at: old, to: target)
            throw ImportError("Could not move the game data into place.")
        }
        AppPaths.excludeFromBackup(target)
        try? fm.removeItem(at: old)
    }

    // MARK: - ZIP

    static func extractZip(_ url: URL, _ staging: URL, _ progress: ImportProgress) throws {
        let fm = FileManager.default
        let zip: ZipReader
        do { zip = try ZipReader(url: url) } catch let e as ZipError { throw e } catch {
            throw ImportError("Could not open the archive.")
        }
        let base = staging.standardizedFileURL.path + "/"
        for entry in zip.entries {
            try progress.check()
            guard let rel = try cleanPath(entry.name) else { continue }
            let out = staging.appendingPathComponent(rel)
            if !out.standardizedFileURL.path.hasPrefix(base) {
                throw ImportError("The archive contains an unsafe path: \(entry.name)")
            }
            if entry.isDirectory {
                try fm.createDirectory(at: out, withIntermediateDirectories: true)
                continue
            }
            try progress.addFile()
            try fm.createDirectory(at: out.deletingLastPathComponent(), withIntermediateDirectories: true)
            guard fm.createFile(atPath: out.path, contents: nil) else {
                throw ImportError("Could not write \(rel).")
            }
            let handle = try FileHandle(forWritingTo: out)
            defer { try? handle.close() }
            try zip.extract(entry, to: handle) { n in try progress.addBytes(n) }
        }
    }

    /** Normalised relative path of a ZIP entry, or nil to skip it (macOS metadata, "." only). */
    static func cleanPath(_ raw: String) throws -> String? {
        let parts = raw.replacingOccurrences(of: "\\", with: "/").split(separator: "/").map(String.init)
            .filter { !$0.isEmpty && $0 != "." }
        if parts.isEmpty { return nil }
        if parts.contains("..") { throw ImportError("The archive contains an unsafe path: \(raw)") }
        if parts.first == "__MACOSX" || parts.last == ".DS_Store" { return nil }
        return parts.map { $0.replacingOccurrences(of: "\u{0}", with: "_") }.joined(separator: "/")
    }

    // MARK: - folder

    static func cleanName(_ raw: String) -> String? {
        if raw == "." || raw == ".." || raw == ".DS_Store" || raw.isEmpty { return nil }
        return raw.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "\u{0}", with: "_")
    }

    static func copyTree(_ dir: URL, _ out: URL, _ depth: Int, _ progress: ImportProgress) throws {
        if depth > maxDepth { throw ImportError("The folder is nested too deeply.") }
        let fm = FileManager.default
        let names: [String]
        do { names = try fm.contentsOfDirectory(atPath: dir.path) } catch {
            throw ImportError("Could not read the folder \(dir.lastPathComponent).")
        }
        for raw in names.sorted() {
            try progress.check()
            var name = raw
            // a file in iCloud Drive that is not downloaded yet: ".name.icloud"
            if raw.hasPrefix("."), raw.hasSuffix(".icloud"), raw.count > 8 {
                name = String(raw.dropFirst().dropLast(7))
            }
            guard let clean = cleanName(name) else { continue }
            let src = dir.appendingPathComponent(name)
            let dst = out.appendingPathComponent(clean)
            var isDir: ObjCBool = false
            let exists = fm.fileExists(atPath: src.path, isDirectory: &isDir)
            if exists && isDir.boolValue {
                try fm.createDirectory(at: dst, withIntermediateDirectories: true)
                try copyTree(src, dst, depth + 1, progress)
            } else {
                try progress.addFile()
                try copyFile(src, dst, progress)
            }
        }
    }

    /** Copies one file; a coordinated read downloads files that are only in iCloud Drive. */
    static func copyFile(_ src: URL, _ dst: URL, _ progress: ImportProgress) throws {
        var coordError: NSError?
        var copyError: Error?
        NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: src, options: [], error: &coordError) { url in
            do {
                let input = try FileHandle(forReadingFrom: url)
                defer { try? input.close() }
                guard FileManager.default.createFile(atPath: dst.path, contents: nil) else {
                    throw ImportError("Could not write \(dst.lastPathComponent).")
                }
                let output = try FileHandle(forWritingTo: dst)
                defer { try? output.close() }
                while true {
                    guard let chunk = try input.read(upToCount: 64 * 1024), !chunk.isEmpty else { break }
                    try progress.addBytes(chunk.count)
                    try output.write(contentsOf: chunk)
                }
            } catch {
                copyError = error
            }
        }
        if let e = copyError {
            if e is CancellationError || e is ImportError { throw e }
            throw ImportError("Could not read \(src.lastPathComponent): \(e.localizedDescription)")
        }
        if let e = coordError {
            throw ImportError("Could not read \(src.lastPathComponent): \(e.localizedDescription)")
        }
    }
}
