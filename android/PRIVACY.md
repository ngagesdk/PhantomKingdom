# PhantomKingdom for Android: Privacy Policy

Last updated: 13 December 2026

PhantomKingdom ("the app") is an open source reimplementation of the
N-Gage game Pocket Kingdom. You play it with the original game files from
your own Pocket Kingdom game card, offline or online through a PhantomLink
server. This policy explains what data the app handles.

## Summary

- The app has no advertising.
- Online play talks to the PhantomLink server set in the app
  (phantom-kingdom.de by default, or an address you enter).
- Optional PhantomLink save sync sends your save, N-Gage ID and Arena account
  credentials to the HTTPS sync server you configure.
- A Play Games-enabled Google Play build also communicates with Google for
  sign-in, achievements and ranked leaderboard events and scores, and, only if
  you turn on cloud save, to store your save and N-Gage ID. GitHub APKs do not
  include Play Games Services.

## Data the app sends to the server you choose

Only when you go online (N-Gage Arena in the game's title menu):

| Data                                                                       | Why                                                                              |
| -------------------------------------------------------------------------- | -------------------------------------------------------------------------------- |
| Arena user name and password                                               | log in to your account on the server                                             |
| N-Gage ID (a random IMEI-shaped number made by the app on its first start) | the server binds your account to it, as the N-Gage Arena did with a phone's IMEI |
| Kingdom name, game and match data                                          | the online game itself                                                           |
| Your Internet (IP) address                                                 | needed for any Internet connection                                               |

With "Players online" on (the default), the game also asks the same server
how many players are online: while it shows the Scrimmage and Ranked choice,
and on the world map while you play online, at most every 15 seconds. This
request (`/pk/data.json`) sends no account data, only your IP address; the
game keeps only the counts and the player names it needs to leave you out
of them, and only while it runs. Turn the setting off and the game makes no
such request.

The server test on the start screen only opens and closes a connection; it
sends nothing. The game protocol is not encrypted, as on the N-Gage. The
server is run by whoever operates it, not by the app's developer; their
own privacy terms apply to it.

### PhantomLink save sync

This separate option is off by default. When enabled, the app sends your Arena
user name and password over HTTPS to the configured sync server, and stores your
save and N-Gage ID there. The server operator can access the archive; it is not
end-to-end encrypted. Sync does not upload imported game files or settings.
The server also receives your IP address. Turning sync off stops uploads and
downloads but does not delete the stored copy; contact the server operator about
retention and deletion. Their privacy terms apply.

## Google Play Games Services

In Play Games-enabled builds, Google may authenticate your Play Games profile
and process your profile, achievement progress (including boss treasures and
other in-game milestones), ranked PvP event totals and leaderboard scores.
Other players may see leaderboard entries. Google handles this data under its
[privacy policy](https://policies.google.com/privacy) and Play Games settings.
The app does not require Play Games sign-in to play;
ranked results are not recorded when you are not signed in. Manage your Play
Games profile and game data through Google's settings or support.

### Cloud save

Cloud save is off unless you turn it on in Settings. When it is on, the app
stores your save and your N-Gage ID as a saved game in your Play Games
account, so another phone signed in to the same account can continue your
kingdom. The saved game is visible only to you. Arena user name, password,
settings and imported game files are never uploaded to Play Games. Turning
cloud save off stops syncing; the stored saved game can be deleted in your Google Play
Games settings. Google handles this data under its privacy policy.

## Data stored on your phone

- The game files you import. They are copied into the app's private
  storage, never uploaded, and excluded from backups. "Remove game data"
  deletes them. Files you copy over USB stay where you put them.
- Your saves, settings, the N-Gage ID and the Arena account (server, user
  name, password). These are included in Android's device backup, if you
  have it turned on, so your kingdom survives a phone change.
- Progress toward Master of the Lab and Cartographer, kept in app preferences
  so it survives game restarts and can be submitted after Play Games sign-in.
- A log of app events, kept in memory while the app runs. It is only
  shared if you tap "Share log" yourself.
- If you choose "Export save", a ZIP containing an encrypted save and its
  N-Gage ID is written to the location you select. The ZIP itself is not
  encrypted, so anyone with it has the ID needed to decrypt the save. "Export
  for N-Gage" writes a ZIP containing an encrypted save and its separate salt,
  using the app's stored N-Gage ID. Neither is uploaded by the app; your chosen storage provider handles the file under
  its own terms.

Uninstalling the app deletes its private data, but not a separately exported
backup.

## Permissions

- Internet: online play, the players online count and the server test.
- Vibration: game feedback.
- No storage permission: you pick the files to import with Android's own
  file picker, which grants access to those files only.

## Children

The app is not directed at children under 13.

## Changes and contact

Changes to this policy are published in the project repository.
Questions: mail@michael-fitzmayer.de
