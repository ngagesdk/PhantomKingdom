/*
 * The start screen: tabs Game, Log and Settings, the dialogs, the file
 * pickers and starting the game. The counterpart of the Android app's
 * MainActivity.
 *
 * SPDX-License-Identifier: MIT
 */
import SwiftUI
import UniformTypeIdentifiers

@MainActor struct RootView: View {
    @ObservedObject var store = SettingsStore.shared
    @ObservedObject var gameData = GameData.shared
    @ObservedObject var server = ServerCheck.shared
    @ObservedObject var log = AppLog.shared
    @ObservedObject var gameCenter = GameCenter.shared
    @ObservedObject var cloud = CloudSave.shared
    @StateObject private var linkGate = LinkSyncGate()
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
        case cloudConflict(SaveSummary, SaveSummary)
        case linkConflict(SaveSummary, SaveSummary)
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
    /** Start the game once the cloud save conflict is answered. */
    @State private var playAfterCloud = false
    @State private var cloudNeedsLink = false
    @State private var cloudStatus: String?
    @State private var linkStatus: String?
    @State private var playAfterLink = false
    @State private var linkInFlight = false
    @State private var retryAfterLink = false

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
                onExportPhone: { if !saveBusy { dialog = .exportPhone } },
                cloudStatus: cloudStatus ?? lastSyncText,
                onCloudSave: setCloudSave,
                onCloudSyncNow: { _ = cloudSync(interactive: true) },
                linkStatus: linkStatus, onLinkSave: setLinkSave,
                onLinkSyncNow: { linkSync(interactive: true) })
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
            linkGate.setActive(phase == .active)
            if phase == .active { resume() }
            else {
                cancelLinkActions()
                playAfterCloud = false
            }
        }
        .onChange(of: gameData.state) { s in
            if case .done(let info) = s {
                show("Game data imported: \(info.files) files.")
                gameData.dismissResult()
            }
        }
        .onChange(of: cloud.externalChanges) { _ in
            // Another device changed the iCloud copy.
            if linkInFlight { retryAfterLink = true }
            else if !GameHost.shared.running { _ = cloudSync(interactive: false) }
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
        linkGate.setActive(scenePhase == .active)
        AppPaths.shared.prepare()
        AppLog.d("PhantomKingdom \(RootView.version) started")
        gameData.start()
        if server.state == .unknown { server.check(settings) }
        gameCenter.start()
        imei = Identity.imei()
        if !cloudSync(interactive: false) { linkSync(interactive: false) }
    }

    /** Back in the foreground: identity.cfg may be new, files may have been copied in with the Files app. */
    private func resume() {
        if GameHost.shared.running { return }
        imei = Identity.imei()
        gameData.refresh()
        if linkInFlight { retryAfterLink = true; return }
        if case .cloudConflict = dialog { cloudNeedsLink = settings.linkSave; return }
        if !cloudSync(interactive: false) { linkSync(interactive: false) }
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
        if before != store.settings {
            cancelLinkActions()
            playAfterCloud = false
            if linkInFlight { retryAfterLink = true }
        }
        if before.effectiveHost != store.settings.effectiveHost { server.reset() }
        if before.linkSaveURL != store.settings.linkSaveURL || before.arenaUser != store.settings.arenaUser {
            LinkSave.shared.forget()
            linkStatus = nil
        }
    }

    // MARK: - "Open in" a ZIP archive from another app

    private func openURL(_ url: URL) {
        guard url.isFileURL else { return }
        tab = .game
        if gameData.busy {
            show("An import is already running.")
        } else if gameData.info != nil {
            if case .linkConflict = dialog { cancelLinkActions() }
            if case .cloudConflict = dialog { playAfterCloud = false; cloudNeedsLink = false }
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
        if saveBusy || dialog != nil || pickerShown || exportShown {
            show("Finish the current save operation first.")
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
        // The cloud save first, so the game starts from the newest kingdom.
        if cloudSync(interactive: false) {
            playAfterCloud = true
            return
        }
        if settings.linkSave {
            playAfterLink = true
            linkSync(interactive: false)
        } else { startGame(game) }
    }

    private func startGame(_ game: GameInfo) {
        let current = settings
        let token = linkGate.generation
        // Outside of the button's action, from the run loop itself (not the
        // main dispatch queue, which must stay free while SDL runs the run
        // loop): the game runs until it is closed, like SDL's own start on iOS.
        saveBusy = true
        RunLoop.main.perform {
            saveBusy = false
            guard linkGate.permits(token), store.settings == current, dialog == nil,
                  !pickerShown, !exportShown else { return }
            switch GameLauncher.launch(current, game: game) {
            case .ended:
                imei = Identity.imei()
                gameData.refresh()
                if !cloudSync(interactive: false) { linkSync(interactive: false) }
            case .noData:
                show("Import the game data first.")
            case .failed(let text):
                show(text)
            }
        }
    }

    // MARK: - cloud save (CloudSave.swift)

    private func setCloudSave(_ on: Bool) {
        updateSettings { $0.cloudSave = on }
        if on {
            _ = cloudSync(interactive: true)
        } else {
            cloud.forget()
            cloudStatus = nil
        }
    }

    /** Syncs when cloud save is on; true when the player must first answer the conflict dialog. */
    private func cloudSync(interactive: Bool) -> Bool {
        if !settings.cloudSave || saveBusy { return false }
        let conflict = handleCloud(cloud.sync(), interactive: interactive)
        if conflict { cloudNeedsLink = settings.linkSave }
        return conflict
    }

    private func resolveCloud(keepLocal: Bool) {
        _ = handleCloud(cloud.keep(local: keepLocal), interactive: true)
        scheduleAfterCloud()
    }

    private func scheduleAfterCloud() {
        let token = linkGate.generation
        presentLater {
            guard linkGate.permits(token) else { return }
            continueAfterCloud()
        }
    }

    private func continueAfterCloud() {
        let shouldPlay = playAfterCloud
        let shouldSync = cloudNeedsLink
        playAfterCloud = false
        cloudNeedsLink = false
        switch LinkSyncGate.afterCloud(play: shouldPlay, deferredSync: shouldSync, linkEnabled: settings.linkSave) {
        case .sync(let play):
            playAfterLink = play
            linkSync(interactive: false)
        case .play:
            if let game = gameData.info { startGame(game) }
        case .none:
            break
        }
    }

    private func handleCloud(_ outcome: CloudOutcome, interactive: Bool) -> Bool {
        switch outcome {
        case .conflict(let local, let remote):
            // Another dialog is open: ask on the next sync instead.
            if dialog != nil { return false }
            dialog = .cloudConflict(local, remote)
            return true
        case .downloaded:
            imei = Identity.imei()
            cloudStatus = nil
            show("Cloud save restored.")
        case .uploaded, .inSync:
            cloudStatus = nil
        case .unavailable:
            cloudStatus = "iCloud is not available. Sign in to iCloud and allow iCloud for PhantomKingdom."
            if interactive { show("iCloud is not available.") }
        case .busy:
            cloudStatus = "Waiting: the game is still running."
        case .failed(let text):
            cloudStatus = "Last attempt failed: \(text)"
            if interactive { show("Cloud save: \(text)") }
        case .disabled:
            break
        }
        return false
    }

    // MARK: - account-bound PhantomLink save

    private func cancelLinkActions() {
        linkGate.invalidate()
        LinkSave.shared.cancelPending()
        playAfterLink = false
        if case .linkConflict = dialog { dialog = nil; linkStatus = nil }
    }

    private func setLinkSave(_ on: Bool) {
        updateSettings { $0.linkSave = on }
        if on { linkSync(interactive: true) }
        else { LinkSave.shared.forget(); linkStatus = nil }
    }

    private func linkSync(interactive: Bool, choice: Bool? = nil) {
        guard settings.linkSave, linkGate.active, !saveBusy, !GameHost.shared.running,
              dialog == nil, !pickerShown, !exportShown else {
            if choice != nil { LinkSave.shared.cancelPending() }
            playAfterLink = false
            return
        }
        let captured = settings
        let token = linkGate.generation
        saveBusy = true
        linkInFlight = true
        linkStatus = "Syncing..."
        Task { @MainActor in
            let valid = { store.settings == captured && captured.linkSave && linkGate.permits(token) && !GameHost.shared.running }
            let outcome: CloudOutcome
            if let choice = choice {
                outcome = await LinkSave.shared.keep(captured, local: choice, valid: valid)
            } else {
                outcome = await LinkSave.shared.sync(captured, valid: valid)
            }
            saveBusy = false
            linkInFlight = false
            if retryAfterLink {
                retryAfterLink = false
                LinkSave.shared.cancelPending()
                playAfterLink = false
                linkStatus = nil
                if linkGate.active && dialog == nil && !cloudSync(interactive: false) {
                    linkSync(interactive: false)
                }
                return
            }
            guard valid() else {
                LinkSave.shared.cancelPending()
                playAfterLink = false
                linkStatus = nil
                return
            }
            switch outcome {
            case .conflict(let local, let remote):
                linkStatus = "Choose which save to keep."
                if dialog == nil && !pickerShown && !exportShown { dialog = .linkConflict(local, remote) }
                else { LinkSave.shared.cancelPending(); playAfterLink = false }
            case .downloaded:
                imei = Identity.imei()
                linkStatus = "Save restored from PhantomLink."
                if interactive { show("PhantomLink save restored.") }
                finishLinkPlay()
            case .uploaded, .inSync:
                linkStatus = "Synced."
                finishLinkPlay()
            case .failed(let text):
                linkStatus = "Sync failed: \(text)"
                if interactive || playAfterLink { show("PhantomLink save: \(text)") }
                playAfterLink = false
            default:
                linkStatus = "Sync unavailable."
                playAfterLink = false
            }
        }
    }

    private func finishLinkPlay() {
        if playAfterLink {
            playAfterLink = false
            if linkGate.active, dialog == nil, !pickerShown, !exportShown, let game = gameData.info { startGame(game) }
        }
    }

    private func scheduleLinkChoice(_ local: Bool) {
        let token = linkGate.generation
        presentLater {
            guard linkGate.permits(token) else { return }
            linkSync(interactive: true, choice: local)
        }
    }

    private var lastSyncText: String {
        guard let t = cloud.lastSync else { return "Not synced yet." }
        return "Last synced \(RootView.formatTime(t))."
    }

    private static func formatTime(_ date: Date) -> String {
        DateFormatter.localizedString(from: date, dateStyle: .medium, timeStyle: .short)
    }

    private static func describe(_ s: SaveSummary) -> String {
        "\(s.name.isEmpty ? "Kingdom" : s.name), \(s.points) points, \(s.loot) loot, saved \(formatTime(s.modified))"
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
        case .cloudConflict, .linkConflict: return "Which save do you want to keep?"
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
        case .linkConflict:
            Button("Use PhantomLink") { scheduleLinkChoice(false) }
            Button("Keep this \(UIDevice.current.model)'s") { scheduleLinkChoice(true) }
            Button("Not now", role: .cancel) { LinkSave.shared.cancelPending(); playAfterLink = false }
        case .cloudConflict:
            Button("Use iCloud") { resolveCloud(keepLocal: false) }
            Button("Keep this \(UIDevice.current.model)'s") { resolveCloud(keepLocal: true) }
            Button("Not now", role: .cancel) { scheduleAfterCloud() }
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
        case .linkConflict(let local, let remote):
            Text("This device and PhantomLink have different saves.\n\nThis device: \(RootView.describe(local))\n\nPhantomLink: \(RootView.describe(remote))\n\nChoosing a save replaces the other save and its N-Gage ID. The replaced local save is backed up on this device. The server is checked again before applying your choice.")
        case .cloudConflict(let local, let remote):
            Text("This \(UIDevice.current.model) and iCloud both changed since the last sync.\n\nThis \(UIDevice.current.model): \(RootView.describe(local))\n\niCloud: \(RootView.describe(remote))\n\nThe other save is replaced, together with its N-Gage ID. A replaced save of this \(UIDevice.current.model) is kept as a backup on it.")
        }
    }
}
