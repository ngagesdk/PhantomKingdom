/*
 * Game Center: the achievements and the two ranked leaderboards of the
 * Android app's Google Play Games integration (PlayGamesBridge.java), fed by
 * the same engine events (src/platform/pk_play_games.h, through
 * src/platform/pk_host.h).
 *
 * Enabled when the app's Info.plist has PKGameCenter = YES (build setting
 * PK_GAME_CENTER, NO for now until App Store Connect is set up; the
 * buttons on the Game tab are hidden and no events are reported). The achievement and leaderboard
 * IDs below must exist in App Store Connect (ios/README.md). Sign-in is
 * optional: without it nothing is recorded, as on Android.
 *
 * Play Games keeps incremental achievements and event totals on its
 * servers; Game Center only keeps a percentage and the best score, so the
 * counts are kept here (UserDefaults) and merged with what Game Center
 * reports after sign-in, so a reinstall does not start them from zero.
 *
 * SPDX-License-Identifier: MIT
 */
import GameKit
import UIKit

final class GameCenter: NSObject, ObservableObject, GKGameCenterControllerDelegate {
    static let shared = GameCenter()

    static let prefix = "de.ngagesdk.phantomkingdom."
    /** The eight saved boss treasures, bits 0..7 of the engine's mask. */
    static let treasures = [
        "pirates_plundered", "down_to_earth", "too_hot_to_handle", "history_repossessed",
        "desert_oasis", "branch_manager", "heavy_metal_victory", "oblivion_not_today",
    ].map { prefix + $0 }
    static let onlineCrest = prefix + "pwn_the_world"
    /** In the order of PK_PLAY_GAMES_MASTER_OF_THE_LAB ... PK_PLAY_GAMES_CREDITS_COMPLETE. */
    static let achievements = [
        "master_of_the_lab", "cartographer", "full_house", "questing_hero", "last_one_standing",
        "home_is_defended", "arena_veteran", "conqueror", "word_to_your_fabbis",
    ].map { prefix + $0 }
    static let boardOwned = prefix + "ranked_units_owned"
    static let boardWins = prefix + "ranked_wins"

    /** Incremental achievements (Questing Hero, Arena Veteran): ten steps each. */
    static let steps = 10
    static let questingHero = 3
    static let arenaVeteran = 6
    static let allAreas: UInt64 = (1 << 42) - 1

    private let defaults: UserDefaults
    /** Shown on the start screen (a message for the snackbar). */
    @Published var notice: String?
    @Published private(set) var authenticated = false
    private var signInController: UIViewController?

    init(defaults: UserDefaults = UserDefaults(suiteName: "game_center_progress") ?? .standard) {
        self.defaults = defaults
        super.init()
    }

    /** PKGameCenter in Info.plist, from the build setting PK_GAME_CENTER (YES or NO). */
    let enabled: Bool = {
        let value = Bundle.main.object(forInfoDictionaryKey: "PKGameCenter")
        if let b = value as? Bool { return b }
        return (value as? String)?.uppercased() == "YES"
    }()

    private var local: GKLocalPlayer { GKLocalPlayer.local }

    // MARK: - sign-in

    /** At app start: Game Center signs in silently if it can, else offers its sign-in screen later. */
    func start() {
        guard enabled else { return }
        local.authenticateHandler = { [weak self] controller, error in
            guard let self = self else { return }
            if let controller = controller {
                self.signInController = controller
            } else if self.local.isAuthenticated {
                self.signInController = nil
                self.authenticated = true
                AppLog.i("Game Center: signed in")
                self.mergeServerProgress()
                self.syncTrackedAchievements()
            } else {
                self.authenticated = false
                if let error = error {
                    AppLog.w("Game Center: not signed in (\(error.localizedDescription))")
                }
            }
        }
    }

    // MARK: - engine events (main thread, from the game)

    func handle(event: Int, a: Int, b: Int) {
        guard enabled else { return }
        switch event {
        case 0: treasures(mask: a)
        case 1: unlock(GameCenter.onlineCrest, "Online Crest")
        case 2: achievement(a)
        case 3: areaVisited(a)
        case 4: labAction(a)
        case 5: increment(GameCenter.questingHero, "Questing Hero")
        case 6: rankedResult(won: a, owned: b)
        default: AppLog.w("Game Center: unknown event \(event)")
        }
    }

    func achievement(_ index: Int) {
        guard index >= 0 && index < GameCenter.achievements.count else {
            AppLog.w("Game Center: unknown achievement index \(index)")
            return
        }
        unlock(GameCenter.achievements[index], "Achievement \(index)")
    }

    func treasures(mask: Int) {
        guard local.isAuthenticated else {
            AppLog.i("Game Center: treasure sync deferred until sign-in and next save load")
            return
        }
        for (i, id) in GameCenter.treasures.enumerated() where mask & (1 << i) != 0 {
            report(id, percent: 100)
        }
    }

    func areaVisited(_ area: Int) {
        guard area >= 0 && area < 42 else {
            AppLog.w("Game Center: invalid visited area \(area)")
            return
        }
        let visited = UInt64(bitPattern: Int64(defaults.integer(forKey: "visited_areas"))) | (1 << UInt64(area))
        defaults.set(Int(Int64(bitPattern: visited)), forKey: "visited_areas")
        if visited & GameCenter.allAreas == GameCenter.allAreas { achievement(1) }
    }

    func labAction(_ action: Int) {
        guard action >= 0 && action < 4 else {
            AppLog.w("Game Center: unknown Lab action \(action)")
            return
        }
        let done = defaults.integer(forKey: "lab_actions") | (1 << action)
        defaults.set(done, forKey: "lab_actions")
        if done & 0xf == 0xf { achievement(0) }
    }

    private func syncTrackedAchievements() {
        if defaults.integer(forKey: "lab_actions") & 0xf == 0xf { achievement(0) }
        let visited = UInt64(bitPattern: Int64(defaults.integer(forKey: "visited_areas")))
        if visited & GameCenter.allAreas == GameCenter.allAreas { achievement(1) }
    }

    func rankedResult(won: Int, owned: Int) {
        guard local.isAuthenticated else {
            AppLog.w("Game Center: ranked result not recorded, not signed in")
            notice = "Game Center is not signed in; a ranked result was not recorded."
            return
        }
        if owned > 0 { defaults.set(defaults.integer(forKey: "total_owned") + owned, forKey: "total_owned") }
        if won != 0 {
            defaults.set(defaults.integer(forKey: "total_wins") + 1, forKey: "total_wins")
            increment(GameCenter.arenaVeteran, "Arena Veteran")
        }
        AppLog.i("Game Center: ranked result recorded (won=\(won), owned=\(owned))")
        submitScores(nil)
    }

    // MARK: - reporting

    private func unlock(_ id: String, _ label: String) {
        guard local.isAuthenticated else {
            AppLog.i("Game Center: \(label) unlock deferred until sign-in")
            return
        }
        report(id, percent: 100)
    }

    private func increment(_ index: Int, _ label: String) {
        guard local.isAuthenticated else {
            AppLog.i("Game Center: \(label) progress not recorded, not signed in")
            return
        }
        let key = "steps_\(index)"
        let n = min(GameCenter.steps, defaults.integer(forKey: key) + 1)
        defaults.set(n, forKey: key)
        report(GameCenter.achievements[index], percent: Double(n) * 100 / Double(GameCenter.steps))
    }

    private func report(_ id: String, percent: Double) {
        let a = GKAchievement(identifier: id)
        a.percentComplete = min(100, percent)
        a.showsCompletionBanner = true
        GKAchievement.report([a]) { error in
            if let error = error { AppLog.w("Game Center: \(id) not reported (\(error.localizedDescription))") }
        }
    }

    private func submitScores(_ done: ((Error?) -> Void)?) {
        let group = DispatchGroup()
        var firstError: Error?
        for (board, key) in [(GameCenter.boardOwned, "total_owned"), (GameCenter.boardWins, "total_wins")] {
            let value = defaults.integer(forKey: key)
            if value <= 0 { continue }
            group.enter()
            GKLeaderboard.submitScore(value, context: 0, player: local, leaderboardIDs: [board]) { error in
                DispatchQueue.main.async {
                    if let error = error {
                        AppLog.w("Game Center: score for \(board) not submitted (\(error.localizedDescription))")
                        if firstError == nil { firstError = error }
                    }
                    group.leave()
                }
            }
        }
        group.notify(queue: .main) { done?(firstError) }
    }

    /** After sign-in: takes over the progress Game Center already has (another device, a reinstall). */
    private func mergeServerProgress() {
        GKAchievement.loadAchievements { [weak self] list, _ in
            guard let self = self, let list = list else { return }
            DispatchQueue.main.async {
                for index in [GameCenter.questingHero, GameCenter.arenaVeteran] {
                    let id = GameCenter.achievements[index]
                    guard let a = list.first(where: { $0.identifier == id }) else { continue }
                    let server = Int((a.percentComplete * Double(GameCenter.steps) / 100).rounded())
                    let key = "steps_\(index)"
                    if server > self.defaults.integer(forKey: key) { self.defaults.set(server, forKey: key) }
                }
            }
        }
        GKLeaderboard.loadLeaderboards(IDs: [GameCenter.boardOwned, GameCenter.boardWins]) { [weak self] boards, _ in
            guard let self = self, let boards = boards else { return }
            for board in boards {
                board.loadEntries(for: [self.local], timeScope: .allTime) { entry, _, _ in
                    guard let score = entry?.score else { return }
                    let key = board.baseLeaderboardID == GameCenter.boardOwned ? "total_owned" : "total_wins"
                    DispatchQueue.main.async {
                        if score > self.defaults.integer(forKey: key) { self.defaults.set(score, forKey: key) }
                    }
                }
            }
        }
    }

    // MARK: - screens

    func showAchievements() { show(.achievements) }
    func showLeaderboards() { show(.leaderboards) }

    private func show(_ state: GKGameCenterViewControllerState) {
        guard enabled else { return }
        if local.isAuthenticated {
            syncTrackedAchievements()
            if state == .leaderboards {
                submitScores { [weak self] error in
                    if error != nil { self?.notice = "Could not update leaderboard scores. Please try again." }
                    self?.present(GKGameCenterViewController(state: state))
                }
            } else {
                present(GKGameCenterViewController(state: state))
            }
        } else if let controller = signInController {
            present(controller)
        } else {
            notice = "Sign in to Game Center in the Settings app to see achievements and leaderboards."
        }
    }

    private func present(_ controller: UIViewController) {
        if let gc = controller as? GKGameCenterViewController { gc.gameCenterDelegate = self }
        guard let top = GameCenter.topViewController() else {
            notice = "Could not open Game Center. Please try again."
            return
        }
        top.present(controller, animated: true)
    }

    func gameCenterViewControllerDidFinish(_ gameCenterViewController: GKGameCenterViewController) {
        gameCenterViewController.dismiss(animated: true)
    }

    static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap { $0.windows }.first { $0.isKeyWindow } ?? scenes.first?.windows.first
        var top = window?.rootViewController
        while let next = top?.presentedViewController { top = next }
        return top
    }
}
