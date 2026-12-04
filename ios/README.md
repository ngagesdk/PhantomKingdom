# iOS

One app, PhantomKingdom, with two parts:

- **Start screen** (Swift, SwiftUI): imports the game data, holds the
  PhantomLink server and N-Gage Arena account, manages save backups and
  starts the game. It has the same features, texts and colours as the
  [Android app](../android/README.md), with iOS controls: a tab bar,
  system alerts and file pickers, a settings form.
- **Game**: the same program as the desktop and Android builds. The
  top-level CMake project builds it for iOS as static libraries (`pkmain`,
  `pkcore`, `SDL3`, `SDL3_net`), which the app links.

The app contains the program, the font files and the artwork, no game data.

## How the game runs

An iOS app has one process, so the game cannot run in a process of its own
as on Android. `src/main.c` is built with `PK_EMBEDDED_MAIN` as
`pk_embedded_main()`, and the start screen calls it on the main thread
(`Model/GameHost.swift`). SDL opens a full-screen window over the start
screen and pumps the run loop while the game runs; when the game ends,
`pk_embedded_main()` returns and the start screen is shown again.

Each start begins with the engine's state as at program start:
`pk_reset_all()` (`src/core/pk_reset.h`) sets every static and global
variable of the engine back to its initial value. CI checks that no
variable is missing (`tools/check_reset.py`). Nothing the game shows or
does changes.

Touch feedback and Game Center events come back from the engine through the
hooks in `src/platform/pk_host.h`. The picture uses the largest
whole-number scale that fits the screen, centred, like on every other
platform.

## Start screen

Tabs: **Game** (play, status, import), **Log**, **Settings**.

| Setting          | Goes to the game as                             | Default                                             |
| ---------------- | ----------------------------------------------- | --------------------------------------------------- |
| Server address   | `--arena-host` (every start)                    | `phantom-kingdom.de`, also used when the field is empty |
| Arena user name  | `--arena-user` (when set)                       | empty: the game keeps what `arena.cfg` has          |
| Arena password   | `--arena-pass` (when set), kept in the keychain | empty: as above                                     |
| Game data        | `--data <folder with 6rah.app>`                 |                                                     |
| Vibrate on touch | `--no-haptics` when off                         | on                                                  |
| Smooth rendering | `--smooth` when on                              | on                                                  |

Every start also passes `--pref` (the app's support folder, see below) and
`--fullscreen` (no status bar over the game). Changes apply the next time
the game starts. The Settings tab shows the game's IMEI from `identity.cfg`
(created by the game on its first start). The server test opens a TCP
connection to port 80 (the Arena login) and closes it.

## Game data

Either way works:

- **Import** on the start screen: a ZIP archive or a folder, chosen with
  the system file picker (Files app, iCloud Drive, other providers).
  Select the original `\System\Apps\6RAH\` folder of your Pocket Kingdom
  game card, the whole card, or a ZIP of either. ZIP archives can also be
  opened from other apps ("Open in" / share sheet). The app finds the
  folder that contains `6rah.app` (case-insensitive, up to 8 levels deep),
  checks it against the same list as `k_required` in `src/core/pk_fs.c`
  and stores everything in its private storage.
- **Files app or a computer**: copy the contents of `\System\Apps\6RAH\`
  into a folder `6rah` in the app's own folder (Files app: On My iPhone >
  PhantomKingdom; Finder or iTunes: the device's Files tab). This is the
  counterpart of the Android app's USB folder.

Imported data wins over data in the `6rah` folder. An import is unpacked
into `game.import/` and replaces `game/` only when it holds a complete data
set; paths that leave the folder, more than 50 000 files or more than 4 GB
are refused.

| Folder                                              | Content                                 | In device backups |
| --------------------------------------------------- | --------------------------------------- | ----------------- |
| `Library/Application Support/PhantomKingdom/`       | `save.dat`, `identity.cfg`, `arena.cfg` | yes               |
| `Library/Application Support/PhantomKingdom/game/`  | imported game data                      | no                |
| `Library/Application Support/PhantomKingdom-state/` | save restore journal                    | no                |
| `Documents/6rah/`                                   | game data copied with the Files app     | yes               |

## Save backups

The same as on Android (see [android/README.md](../android/README.md)):
**Export save** writes a ZIP with the encrypted save and `identity.cfg`,
**Restore save** takes such a ZIP or an original N-Gage `save.dat` (with
its `101fd3dd.ini` and the phone's IMEI), and **Export for N-Gage** writes
`save.dat` and `101fd3dd.ini` for a phone. The files are saved and chosen
with the system file pickers. A restore is written to a journal first and
completed before the next game start if it was interrupted.

## Cloud save

**Settings > Cloud save > Sync with iCloud** (off by default) keeps the save
and the N-Gage ID in iCloud key-value storage, so another iPhone or iPad with
the same Apple Account, or a new installation, continues the same kingdom with
the same Arena identity. Arena credentials, settings and game data are not
synced. The rules are the Android app's (see
[android/README.md](../android/README.md)): the start screen syncs when it
opens or comes back, when a game ends, before a game starts, when another
device changed the iCloud copy, and with **Sync now**, never while the game
runs. When only one side changed since the last sync it wins; when both
changed, the app asks which kingdom to keep. A replaced save of this device is
kept in `PhantomKingdom-state/save-before-cloud.zip`.

The app needs the iCloud capability with **Key-value storage** (entitlement
`com.apple.developer.ubiquity-kvstore-identifier` in
`PhantomKingdom.entitlements`). With automatic signing, check under Signing &
Capabilities that iCloud shows Key-value storage for your team.

## PhantomLink account save

**Settings > PhantomLink save** is separate from iCloud and off by default.
Enter the explicit HTTPS origin of a trusted PhantomLink save service (for
example `https://sync.example.org:8443`, without a path), and the existing
Arena username and password. The Arena game host is not used as a fallback.
The server must support the save-sync API and have an HTTPS reverse proxy with
an ordinarily trusted certificate; HTTP and redirects are refused. Basic
credentials go to the chosen server on each request. The server stores one
archive containing the save and N-Gage ID per Arena account; it is not an
encrypted backup and the server operator can read it. Credentials, settings
and game data are not included in the archive. Turning the switch off stops
syncing but does not delete the server copy.

The app checks on start/foreground, before and after a game, and on **Sync
now**, never during a game or another save operation. Local and server changes
are compared against an account-and-origin-specific last common fingerprint.
Different changes require a choice. The app checks the server revision and
local save again when resolving a conflict, and uses conditional writes; if
either changes or a write fails, sync again to reconcile rather than blindly
replacing the server copy. A replaced local save and N-Gage ID are journaled
and saved as `PhantomKingdom-state/save-before-phantomlink.zip`, separately
from the iCloud replacement backup. Export independent backups; each service
can overwrite its own retained backup. If both services are enabled they operate
independently and each may sync the same local save; consider using only one
to avoid repeated conflicts. After an iCloud conflict is resolved or deferred,
PhantomLink reconciliation continues, including at startup and on foreground.
Changing settings or backgrounding cancels pending PhantomLink choices and game
launches. A failed pre-game sync stops that launch; retry or turn PhantomLink
sync off to play offline.

## Controls

Touch: tap a menu entry, list row or button to choose it, swipe to scroll,
long press or two-finger tap to go back. Game controllers (MFi, Xbox,
PlayStation) and hardware keyboards work as on the desktop. See
[docs/USAGE.md](../docs/USAGE.md).

## Building

Requirements: macOS with Xcode 15 or newer (iOS 16 SDK or newer), CMake
3.24 or newer (`brew install cmake`), and network access on the first build
(SDL and SDL_net sources).

    open ios/PhantomKingdom.xcodeproj

Choose the PhantomKingdom scheme and a simulator or device and build. For a
device, select your team under Signing & Capabilities. The first build
phase, **Build engine (CMake)** (`scripts/build-engine.sh`), configures and
builds the top-level CMake project for the selected SDK and architectures
in the target's build folder; later builds only rebuild what changed. To
use local SDL checkouts of the versions in `CMakeLists.txt`, set the build
settings `PK_SDL3_SOURCE` and `PK_SDL3NET_SOURCE` to their folders.

From the command line:

    cd ios
    xcodebuild -scheme PhantomKingdom -destination 'platform=iOS Simulator,name=iPhone 16' test

Debug builds unlock the N-Gage Arena entry without the progress the
original asks for (`PK_DEBUG_UNLOCK_ARENA`), like the Android debug APK.
The unit tests (`PhantomKingdomTests`) cover the ZIP reader, game data
import, save backups (with the Android app's test vectors), cloud save,
settings and the game's command line.

## Game Center

The app reports the achievements and the two ranked leaderboards of the
Android app's Google Play Games integration to Game Center. It is off for
now (build setting `PK_GAME_CENTER = NO`): the Achievements and
Leaderboards buttons on the Game tab are hidden and no events are sent.
To turn it on, create these in App Store Connect (Features > Game Center),
set `PK_GAME_CENTER = YES` and render the store screenshots again without
`--no-game-center` (`scripts/make-screens.py`):

| Type                                       | ID                                               | Notes                                        |
| ------------------------------------------ | ------------------------------------------------ | -------------------------------------------- |
| Achievement                                | `de.ngagesdk.phantomkingdom.pwn_the_world`       | Online Crest                                 |
| Achievement                                | `de.ngagesdk.phantomkingdom.pirates_plundered`   | treasure 1                                   |
| Achievement                                | `de.ngagesdk.phantomkingdom.down_to_earth`       | treasure 2                                   |
| Achievement                                | `de.ngagesdk.phantomkingdom.too_hot_to_handle`   | treasure 3                                   |
| Achievement                                | `de.ngagesdk.phantomkingdom.history_repossessed` | treasure 4                                   |
| Achievement                                | `de.ngagesdk.phantomkingdom.desert_oasis`        | treasure 5                                   |
| Achievement                                | `de.ngagesdk.phantomkingdom.branch_manager`      | treasure 6                                   |
| Achievement                                | `de.ngagesdk.phantomkingdom.heavy_metal_victory` | treasure 7                                   |
| Achievement                                | `de.ngagesdk.phantomkingdom.oblivion_not_today`  | treasure 8                                   |
| Achievement                                | `de.ngagesdk.phantomkingdom.master_of_the_lab`   | Combine, Vault, Rank Up and Upgrade used     |
| Achievement                                | `de.ngagesdk.phantomkingdom.cartographer`        | all 42 areas visited                         |
| Achievement                                | `de.ngagesdk.phantomkingdom.full_house`          | all 49 unit classes owned                    |
| Achievement                                | `de.ngagesdk.phantomkingdom.questing_hero`       | ten item-trade quests (progress in tenths)   |
| Achievement                                | `de.ngagesdk.phantomkingdom.last_one_standing`   | won with one surviving unit                  |
| Achievement                                | `de.ngagesdk.phantomkingdom.home_is_defended`    | online attacker defeated                     |
| Achievement                                | `de.ngagesdk.phantomkingdom.arena_veteran`       | ten ranked wins (progress in tenths)         |
| Achievement                                | `de.ngagesdk.phantomkingdom.conqueror`           | all ten area bosses defeated                 |
| Achievement                                | `de.ngagesdk.phantomkingdom.word_to_your_fabbis` | credits watched to the end                   |
| Leaderboard (classic, high score, integer) | `de.ngagesdk.phantomkingdom.ranked_units_owned`  | total opponent units Owned in ranked battles |
| Leaderboard (classic, high score, integer) | `de.ngagesdk.phantomkingdom.ranked_wins`         | total ranked wins                            |

The titles are those of `tools/achievements/achievements.txt`, the images
can be made with `tools/achievements/pk_achievements.py`. Game Center keeps
only a percentage per achievement and the best score per board, so the app
counts quest and ranked progress and the totals itself and takes over
higher values from Game Center after sign-in. Sign-in is optional; results
played while not signed in are not recorded. Scores are client-reported
and are not cheat-proof.

## App Store

Follow [store/APP_STORE_CONNECT.md](store/APP_STORE_CONNECT.md): every
field App Store Connect asks for, the age rating and App Privacy answers,
Game Center setup, upload and updates. Prepared for it:

| Output                                                                                                   | Where                                                                                                                   |
| -------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------- |
| Store texts (en-US, de-DE): name, subtitle, description, keywords, promotional text, release notes, URLs | `fastlane/metadata/` (fastlane deliver layout)                                                                          |
| Review notes and contact                                                                                 | `fastlane/metadata/review_information/`                                                                                 |
| Screenshots: iPhone 1206 x 2622 and 1320 x 2868, iPad 2064 x 2752                                        | `fastlane/screenshots/en-US/`, made by `scripts/make-screens.py`                                                        |
| App icon 1024 x 1024 (no transparency)                                                                   | `PhantomKingdom/Assets.xcassets/AppIcon.appiconset`, made by `scripts/make-icon.py` from the provided square icon image |
| Privacy manifest (required reason APIs, collected data)                                                  | `PhantomKingdom/PrivacyInfo.xcprivacy`                                                                                  |
| Privacy policy                                                                                           | [PRIVACY.md](PRIVACY.md)                                                                                                |
| fastlane configuration                                                                                   | `fastlane/Appfile`, `fastlane/Deliverfile`                                                                              |

- Bundle ID `de.ngagesdk.phantomkingdom`, version from `MARKETING_VERSION`
  (1.5.0, like the Android app), build number from `CURRENT_PROJECT_VERSION`.
- The app uses no encryption beyond the system's
  (`ITSAppUsesNonExemptEncryption = NO`), no tracking and no camera,
  microphone, location or Bluetooth.
- The screenshots are HTML renders of the start screen; replace them with
  real captures, including the game itself, before publishing.

## Layout

| Folder or file                                    | Content                                                                                                                                                     |
| ------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `PhantomKingdom.xcodeproj`                        | Xcode project: app and unit tests                                                                                                                           |
| `PhantomKingdom/Model/`                           | import (`GameData`, `ZipArchive`), settings, server test, log, save backups, cloud save (`CloudSave`), game start (`GameLauncher`, `GameHost`), Game Center |
| `PhantomKingdom/UI/`                              | start screen user interface                                                                                                                                 |
| `PhantomKingdom/Assets.xcassets`                  | icon, logo, colours                                                                                                                                         |
| `PhantomKingdomTests/`                            | unit tests                                                                                                                                                  |
| `scripts/build-engine.sh`                         | the CMake build phase                                                                                                                                       |
| `scripts/make-icon.py`, `scripts/make-screens.py` | app icon and store screenshots                                                                                                                              |
| `fastlane/`                                       | store texts, screenshots, fastlane configuration                                                                                                            |
| `store/APP_STORE_CONNECT.md`                      | App Store Connect walkthrough                                                                                                                               |
| `PRIVACY.md`                                      | privacy policy                                                                                                                                              |
