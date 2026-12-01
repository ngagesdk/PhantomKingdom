/*
 * Settings: PhantomLink server, Arena account, player, save backup, cloud
 * save, game, touch, appearance. Applied the next time the game is started.
 *
 * SPDX-License-Identifier: MIT
 */
import SwiftUI

struct SettingsView: View {
    @Environment(\.palette) var p
    let settings: AppSettings
    let imei: String?
    let version: String
    let saveBusy: Bool
    let update: ((inout AppSettings) -> Void) -> Void
    let onExportSave: () -> Void
    let onRestoreSave: () -> Void
    let onExportPhone: () -> Void
    /** Last sync or problem, shown under the cloud save switch. */
    let cloudStatus: String?
    let onCloudSave: (Bool) -> Void
    let onCloudSyncNow: () -> Void
    let linkStatus: String?
    let onLinkSave: (Bool) -> Void
    let onLinkSyncNow: () -> Void

    /** Local text state, so a half-typed address is not replaced while typing. */
    @State private var host = ""
    @State private var hostLoaded = false

    private var hostValid: Bool {
        host.trimmingCharacters(in: .whitespaces).isEmpty || isValidHost(host)
    }

    var body: some View {
        Form {
            Section {
                LogoHeader()
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
            }

            Section {
                TextField(defaultServerHost, text: $host)
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onChange(of: host) { v in
                        let filtered = String(v.filter { !$0.isWhitespace }.prefix(serverHostMax))
                        if filtered != v {
                            host = filtered
                            return
                        }
                        if filtered.isEmpty || isValidHost(filtered) {
                            update { $0.serverHost = filtered }
                        }
                    }
                    .accessibilityLabel("Server address")
                Button("Use the default server") {
                    host = defaultServerHost
                    update { $0.serverHost = defaultServerHost }
                }
                .disabled(settings.serverHost == defaultServerHost)
            } header: {
                Text("Server")
            } footer: {
                Text(hostValid ? "PhantomLink server; empty uses \(defaultServerHost)" : "Enter an IP address or a host name")
                    .foregroundColor(hostValid ? p.onSurfaceVariant : p.error)
            }

            Section {
                TextField("User name", text: Binding(
                    get: { settings.arenaUser },
                    set: { v in update { $0.arenaUser = String(v.filter { !$0.isWhitespace }.prefix(arenaUserMax)) } }))
                    .textContentType(.username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.asciiCapable)
                SecureField("Password", text: Binding(
                    get: { settings.arenaPass },
                    set: { v in update { $0.arenaPass = String(v.prefix(arenaPassMax)) } }))
                    .textContentType(.password)
            } header: {
                Text("N-Gage Arena account")
            } footer: {
                Text("Your account on the PhantomLink server, for N-Gage Arena in the game's title menu. Passed to the game on startup; an account is automatically created on first login.")
            }

            Section {
                VStack(alignment: .leading, spacing: 2) {
                    Text("N-Gage ID (IMEI)").font(.caption).foregroundColor(p.onSurfaceVariant)
                    if let imei = imei {
                        Text(imei).font(.system(.body, design: .monospaced)).textSelection(.enabled)
                    } else {
                        Text("Created when the game starts for the first time").font(.subheadline)
                    }
                }
                .padding(.vertical, 2)
            } header: {
                Text("Player")
            } footer: {
                Text("PhantomLink binds your Arena account to this number, like to an N-Gage's IMEI. It is randomly generated and can be replaced by restoring a save backup.")
            }

            Section {
                Button("Export save", action: onExportSave)
                Button("Restore save", action: onRestoreSave)
                Button("Export for N-Gage", action: onExportPhone)
                if saveBusy {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("Working…").font(.footnote)
                    }
                }
            } header: {
                Text("Save backup")
            } footer: {
                Text("Export an encrypted save and N-Gage ID together before deleting the app. Restore a backup or an encrypted N-Gage save; both replace your current save and ID. Close the game first.")
            }
            .disabled(saveBusy)

            Section {
                Toggle(isOn: Binding(get: { settings.cloudSave }, set: { on in onCloudSave(on) })) {
                    Text("Sync with iCloud")
                }
                if settings.cloudSave {
                    if let status = cloudStatus {
                        Text(status).font(.footnote).foregroundColor(p.onSurfaceVariant)
                    }
                    Button("Sync now", action: onCloudSyncNow)
                }
            } header: {
                Text("Cloud save")
            } footer: {
                Text("Keeps your save and N-Gage ID in iCloud, so you can continue on another iPhone or iPad with the same Apple Account. Syncs on the start screen, never while the game runs.")
            }
            .disabled(saveBusy)

            Section {
                Toggle("Sync with PhantomLink", isOn: Binding(get: { settings.linkSave }, set: onLinkSave))
                TextField("https://sync.example.org", text: Binding(
                    get: { settings.linkSaveURL }, set: { v in update { $0.linkSaveURL = v } }))
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityLabel("PhantomLink save server HTTPS origin")
                if settings.linkSave {
                    if let status = linkStatus { Text(status).font(.footnote).foregroundColor(p.onSurfaceVariant) }
                    Button("Sync now", action: onLinkSyncNow)
                }
            } header: {
                Text("PhantomLink save")
            } footer: {
                Text("Optional and separate from iCloud. Enter the HTTPS origin of a trusted sync server and existing Arena credentials. The server receives your save and N-Gage ID. Sync runs only outside the game.")
            }
            .disabled(saveBusy)

            Section {
                Toggle(isOn: Binding(get: { settings.smooth }, set: { on in update { $0.smooth = on } })) {
                    Text("Smooth rendering")
                }
            } header: {
                Text("Game")
            } footer: {
                Text("Smooths movement and transitions without changing game speed. Applies next time you start the game.")
            }

            Section {
                Toggle(isOn: Binding(get: { settings.haptics }, set: { on in update { $0.haptics = on } })) {
                    Text("Vibrate on touch")
                }
            } header: {
                Text("Touch")
            } footer: {
                Text("A short vibration when the game takes a tap, a swipe step or a back gesture.")
            }

            Section {
                Picker("Appearance", selection: Binding(get: { settings.theme }, set: { t in update { $0.theme = t } })) {
                    ForEach(ThemeMode.allCases, id: \.self) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            } header: {
                Text("Appearance")
            } footer: {
                Text("PhantomKingdom \(version) · online play through PhantomLink")
                    .padding(.top, 20)
            }
        }
        .disabled(saveBusy)
        .scrollContentBackground(.hidden)
        .background(p.background.ignoresSafeArea())
        .scrollDismissesKeyboard(.interactively)
        .onAppear {
            if !hostLoaded {
                host = settings.serverHost
                hostLoaded = true
            }
        }
        .onChange(of: settings.serverHost) { v in
            if v != host { host = v }
        }
    }
}
