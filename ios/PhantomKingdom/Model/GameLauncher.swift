/*
 * Starts the game (GameHost) with its command line:
 *   --data <folder with 6rah.app>   the imported folder or Documents/6rah
 *   --pref <folder>                 saves, identity.cfg and arena.cfg
 *                                   (AppPaths.support)
 *   --arena-host <server>           every start (the game's default would
 *                                   be localhost)
 *   --arena-user / --arena-pass     when set on the start screen
 *   --no-haptics                    when vibration is turned off
 *   --smooth                        when smooth rendering is enabled
 *   --fullscreen                    no status bar over the game
 * The game stores host, user and password in its arena.cfg
 * (pk_arena_set_account in src/game/scene_arena.c).
 *
 * SPDX-License-Identifier: MIT
 */
import Foundation

enum GameLauncher {
    enum Result: Equatable {
        /** The game ran and has ended with this exit code of its main(). */
        case ended(Int32)
        case noData
        case failed(String)
    }

    static func arguments(_ settings: AppSettings, _ game: GameInfo, prefDir: String) -> [String] {
        var args = ["--data", game.dataDir, "--pref", prefDir, "--arena-host", settings.effectiveHost]
        let user = settings.arenaUser.trimmingCharacters(in: .whitespacesAndNewlines)
        if !user.isEmpty { args += ["--arena-user", user] }
        if !settings.arenaPass.isEmpty { args += ["--arena-pass", settings.arenaPass] }
        if !settings.haptics { args.append("--no-haptics") }
        if settings.smooth { args.append("--smooth") }
        args.append("--fullscreen")
        return args
    }

    /** Runs the game on the main thread and returns when it has ended. */
    static func launch(_ settings: AppSettings, game: GameInfo?, host: GameHost = .shared,
                       paths: AppPaths = .shared) -> Result {
        guard let game = game else { return .noData }
        if host.running { return .failed("The game is already running.") }
        paths.prepare()
        let args = arguments(settings, game, prefDir: paths.support.path)
        AppLog.i("Game started: " + redact(args).joined(separator: " "))
        let code = host.run(arguments: args)
        if code < 0 {
            AppLog.e("Could not start the game")
            return .failed("The game could not be started.")
        }
        AppLog.i("Game closed (exit code \(code))")
        return .ended(code)
    }

    /** The command line for the log, without the password. */
    static func redact(_ args: [String]) -> [String] {
        args.enumerated().map { i, a in i > 0 && args[i - 1] == "--arena-pass" ? "***" : a }
    }
}
