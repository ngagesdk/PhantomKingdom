/*
 * PhantomKingdom for iOS: the start screen (SwiftUI) imports the user's own
 * Pocket Kingdom game data, holds the PhantomLink server and Arena account
 * and starts the game, the engine of the desktop and Android builds, in
 * this process (GameHost).
 *
 * SPDX-License-Identifier: MIT
 */
import SwiftUI

@main
struct PhantomKingdomApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}
