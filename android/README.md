# Android

One app, PhantomKingdom, with two parts:

- **Start screen** (`MainActivity`, Kotlin, Jetpack Compose): imports the
  game data, holds the PhantomLink server and N-Gage Arena account, and
  starts the game. Its look follows the
  [PhantomLink bridge app](https://github.com/ngagesdk/PhantomLink/tree/main/android).
- **Game** (`PocketKingdomActivity`): the same program as the desktop
  build. The top-level CMake project builds `libSDL3.so` and `libmain.so`
  (the game), and SDL's Java activity (`org.libsdl.app`, taken from the SDL
  source of the version in `PK_SDL3_TAG` at build time) starts it.

The APK contains the program, the font files and the artwork, no game data.

## Start screen

Tabs: **Game** (play, status, import), **Log**, **Settings**.

| Setting            | Goes to the game as             | Default                                             |
| ------------------ | ------------------------------- | --------------------------------------------------- |
| Server address     | `--arena-host` (every start)    | `phantom-kingdom.de`, also used when the field is empty |
| Arena user name    | `--arena-user` (when set)       | empty: the game keeps what `arena.cfg` has          |
| Arena password     | `--arena-pass` (when set)       | empty: as above                                     |
| Imported game data | `--data <folder with 6rah.app>` | not passed for data copied over USB                 |
| Vibrate on touch   | `--no-haptics` when off         | on                                                  |
| Smooth rendering   | `--smooth` when on              | on                                                  |
| Players online     | `--online-count` when on        | on                                                  |

Smooth rendering interpolates movement and transitions without changing the game
speed. Players online shows the number of players in the chosen room under
Scrimmage and Ranked, and on the world map (Map > Move) the number of other
players of your room beside each area while you play online; off keeps the
original look. Changes apply the next time the game starts.

The game saves host, user and password in `arena.cfg` itself
(`pk_arena_set_account`). The Settings tab shows the game's IMEI from
`identity.cfg` (created by the game on its first start). Restoring a save
backup replaces this identity too. The server test opens a TCP connection
to port 80 (the Arena login) and closes it.

The game runs in its own process (`:game`), which ends when the game
closes (`PocketKingdomActivity.onDestroy`), so the native code's static
state is fresh on every start and the start screen is not affected.

## Game data

Either way works:

- **Import** on the start screen: a ZIP archive or a folder, chosen with
  Android's file picker (no storage permission). Select the original
  `\System\Apps\6RAH\` folder of your Pocket Kingdom game card, the whole
  card, or a ZIP of either; ZIPs can also be opened from a file manager
  ("Open with"). The app finds the folder that contains `6rah.app`
  (case-insensitive, up to 8 levels deep), checks it against the same list
  as `k_required` in `src/core/pk_fs.c` and stores everything under
  `files/game/` in the app's private storage, so `game.id` at the card's
  root stays where `pk_data.c` looks for it.
- **Over USB**, as before: copy the contents of `\System\Apps\6RAH\` into
  `Android/data/de.ngagesdk.phantomkingdom/files/6rah/`. The start screen
  recognises it; the game finds it without `--data`.

Imported data wins over USB data. An import is unpacked into
`files/game.import/` and replaces `files/game/` only when it holds a
complete data set; paths that leave the folder, more than 50 000 files or
more than 4 GB are refused. Saves, `identity.cfg` and `arena.cfg` (also in
`files/`) are never touched, and are included in Android backups; the
imported game data is not (`res/xml/backup_rules.xml`,
`res/xml/data_extraction_rules.xml`).

## Save backups

In **Settings > Save backup**, close the game completely, then choose
**Export save** and save the ZIP somewhere outside the app. Copy it to
another device or cloud storage before uninstalling. To restore it, choose
**Restore save**, confirm replacement, and select the ZIP. Both `save.dat`
and `identity.cfg` are restored, so the N-Gage ID and its PhantomLink
account binding move with the save. Arena credentials, settings, and game
data are not included. Export the current save first if you want to keep it.

The ZIP contains encrypted save data with its salt appended and the matching
`identity.cfg`. Because the ID is included alongside the save, this does not
provide confidentiality or prevent tampering; keep the backup private. Only
backups containing encrypted saves are accepted. To import an original N-Gage
save, select `save.dat` with **Restore save**, select the matching four-byte
`C:\System\Shareddata\101fd3dd.ini` from the same phone, and enter that
phone's 15-digit IMEI. The app decrypts and checks the save before replacing
the current save and identity. The IMEI cannot be recovered from the files.
A ZIP backup is checked and restored with its saved identity without prompting.

To move a save to a phone, choose **Export for N-Gage**. Extract the ZIP and
copy `save.dat` to the phone's `System\Apps\6RAH` save folder and
`101fd3dd.ini` to `C:\System\Shareddata`. The phone's IMEI must match the
ID stored in the app. Export does not change the app's identity. Keep separate
backups of both original phone files before replacing them. Android backup may
also preserve saves and identity, subject to device backup settings.

## Cloud save

Google Play builds can keep the save and the N-Gage ID in the player's Play
Games saved games: **Settings > Cloud save > Sync with Play Games** (off by
default; turning it on asks for Play Games sign-in if needed). A second phone
or a new installation then continues the same kingdom with the same Arena
identity. Arena credentials, settings and game data are not synced.

The start screen syncs when it opens, when it comes back from the game, before
the game starts, and with **Sync now**. It never syncs while the game runs (the
game process holds `game.lock`), so nothing is synced during an N-Gage Arena
session and the game itself is unchanged. The saved game (`phantomkingdom-save`)
is a ZIP like a save backup with `save.dat` and `identity.cfg`.

The app remembers a fingerprint of the last synced save. When only this phone
or only the cloud changed since then, that side wins without asking. When both
changed, the app shows both kingdoms (name, points, loot, time) and asks which
one to keep. A save of this phone that the cloud save replaces is kept in
`no_backup/save-before-cloud.zip`. Cloud save is not in GitHub APKs.

## PhantomLink save sync

**Settings > PhantomLink save** separately opts in to storing your save and
N-Gage ID on a PhantomLink server, including in GitHub APKs. Enter the HTTPS
origin provided by the server operator and your existing Arena account; first
create that account by logging in through the game. The server must have its
optional sync service enabled behind HTTPS. The default Arena IP does not imply
that a sync service is available. The archive is accessible to the server
operator and is not encrypted at rest. Do not send credentials to an untrusted
server. Turning the option off stops syncing but does not delete the server copy.
Ask the operator about deletion and backups.

Sync runs on the start screen, before play and with **Sync now**, never while
the game runs. The app tracks the last successful sync separately per server
and account, and asks when both copies changed. Conditional writes prevent
concurrent devices from silently overwriting one another. A replaced local copy
is kept in `no_backup/save-before-phantomlink.zip`. Play Games sync remains a
separate option with its own history; when both are enabled, they run in order
and can each ask about conflicts. Keep an independent backup as well.

## Controls

Touch: tap a menu entry, list row or button to choose it, swipe to scroll,
long press or two-finger tap (or the back button) to go back. Gamepads and
keyboards work as on the desktop. See [docs/USAGE.md](../docs/USAGE.md).

## Building

Requirements: the Android SDK with platform 36, NDK and an SDK CMake 3.24 or
newer, JDK 17 or newer, and network access on the first build (Gradle,
AndroidX/Compose, SDL and SDL_net sources).

    cd android
    ./gradlew assembleDebug -Ppk.cmakeVersion=3.31.6

`-Ppk.cmakeVersion` names the SDK CMake to use (default 3.31.6). With
`-Ppk.sdlSource=/path/to/SDL` the SDL Java files come from a local SDL
checkout of the same version instead of the release archive on GitHub.

The debug APK is in `app/build/outputs/apk/debug/`. Project builds include
Google Play Games Services by default. To build without it, pass
`-Ppk.playGames=false`; CI uses this option for its GitHub APKs.

## Google Play Games Services

Play Games is enabled by `pk.playGames=true` in `gradle.properties`. Play-enabled
debug builds also need a Play Console Android credential for their debug signing
certificate.
Add tester accounts to Play Games Services, publish the eighteen achievements,
two events and two leaderboards before releasing to everyone, and verify
sign-in and both boards on a Play-installed build signed by Google Play.
Configure Questing Hero and Arena Veteran as incremental achievements with ten
steps each. Cloud save needs Saved Games turned on: Play Console, Grow users >
Play Games Services > Setup and management > Configuration, Edit properties,
Saved Games ON, Save. Activation can take up to 24 hours; on a test phone,
clearing the Google Play services app's data makes it available sooner.

The eight saved boss treasures and the Online Crest unlock achievements,
including progress from existing saves. The Online Crest achievement unlocks
when the save has cleared the game or beaten three area bosses. The additional
achievements require using Combine, Vault, Rank Up and Upgrade; visiting all 42
areas; owning all 49 unit classes; completing ten item-trade quests; winning a
battle with exactly one surviving player unit; defeating an online rival who
attacks your kingdom; winning ten ranked PvP battles; defeating all ten area
bosses; and watching the credits through to the end, respectively. Completed
PvP battles in the Ranked room on the preset server count victories and
opponent units that were Owned, not merely Out.
Summoned units, PvE, Scrimmage, custom servers and encounters without a battle
do not count. Sign-in is optional; ranked results played while not signed in
are not recorded.
The boards use cumulative Play Games event totals; event updates are batched by
Google and may take time to appear. Opening the leaderboards refreshes the
server totals and submits them before showing the boards; if a recent result is
still missing, try again later. Scores are client-reported and are not cheat-proof.
Play Games sign-in, achievements and leaderboards are not in GitHub APKs.

## Release signing

Create `android/keystore.properties` (not committed):

    storeFile=upload.jks
    storePassword=...
    keyAlias=...
    keyPassword=...

The CI workflow writes this file from the repository secrets
`ANDROID_KEYSTORE_BASE64` (the keystore, base64), `ANDROID_KEYSTORE_PASSWORD`,
`ANDROID_KEY_ALIAS` and `ANDROID_KEY_PASSWORD`. Without them the release APK
is unsigned and only the debug APK installs.

For Google Play, build a bundle with `./gradlew bundleRelease` or open the
`android` project in Android Studio and choose **Build > Generate Signed
Bundle / APK > Android App Bundle**. Select the upload keystore and the
`release` build variant. The bundle is in `app/build/outputs/bundle/release/`.
Follow [store/PLAY_CONSOLE.md](store/PLAY_CONSOLE.md). Privacy policy:
[PRIVACY.md](PRIVACY.md).

## Artwork and store assets

Everything is made from the two provided PhantomKingdom images by
`tools/make_assets.py`; no new artwork:

| Output                                                  | From                                                                                                 |
| ------------------------------------------------------- | ---------------------------------------------------------------------------------------------------- |
| `res/drawable-nodpi/logo.png` (start screen header)     | the wordmark; a transparent gap in its outline is filled black                                       |
| adaptive icon foreground                                | the ghost-and-wordmark sticker, cut out along its outline, sized to the 66 dp safe zone, soft shadow |
| adaptive icon background                                | a plain patch of the cloth above the sticker                                                         |
| themed (monochrome) icon                                | the sticker's letters, ghost and speed lines                                                         |
| `mipmap-*/ic_launcher.png`, `ic_launcher_round.png`     | both layers flattened, for Android 7 (minSdk 24)                                                     |
| store `icon.png` 512 x 512, `ic_launcher-playstore.png` | the square icon image, scaled                                                                        |
| store `featureGraphic.png` 1024 x 500                   | wordmark and tagline, laid out like PhantomLink's                                                    |

    python3 tools/make_assets.py phantom-kingdom-icon.png wordmark.png .
    python3 tools/make_screens.py fastlane/metadata/android/en-US/images/phoneScreenshots

The screenshots are HTML renders of the start screen (same texts, colours,
layout). Replace them with real captures, including the game itself,
before publishing (`adb exec-out screencap -p > shot.png`). Store texts
(en-US, de-DE) are in `fastlane/metadata/android/`.

## Layout

| Folder or file                                                            | Content                                                                                |
| ------------------------------------------------------------------------- | -------------------------------------------------------------------------------------- |
| `app/src/main/java/de/ngagesdk/phantomkingdom/PocketKingdomActivity.java` | the game (SDL)                                                                         |
| `app/src/main/java/de/ngagesdk/phantomkingdom/*.kt`                       | start screen: import (`GameData`), settings, launch (`GameLauncher`), server test, log |
| `app/src/main/java/de/ngagesdk/phantomkingdom/ui/`                        | start screen user interface                                                            |
| `app/src/main/res/`                                                       | icons, logo, theme, backup rules                                                       |
| `fastlane/metadata/android/`                                              | store texts, icon, feature graphic, screenshots                                        |
| `store/PLAY_CONSOLE.md`                                                   | Play Console walkthrough                                                               |
| `tools/`                                                                  | asset and screenshot generators (Python, Pillow, SciPy, Playwright)                    |
