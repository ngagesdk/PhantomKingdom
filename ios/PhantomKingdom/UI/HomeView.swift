/*
 * Main screen: play, game data and server state, import.
 *
 * SPDX-License-Identifier: MIT
 */
import SwiftUI

struct HomeView: View {
    @Environment(\.palette) var p
    let settings: AppSettings
    let game: GameInfo?
    let importState: ImportState
    let server: ServerStatus
    let gameCenterEnabled: Bool
    let onPlay: () -> Void
    let onImportZip: () -> Void
    let onImportFolder: () -> Void
    let onCancelImport: () -> Void
    let onRemoveData: () -> Void
    let onTestServer: () -> Void
    let onServerSettings: () -> Void
    let onAchievements: () -> Void
    let onLeaderboards: () -> Void

    private var importing: Bool {
        if case .running = importState { return true }
        return false
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                LogoHeader()
                Spacer().frame(height: 12)
                PlayCard(ready: game != nil && !importing, onPlay: onPlay)
                if gameCenterEnabled {
                    SectionTitle(text: "Game Center")
                    HStack(spacing: 10) {
                        Button("Achievements", action: onAchievements).buttonStyle(OutlineButtonStyle())
                        Button("Leaderboards", action: onLeaderboards).buttonStyle(OutlineButtonStyle())
                    }
                }
                if case .failed(let message) = importState {
                    Text(message)
                        .font(.subheadline)
                        .foregroundColor(p.onErrorContainer)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(18)
                        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(p.errorContainer))
                        .padding(.top, 12)
                }
                SectionTitle(text: "Status")
                PlainCard {
                    gameDataRow
                    CardDivider()
                    serverRow
                    CardDivider()
                    StatusRow(label: "N-Gage Arena account",
                              value: settings.hasAccount ? settings.arenaUser : "Not set, needed for online play",
                              color: settings.hasAccount ? p.ok : p.off)
                }
                Button("Server and account", action: onServerSettings)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 10)

                SectionTitle(text: "Game data")
                PlainCard {
                    VStack(alignment: .leading, spacing: 0) {
                        if let game = game {
                            Text(game.source).font(.headline).foregroundColor(p.onSurface)
                            Text(game.inFilesApp
                                 ? "In the Files app: On My \(UIDevice.current.model) > PhantomKingdom > 6rah. Importing replaces it for this app."
                                 : "Imported " + HomeView.relative(game.importedAt))
                                .font(.footnote)
                                .foregroundColor(p.onSurfaceVariant)
                                .padding(.top, 2)
                            Spacer().frame(height: 12)
                        } else {
                            HowTo()
                            Spacer().frame(height: 14)
                        }
                        HStack(spacing: 10) {
                            Button("ZIP archive", action: onImportZip).buttonStyle(TonalButtonStyle())
                            Button("Folder", action: onImportFolder).buttonStyle(TonalButtonStyle())
                        }
                        .disabled(importing)
                        if let game = game, !game.inFilesApp {
                            Button("Remove game data", action: onRemoveData)
                                .buttonStyle(OutlineButtonStyle())
                                .disabled(importing)
                                .padding(.top, 8)
                        }
                        Text("Use the original game files from your own Pocket Kingdom game card. The app does not include or download any game data.")
                            .font(.footnote)
                            .foregroundColor(p.onSurfaceVariant)
                            .padding(.top, 10)
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
            // a readable width on iPad, centred
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background(p.background.ignoresSafeArea())
    }

    @ViewBuilder private var gameDataRow: some View {
        switch importState {
        case .running(_, let files, let bytes):
            StatusRow(label: "Game data", value: "Importing… \(files) files, \(HomeView.size(bytes))", color: p.busy) {
                Button("Cancel", action: onCancelImport)
            }
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding(.bottom, 10)
        default:
            if let game = game {
                StatusRow(label: "Game data", value: "\(game.files) files, \(HomeView.size(game.bytes))", color: p.ok)
            } else {
                StatusRow(label: "Game data", value: "Not imported", color: p.off)
            }
        }
    }

    private var serverRow: some View {
        let (text, color): (String, Color) = {
            switch server {
            case .unknown: return (settings.serverLabel, p.off)
            case .checking(let address): return ("Testing \(address)", p.busy)
            case .reachable(let address, let ms): return ("\(address) reachable (\(ms) ms)", p.ok)
            case .unreachable(let address, let reason): return ("\(address): \(reason)", p.bad)
            }
        }()
        let checking: Bool = { if case .checking = server { return true }; return false }()
        return StatusRow(label: "Server", value: text, color: color) {
            Button("Test", action: onTestServer).disabled(checking)
        }
    }

    static func size(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    static func relative(_ date: Date) -> String {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .full
        return f.localizedString(for: date, relativeTo: Date()).lowercased()
    }
}

private struct PlayCard: View {
    @Environment(\.palette) var p
    let ready: Bool
    let onPlay: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(ready ? "Ready to play" : "Game data needed")
                    .font(.title2.weight(.semibold))
                    .foregroundColor(ready ? p.onPrimaryContainer : p.onSurface)
                Text(ready ? "Your kingdom is waiting online." : "Import the game files below to start.")
                    .font(.subheadline)
                    .foregroundColor(p.onSurfaceVariant)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: onPlay) {
                Image(systemName: "play.fill")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundColor(ready ? p.onPrimary : p.onSurface.opacity(0.38))
                    .frame(width: 68, height: 68)
                    .background(Circle().fill(ready ? p.primary : p.onSurface.opacity(0.12)))
            }
            .disabled(!ready)
            .accessibilityLabel("Play")
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(ready ? p.primaryContainer : p.surfaceLow))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(ready ? Color.clear : p.outlineVariant, lineWidth: 1))
        .animation(.easeInOut(duration: 0.25), value: ready)
    }
}

private struct HowTo: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Step(n: 1, text: "Copy the original game files from your Pocket Kingdom game card to this \(UIDevice.current.model), as a folder or a ZIP archive, for example with the Files app.")
            Step(n: 2, text: "Tap ZIP archive or Folder and select them.")
            Step(n: 3, text: "Tap the play button above.")
        }
    }
}

private struct Step: View {
    @Environment(\.palette) var p
    let n: Int
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Text("\(n)")
                .font(.subheadline.weight(.bold))
                .foregroundColor(p.primary)
                .frame(width: 22, alignment: .leading)
            Text(text)
                .font(.subheadline)
                .foregroundColor(p.onSurface)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
