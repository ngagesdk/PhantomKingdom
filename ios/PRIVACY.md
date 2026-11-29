# PhantomKingdom for iOS: Privacy Policy

Last updated: 29 November 2026

PhantomKingdom ("the app") is an open source reimplementation of the
N-Gage game Pocket Kingdom. You play it with the original game files from
your own Pocket Kingdom game card, offline or online through a PhantomLink
server. This policy explains what data the app handles on iPhone and iPad.

## Summary

- The app has no advertising, no tracking and no analytics.
- Online play talks to the PhantomLink server set in the app
  (188.68.43.183 by default, or an address you enter).
- The current version does not use Game Center. When a later version
  adds it, Apple handles your Game Center profile, achievements and
  leaderboard scores; see "Game Center" below.
- Only if you turn on cloud save, your save and N-Gage ID are stored in
  your iCloud account; see "Cloud save" below.

## Data the app sends to the server you choose

Only when you go online (N-Gage Arena in the game's title menu):

| Data | Why |
|---|---|
| Arena user name and password | log in to your account on the server |
| N-Gage ID (a random IMEI-shaped number made by the app on its first start) | the server binds your account to it, as the N-Gage Arena did with a phone's IMEI |
| Kingdom name, game and match data | the online game itself |
| Your Internet (IP) address | needed for any Internet connection |

The server test on the start screen only opens and closes a connection; it
sends nothing. The game protocol is not encrypted, as on the N-Gage. The
server is run by whoever operates it, not necessarily by the app's
developer; their own privacy terms apply to it.

## Game Center

This section applies only to versions that offer Game Center (the
Achievements and Leaderboards buttons on the Game tab); the current version
does not. Game Center sign-in is optional. When you are signed in, the app reports
achievement progress (including boss treasures and other in-game
milestones) and ranked leaderboard scores (opponent units Owned and ranked
wins) to Game Center. Other players may see leaderboard entries. Apple
handles this data under its privacy policy
(https://www.apple.com/legal/privacy/) and your Game Center settings.
Ranked results are not recorded when you are not signed in.

## Cloud save

Cloud save is off unless you turn it on in Settings. When it is on, the app
stores your save and your N-Gage ID in your iCloud account (iCloud
key-value storage), so your other devices with the same Apple Account can
continue your kingdom. Only you can read it. Arena user name, password,
settings and imported game files are never uploaded. Turning cloud save off
stops syncing. Apple handles this data under its privacy policy
(https://www.apple.com/legal/privacy/) and your iCloud settings.

## Data stored on your device

- The game files you import. They are copied into the app's private
  storage, never uploaded, and excluded from device backups. "Remove game
  data" deletes them. Files you copy into the app's folder with the Files
  app stay where you put them.
- Your saves, settings, the N-Gage ID and the Arena account (server and
  user name). These are included in your iCloud or computer backup, if you
  have it turned on, so your kingdom survives a device change. The Arena
  password is kept in the iOS keychain on this device only.
- Counters for achievements and ranked totals (for example the visited
  areas), kept in the app's settings so they survive restarts and can be
  reported after Game Center sign-in.
- A log of app events, kept in memory while the app runs. It is only
  shared if you tap the share button yourself.
- If you choose "Export save", a ZIP containing an encrypted save and its
  N-Gage ID is written to the location you select. The ZIP itself is not
  encrypted, so anyone with it has the ID needed to decrypt the save.
  "Export for N-Gage" writes a ZIP containing an encrypted save and its
  separate salt, using the app's stored N-Gage ID. Neither is uploaded by
  the app; your chosen storage location handles the file under its own
  terms.

Deleting the app deletes its data on the device, but not a separately
exported backup or a device backup.

## Permissions

The app asks for no permissions. You pick the files to import with the
system file picker, which grants access to those files only. It does not
use the camera, microphone, location, contacts, photos or Bluetooth.

## Children

The app is not directed at children under 13.

## Changes and contact

Changes to this policy are published in the project repository.
Questions: mail@michael-fitzmayer.de
