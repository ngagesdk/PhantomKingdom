/*
 * Where the app keeps its files (the counterparts of the Android app's
 * files/ folders):
 *   Application Support/PhantomKingdom/        the game's --pref folder:
 *                                              save.dat, identity.cfg,
 *                                              arena.cfg (in device backups)
 *   Application Support/PhantomKingdom/game/   imported game data (not in
 *                                              backups, like on Android)
 *   Application Support/PhantomKingdom/game.import, game.old   during an import
 *   Application Support/PhantomKingdom-state/  save restore journal
 *   Documents/6rah/                            game data copied in with the
 *                                              Files app or a computer
 *                                              ("On My iPhone > PhantomKingdom")
 *
 * SPDX-License-Identifier: MIT
 */
import Foundation

struct AppPaths {
    /** The game's --pref folder; everything else of the game goes here too. */
    let support: URL
    /** Files the user can see in the Files app. */
    let documents: URL
    /** The save restore journal (not in backups). */
    let state: URL

    static let shared: AppPaths = {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return AppPaths(
            support: base.appendingPathComponent("PhantomKingdom", isDirectory: true),
            documents: docs,
            state: base.appendingPathComponent("PhantomKingdom-state", isDirectory: true))
    }()

    var game: URL { support.appendingPathComponent("game", isDirectory: true) }
    var staging: URL { support.appendingPathComponent("game.import", isDirectory: true) }
    var oldGame: URL { support.appendingPathComponent("game.old", isDirectory: true) }
    var identity: URL { support.appendingPathComponent("identity.cfg") }
    var save: URL { support.appendingPathComponent("save.dat") }
    var journal: URL { state.appendingPathComponent("save-restore.zip") }
    /** Documents/6rah, the folder for data copied in with the Files app. */
    var filesAppFolderName: String { "6rah" }

    /** Creates the folders; the imported game data and the journal stay out of device backups. */
    func prepare() {
        let fm = FileManager.default
        for dir in [support, state, documents] {
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        AppPaths.excludeFromBackup(state)
    }

    static func excludeFromBackup(_ url: URL) {
        var u = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? u.setResourceValues(values)
    }
}
