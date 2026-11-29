/*
 * The game in this process: the engine's main() (src/main.c built as
 * pk_embedded_main, CMake target pkmain) runs on the main thread. SDL opens
 * its own full-screen window over the start screen and pumps the run loop
 * while the game runs; when the game ends, main() returns and the start
 * screen is shown again. Every start begins with the engine's state as at
 * program start (pk_reset_all, core/pk_reset.h), like the Android app's
 * separate game process.
 *
 * Touch feedback and Game Center events come back from the engine through
 * the hooks of src/platform/pk_host.h.
 *
 * SPDX-License-Identifier: MIT
 */
import UIKit

final class GameHost: ObservableObject {
    static let shared = GameHost()

    @Published private(set) var running = false
    private var prepared = false

    /** SDL settings and engine hooks, once, before SDL is used for the first time. */
    private func prepare() {
        if prepared { return }
        prepared = true
        // The game is a portrait game (176 x 208), like on the N-Gage; SDL
        // reads its hints from the environment too.
        setenv("SDL_ORIENTATIONS", "Portrait", 1)
        pk_host_set_haptic { kind in
            GameFeedback.play(Int(kind))
        }
        pk_host_set_event { event, a, b in
            GameCenter.shared.handle(event: Int(event), a: Int(a), b: Int(b))
        }
    }

    /**
     * Runs one game with the given command line (without the program name)
     * and returns the exit code of its main(), or -1 if a game is running.
     */
    func run(arguments: [String]) -> Int32 {
        dispatchPrecondition(condition: .onQueue(.main))
        if running { return -1 }
        prepare()
        running = true
        GameFeedback.prepare()
        let all = ["PhantomKingdom"] + arguments
        var argv: [UnsafeMutablePointer<CChar>?] = all.map { strdup($0) }
        argv.append(nil)
        let code = argv.withUnsafeMutableBufferPointer { buf in
            pk_embedded_main(Int32(all.count), buf.baseAddress)
        }
        for p in argv { free(p) }
        running = false
        restoreStartScreen()
        return code
    }

    /** SDL hides its window when the game ends; the start screen's window takes the input again. */
    private func restoreStartScreen() {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
        windows.first { !$0.isHidden && $0.windowLevel == .normal }?.makeKeyAndVisible()
    }
}

/**
 * Touch feedback for the game (src/input/pk_haptics.c): 0 a tap was taken,
 * 1 a swipe step, 2 back by long press or two-finger tap. UIKit's feedback
 * generators follow the system's haptics setting.
 */
enum GameFeedback {
    private static let tap = UIImpactFeedbackGenerator(style: .light)
    private static let step = UISelectionFeedbackGenerator()
    private static let back = UIImpactFeedbackGenerator(style: .medium)

    static func prepare() {
        tap.prepare()
        step.prepare()
        back.prepare()
    }

    static func play(_ kind: Int) {
        switch kind {
        case 0:
            tap.impactOccurred()
            tap.prepare()
        case 1:
            step.selectionChanged()
            step.prepare()
        case 2:
            back.impactOccurred()
            back.prepare()
        default:
            break
        }
    }
}
