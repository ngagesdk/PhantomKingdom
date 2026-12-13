# Online play with PhantomLink

The original game reaches N-Gage Arena through the Arena DLLs: a SOAP
login (Community service, TCP 80), SegaChat (Jabber, TCP 5222) and SNAP
(UDP 9090) with a Pocket Kingdom game server behind the room. PhantomLink
(https://github.com/ngagesdk/PhantomLink) emulates all of them; with
`direct = 1` its `gamecommsd` accepts these connections from any client,
which is how the port connects.

## Status

| Part | State |
|---|---|
| Synthetic IMEI (`net/pk_identity.c`) | done |
| Community login, `authenticateUser2` (`net/pk_arena.c`) | done, `--arena-test` |
| SNAP transport: framing, reliability, login (`net/pk_snap.c`) | done |
| SNAP lobby/room flow: Play Now "Scrimmage" or "Ranked" (lobby and room of that name) (`net/pk_online.c`) | done |
| Title "N-Gage Arena": connect screen, kingdom played online (`game/scene_arena.c`) | done |
| Game messages: online (1), keep alive (2), offline (3), moved (5), area search (6 / 134) | done |
| Rival kingdoms: rival bases from the area search (6 / 134), scout (7 / 135), attack (9 / 137, 10 and its echo, seeded battle against the defender's party), "nobody home" / "moved" reports | done |
| Answering other players' scouting and attacks with the defense party | done |
| Chat (18 / 146): Map > Search > Chat, typed on the keyboard; incoming messages pop up | done |
| Global Auction: Shop > Global Auction while online; bid (14 / 142, 15 / 143), exhibit (13 / 141), check exhibits and bids with collection of sales, won items and refunds (16 / 144) (`game/scene_auction.c`) | done |
| Defence: an attack (9) is answered with the defense party (137) and kept; the attacker's 10 starts the battle in the defender's game against the attacker's units, announced by trigger034 | done |
| SegaChat presence | to do |

## Identity

PhantomLink binds an account to the IMEI sent with the first Community
login and afterwards accepts the account only from that IMEI (one account
per IMEI). The port generates one IMEI per installation:

- 15 digits with a valid Luhn check digit;
- prefix `00` (reporting body 00 is reserved for test IMEIs), so it can
  never equal a real N-Gage's IMEI; real phones and PCs share the server's
  account store;
- on most platforms, 12 digits generated from the operating system's
  random source (BCryptGenRandom, arc4random or /dev/urandom);
- on 3DS, 12 digits derived from `CFGU_GenHashConsoleUnique` with a fixed
  application salt. The identifier is console-derived, is sent to the
  server, and is stable only while the underlying console configuration
  remains unchanged;
- on PSP and Vita, 12 digits derived from the console's OpenPSID with a
  platform- and application-specific, non-cryptographic hash. The OpenPSID
  itself is not sent, but the resulting IMEI is a stable device identifier
  sent to the server and is not guaranteed to conceal the original ID;
  emulators may use the same OpenPSID for different installations;
- all console-derived identifiers can collide when mapped to 12 digits;
- stored in `identity.cfg` in the preference folder
  (`SDL_GetPrefPath("ngagesdk", "PocketKingdom")`). Existing files are
  preserved, including identities generated before the 3DS change.

Back up `identity.cfg`, including on consoles: a system operation, hardware
change or emulator setting may change the console identifier. If the 3DS
configuration service or the PSP/Vita OpenPSID call fails when creating a new
identity, startup reports the error rather than generating a random one.
Copying `identity.cfg` moves the account binding to another computer.
`--imei <15 digits>` uses a given IMEI, for example the one of the N-Gage
an account was created with.

## Playing online

    pocketkingdom --data <dir> --arena-host <server> --arena-user <name> --arena-pass <password>

The account is kept in `arena.cfg` next to the save, so later starts need
no options. On first 3DS launch, `3ds/PocketKingdom/arena.cfg` is created
with the default server and empty account fields; an existing file is never
replaced. Enter the Android Arena credentials there to share an account.
The default server is `phantom-kingdom.de`; a host in
`arena.cfg` or `--arena-host` takes precedence. Without a user name and
password in `arena.cfg`, the 3DS uses the console's Nintendo Network ID
(ACT account ID) as the user name and a new random 16-character password,
and writes both to `arena.cfg` right away: the server sets the account's
password at its first login, so back up `arena.cfg` together with
`identity.cfg`. A console without an NNID needs the account in
`arena.cfg`. Found a kingdom offline first; the title's
N-Gage Arena entry then logs in, enters the room Scrimmage and continues
that kingdom online. If a 3DS reports "cannot open the game connection",
`network-error.txt` in `3ds/PocketKingdom/` records the socket setup error
from the most recent such failure. It does not contain the account password;
it is not cleared by a later successful connection.

On PSP and Vita, create `arena.cfg` in the preference folder with these three
lines (using your own account and server):

```ini
host=phantom-kingdom.de
user=your-account
password=your-password
```

On PSP the folder is `ngagesdk/PocketKingdom` inside the game's directory;
on Vita it is `ux0:/data/ngagesdk/PocketKingdom`. The password is stored as
plain text; keep the file private and back it up with `identity.cfg`. See
[BUILD.md](BUILD.md) for the current console networking status.

An area search also lists the other players' kingdoms in the
area; they appear under Map > Attack and Map > Search > Scout. Their games
answer scouting and attacks themselves, so a rival must be online. While
you are online your own defense party (Party > Defense) answers attacks.
The kingdom's appearance is published at login, after each successful
appearance upgrade, and immediately before each area search. This refresh
ensures other players' search results use the current castle, transporter,
mark and colour.

## Players online

With `--online-count` (the Android setting "Players online", on by default
there) the game shows how many players are online; without it nothing is
fetched or drawn (`net/pk_presence.c`):

- under Scrimmage and Ranked on the Play Now screen, a third line in the
  menu's grey: the players in the room under the cursor;
- on the world map (Map > Move) while online: beside each shown area, the
  number of other players of your room whose last reported area it is, in
  the colour of the area name. Areas without players, and areas not found
  yet, stay unchanged.

The numbers come from the server's leaderboard snapshot, `GET /pk/data.json`
on TCP 80 of the Arena host (PhantomLink's `pk_web_root`, see its `pk/`
site README): the array `onlineUsers` with `name`, `areaId` and `mode`.
Your own name is left out of the counts. The request is HTTP/1.0 without
account data; it runs only while one of these screens is shown, at once and
then every 15 seconds (60 seconds after a failure), and counts older than 60
seconds are not shown. A server without the site answers with an error and
the game shows nothing. Like the web map, the area counts only reflect the
last area each game reported.

## Cloud saves on consoles

The 3DS, PSP, and Vita sync the same PhantomLink cloud save as the Android
and iOS apps (`<origin>/v1/phantom-kingdom/save`, one ZIP with `save.dat`
and `identity.cfg` per Arena account; `net/pk_cloud.c`,
`platform/pk_cloud_curl.c`), so a kingdom can move between a phone and a
console:

- The server is `server=` in `cloud.cfg` (written on first start with
  `https://phantom-kingdom.de`); an empty value turns cloud save off. The
  account is the one in `arena.cfg`. Both files are in the preference folder
  (`ngagesdk/PocketKingdom` inside the PSP game folder, or
  `ux0:/data/ngagesdk/PocketKingdom` on Vita). To share a kingdom, both
  devices need the same account: put the phone app's Arena user name and
  password into the console's `arena.cfg` (or the console's into the app).
- At start-up, before the save is read, the server's save has priority:
  it replaces the console's save (and N-Gage ID, so the Arena account
  keeps working) unless the server is unchanged since this console last
  synced. The replaced save is kept in `save-before-phantomlink.zip`.
  Without a server save, the console's save is uploaded.
- After every save the new save is uploaded in the background with
  `If-Match`; if another device uploaded meanwhile, the console stops
  uploading and takes the server's save at the next start.
- When upgrading from a version with the old save fingerprint, if the
  local save differs and the server revision also changed, automatic sync
  stops to preserve both copies. Back up `save.dat` and `identity.cfg`
  before resolving the conflict manually.
- Console builds use libcurl with TLS certificate verification and bundle
  ISRG Root X1 and X2 in `cloud-ca.pem` in the preference folder.
  `cloud.state` records the last synced revision. PSP and Vita builds require
  their SDK's curl package; TLS trust roots are bundled because system stores
  may be outdated.

## Testing against a server

    gamecommsd --direct=1            # on the server, see PhantomLink docs
    pocketkingdom --data <dir> --arena-host <server> --arena-test <user> <password>

The log reports the Community login, the SNAP login and the room.
`--frames N --realtime` runs a client headless (each tick about 10 ms
apart), and `--pref DIR` gives each client its own folder for
`save.dat`, `arena.cfg` and `identity.cfg`, so two clients can play
against each other on one machine:

    pocketkingdom --data <dir> --pref alice --arena-host <server> --arena-user alice --arena-pass pw1 --frames 5000 --realtime --keys ...
    pocketkingdom --data <dir> --pref bob --arena-host <server> --arena-user bob --arena-pass pw2 --frames 5000 --realtime --keys ...

## Rival kingdoms

As in the original (details in [RE_NOTES.md](RE_NOTES.md), "Rival bases
and attacks"):

- An online area search sends 6 and ends when the answer 134 is in. Its
  report turns the kingdoms of the answer into rival bases: formation
  slots with word 47 = 1, counted in area word 1, which replace the rival
  bases of the last search.
- Scout sends 7 and Attack sends 9 (with the battle seed in byte 3); the
  mission ends as soon as the answer is in, or after 110 frames. An attack
  answered with the defender's party sends 10 at once and waits for the
  server to send it back.
- Without an answer, or with result 253 / 254, the report says the
  kingdom has moved and its base goes; result 255 ("nobody home") leaves
  the base.
- Both games seed the generator with the attacker's seed before the
  battle. As in the original, the two games can still play the battle out
  differently.
- Going offline (or losing the connection) drops the rival bases and the
  online missions and frees every party; loading a save drops them, too.
