/*
 * The start screen: tabs Game, Log and Settings, the dialogs, the file
 * pickers and starting the game. The counterpart of the Android app's
 * MainActivity.
 *
 * SPDX-License-Identifier: MIT
 */
import SwiftUI
import UniformTypeIdentifiers

struct RootView: View {
    @ObservedObject var store = SettingsStore.shared
    @ObservedObject var gameData = GameData.shared
    @ObservedObject var server = ServerCheck.shared
    @ObservedObject var log = AppLog.shared
    @ObservedObject var gameCenter = GameCenter.shared
    @Environment(\.scenePhase) private var scenePhase

    enum AppTab: Hashable { case game, log, settings }
    enum Source { case zip, folder }
    enum PickerKind { case zip, folder, restore, salt }
    enum Export { case save, phone }

    enum Dialog: Equatable {
        case replace(Source)
        case replaceZip(URL)
        case remove
        case restore
        case exportPhone
        case phoneSalt
        case phoneImei
    }

    @State private var tab: AppTab = .game
    @State private var message: String?
    @State private var dialog: Dialog?
    @State private var picker: PickerKind = .zip
    @State private var pickerShown = false
    @State private var export: Export = .save
    @State private var exportDocument = ZipDocument(data: Data())
    @State private var exportShown = false
    @State private var saveBusy = false
    @State private var phoneSave: Data?
    @State private var phoneImei = ""
    @State private var phoneError: String?
    /** The game's IMEI from identity.cfg; read again when the screen comes back. */
    @State private var imei: String?
    @State private var started = false

    private var settings: AppSettings { store.settings }

    var body: some View {
        TabView(selection: $tab) {
            HomeView(
                settings: settings,
                game: gameData.info,
                importState: gameData.state,
                server: server.state,
                gameCenterEnabled: gameCenter.enabled,
                onPlay: play,
                onImportZip: { requestImport(.zip) },
                onImportFolder: { requestImport(.folder) },
                onCancelImport: { gameData.cancel() },
                onRemoveData: { dialog = .remove },
                onTestServer: { server.check(settings) },
                onServerSettings: { tab = .settings },
                onAchievements: { gameCenter.showAchievements() },
                onLeaderboards: { gameCenter.showLeaderboards() })
                .tabItem { Label("Game", systemImage: "house.fill") }
                .tag(AppTab.game)
            LogView(lines: log.lines, onClear: { log.clear() }, shareText: { log.text() })
                .tabItem { Label("Log", systemImage: "list.bullet") }
                .tag(AppTab.log)
            SettingsView(
                settings: settings, imei: imei, version: RootView.version, saveBusy: saveBusy,
                update: updateSettings,
                onExportSave: { exportSave(.save) },
                onRestoreSave: { if !saveBusy { dialog = .restore } },
                onExportPhone: { if !saveBusy { dialog = .exportPhone } })
                .tabItem { Label("Settings", systemImage: "gearshape.fill") }
                .tag(AppTab.settings)
        }
        .overlay(alignment: .bottom) {
            if let m = message {
                Toast(text: m)
                    .padding(.bottom, 52)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .onTapGesture { message = nil }
            }
        }
        .animation(.easeInOut(duration: 0.2), value: message)
        .modifier(PhantomTheme(mode: settings.theme))
        .alert(dialogTitle, isPresented: dialogShown, presenting: dialog, actions: dialogActions, message: dialogMessage)
        .fileImporter(isPresented: $pickerShown, allowedContentTypes: pickerTypes, allowsMultipleSelection: false, onCompletion: picked)
        .fileExporter(isPresented: $exportShown, document: exportDocument, contentType: .zip,
                      defaultFilename: export == .save ? "phantomkingdom-save.zip" : "ngage-save.zip", onCompletion: exported)
        .onOpenURL(perform: openURL)
        .onAppear(perform: startUp)
        .onChange(of: scenePhase) { phase in
            if phase == .active { resume() }
        }
        .onChange(of: gameData.state) { s in
            if case .done(let info) = s {
                show("Game data imported: \(info.files) files.")
                gameData.dismissResult()
            }
        }
        .onChange(of: gameCenter.notice) { n in
            if let n = n {
                show(n)
                gameCenter.notice = nil
            }
        }
    }

    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    // MARK: - lifecycle

    private func startUp() {
        if started { return }
        started = true
        AppPaths.shared.prepare()
        AppLog.d("PhantomKingdom \(RootView.version) started")
        gameData.start()
        if server.state == .unknown { server.check(settings) }
        gameCenter.start()
        imei = Identity.imei()
    }

    /** Back in the foreground: identity.cfg may be new, files may have been copied in with the Files app. */
    private func resume() {
        if GameHost.shared.running { return }
        imei = Identity.imei()
        gameData.refresh()
    }

    private func show(_ text: String) {
        message = text
        let shown = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
            if message == shown { message = nil }
        }
    }

    // MARK: - settings

    private func updateSettings(_ transform: (inout AppSettings) -> Void) {
        let before = store.settings
        store.update(transform)
        if before.effectiveHost != store.settings.effectiveHost { server.reset() }
    }

    // MARK: - "Open in" a ZIP archive from another app

    private func openURL(_ url: URL) {
        guard url.isFileURL else { return }
        tab = .game
        if gameData.busy {
            show("An import is already running.")
        } else if gameData.info != nil {
            dialog = .replaceZip(url)
        } else {
            gameData.importZip(url, removeAfter: RootView.isInbox(url))
        }
    }

    /** A copy that iOS put into Documents/Inbox for "Open in": removed after the import. */
    static func isInbox(_ url: URL) -> Bool {
        url.deletingLastPathComponent().lastPathComponent == "Inbox" &&
            url.standardizedFileURL.path.hasPrefix(AppPaths.shared.documents.standardizedFileURL.path)
    }

    // MARK: - import

    private func requestImport(_ source: Source) {
        if gameData.busy { return }
        if gameData.info != nil { dialog = .replace(source) } else { launchPicker(source) }
    }

    private func launchPicker(_ source: Source) {
        openPicker(source == .zip ? .zip : .folder)
    }

    private func openPicker(_ p: PickerKind) {
        picker = p
        presentLater { pickerShown = true }
    }

    /** A picker or sheet can only be presented once the alert before it is gone. */
    private func presentLater(_ action: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: action)
    }

    private var pickerTypes: [UTType] {
        switch picker {
        case .zip: return [.zip]
        case .folder: return [.folder]
        case .restore, .salt: return [.item]
        }
    }

    private func picked(_ result: Result<[URL], Error>) {
        guard case .success(let urls) = result, let url = urls.first else {
            if case .failure(let error) = result {
                AppLog.e("File picker failed: \(error.localizedDescription)")
                show("The file could not be opened.")
            }
            return
        }
        switch picker {
        case .zip: gameData.importZip(url)
        case .folder: gameData.importFolder(url)
        case .restore: readSaveSelection(url)
        case .salt: readPhoneSalt(url)
        }
    }

    // MARK: - save backup

    private func exportSave(_ kind: Export) {
        if saveBusy { return }
        runSave(nil) {
            let data = try (kind == .save ? SaveBackup.shared.exportData() : SaveBackup.shared.exportPhoneData())
            return {
                export = kind
                exportDocument = ZipDocument(data: data)
                presentLater { exportShown = true }
            }
        }
    }

    private func exported(_ result: Result<URL, Error>) {
        switch result {
        case .success:
            let text = export == .save ? "Save exported." : "Encrypted N-Gage save exported."
            AppLog.i(text)
            show(text)
        case .failure(let error):
            if (error as NSError).code != NSUserCancelledError {
                AppLog.e("Save backup failed: \(error.localizedDescription)")
                show("Save backup failed: \(error.localizedDescription)")
            }
        }
    }

    private func readSaveSelection(_ url: URL) {
        runSave("Save and N-Gage ID restored.") {
            let data = try SaveBackup.readSelection(url)
            if !SaveArchive.isZip(data) && (PhoneSave.isPhoneSave(data) ||
                (data.count == PhoneSave.phoneFileSize && !SaveArchive.isPlainSave(data))) {
                return {
                    phoneSave = data
                    phoneImei = ""
                    phoneError = nil
                    dialog = data.count == PhoneSave.phoneFileSize ? .phoneSalt : .phoneImei
                }
            }
            if !SaveArchive.isZip(data) { try PhoneSave.requirePhoneSave(data) }
            let archive = try SaveArchive.readImport(data)
            try SaveBackup.shared.restore(archive)
            return nil
        }
    }

    private func readPhoneSalt(_ url: URL) {
        guard let save = phoneSave, !saveBusy else { return }
        saveBusy = true
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try PhoneSave.joinPhoneFiles(save, try SaveBackup.readSelection(url)) }
            DispatchQueue.main.async {
                saveBusy = false
                switch result {
                case .success(let joined):
                    phoneSave = joined
                    phoneError = nil
                    dialog = .phoneImei
                case .failure(let error):
                    phoneError = error.localizedDescription
                    AppLog.e("N-Gage salt import failed: \(error.localizedDescription)")
                    dialog = .phoneSalt
                }
            }
        }
    }

    private func importPhoneSave() {
        guard let data = phoneSave, !saveBusy else { return }
        let entered = phoneImei
        saveBusy = true
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { () throws -> Void in
                let archive = try PhoneSave.validate(data, imei: entered)
                try SaveBackup.shared.restore(archive)
            }
            DispatchQueue.main.async {
                saveBusy = false
                switch result {
                case .success:
                    phoneSave = nil
                    phoneImei = ""
                    phoneError = nil
                    imei = Identity.imei()
                    show("N-Gage save and ID imported.")
                    AppLog.i("N-Gage save and ID imported.")
                case .failure(let error):
                    AppLog.e("N-Gage save import failed: \(error.localizedDescription)")
                    phoneError = SaveBackup.shared.hasPending
                        ? "Restore incomplete: \(error.localizedDescription). Close the game and retry before deleting the app."
                        : error.localizedDescription
                    dialog = .phoneImei
                }
            }
        }
    }

    /**
     * Runs a save operation in the background. work returns an optional
     * step for the main thread; without one, success shows the message.
     */
    private func runSave(_ success: String?, _ work: @escaping () throws -> (() -> Void)?) {
        if saveBusy { return }
        saveBusy = true
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try work() }
            DispatchQueue.main.async {
                saveBusy = false
                switch result {
                case .success(let next):
                    if let next = next {
                        next()
                    } else if let success = success {
                        imei = Identity.imei()
                        show(success)
                        AppLog.i(success)
                    }
                case .failure(let error):
                    let text = error.localizedDescription
                    AppLog.e("Save backup failed: \(text)")
                    show(SaveBackup.shared.hasPending
                         ? "Restore incomplete: \(text). Close the game and retry before deleting the app."
                         : "Save backup failed: \(text)")
                }
            }
        }
    }

    // MARK: - play

    private func play() {
        if saveBusy {
            show("Wait for save backup to finish.")
            return
        }
        if SaveBackup.shared.hasPending {
            runSave("Interrupted save restore completed. Start the game again.") {
                try SaveBackup.shared.recover()
                return nil
            }
            return
        }
        guard let game = gameData.info else {
            show("Import the game data first.")
            return
        }
        let current = settings
        // Outside of the button's action, from the run loop itself (not the
        // main dispatch queue, which must stay free while SDL runs the run
        // loop): the game runs until it is closed, like SDL's own start on iOS.
        RunLoop.main.perform {
            switch GameLauncher.launch(current, game: game) {
            case .ended:
                imei = Identity.imei()
                gameData.refresh()
            case .noData:
                show("Import the game data first.")
            case .failed(let text):
                show(text)
            }
        }
    }

    // MARK: - dialogs

    private var dialogShown: Binding<Bool> {
        Binding(get: { dialog != nil }, set: { if !$0 { dialog = nil } })
    }

    private var dialogTitle: String {
        switch dialog {
        case .replace, .replaceZip: return "Replace game data?"
        case .remove: return "Remove game data?"
        case .restore: return "Restore save and N-Gage ID?"
        case .exportPhone: return "Export for N-Gage"
        case .phoneSalt: return "Select N-Gage salt file"
        case .phoneImei: return "N-Gage save detected"
        case nil: return ""
        }
    }

    @ViewBuilder private func dialogActions(_ d: Dialog) -> some View {
        switch d {
        case .replace(let source):
            Button("Replace") { launchPicker(source) }
            Button("Cancel", role: .cancel) {}
        case .replaceZip(let url):
            Button("Replace") { gameData.importZip(url, removeAfter: RootView.isInbox(url)) }
            Button("Cancel", role: .cancel) {
                if RootView.isInbox(url) { try? FileManager.default.removeItem(at: url) }
            }
        case .remove:
            Button("Remove", role: .destructive) { gameData.remove() }
            Button("Cancel", role: .cancel) {}
        case .restore:
            Button("Choose file") { openPicker(.restore) }
            Button("Cancel", role: .cancel) {}
        case .exportPhone:
            Button("Choose location") { exportSave(.phone) }
            Button("Cancel", role: .cancel) {}
        case .phoneSalt:
            Button("Choose file") { openPicker(.salt) }
            Button("Cancel", role: .cancel) {
                phoneSave = nil
                phoneError = nil
            }
        case .phoneImei:
            TextField("Original N-Gage IMEI", text: Binding(
                get: { phoneImei },
                set: { v in
                    phoneImei = String(v.filter { $0.isASCII && $0.isNumber }.prefix(15))
                    phoneError = nil
                }))
                .keyboardType(.numberPad)
            Button("Import") { importPhoneSave() }
            Button("Cancel", role: .cancel) {
                phoneSave = nil
                phoneImei = ""
                phoneError = nil
            }
        }
    }

    @ViewBuilder private func dialogMessage(_ d: Dialog) -> some View {
        switch d {
        case .replace, .replaceZip:
            Text("The imported game data is replaced by the new files. Your settings stay as they are.")
        case .remove:
            Text("The imported files are deleted from this \(UIDevice.current.model). You can import them again at any time.")
        case .restore:
            Text("Select an exported backup ZIP or an encrypted N-Gage save.dat. This replaces your current save and N-Gage ID. Your Arena account may be bound to a different ID. Export your current save first if you want to keep it. Close the game completely before restoring.")
        case .exportPhone:
            Text("The ZIP contains save.dat and 101fd3dd.ini. Copy them to the phone's System/Apps/6RAH and System/Shareddata folders respectively. The phone's IMEI must match the app's N-Gage ID. Close the game first. Current ID: \(imei ?? "not available").")
        case .phoneSalt:
            Text("The original save needs the matching 101fd3dd.ini file from the phone's C:\\System\\Shareddata folder. \(phoneError ?? "")")
        case .phoneImei:
            Text("Enter the 15-digit IMEI of the N-Gage that created this save. Import replaces your current save and N-Gage ID." + (phoneError.map { "\n\n\($0)" } ?? ""))
        }
    }
}
