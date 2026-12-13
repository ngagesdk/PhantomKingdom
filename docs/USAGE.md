# Usage

## Your game data

Copy the contents of `\System\Apps\6RAH\` from your copy of the game (the
folder with `6rah.app`, `pokekin.mbm`, `unit.dat`, `bgm01.pcm`, ...) to a
folder of your choice. Optionally copy `game.id` from the card root too.
Supported build: Pocket Kingdom v. 110804 (`6rah.app` uid3 0x101FD3DD).

Optional: `ceurope.gdr`, the Series 60 font store (from the phone's
`Z:\System\Fonts\` or the N-Gage SDK emulator). When it is in the data
folder the game's text is drawn from it; otherwise the font files in
`assets/fonts` are used.

The program looks for the data in this order: `--data <folder>`, the
`PK_DATA` environment variable, then next to the executable and in the
working directory (`.`, `data/`, `mmc/system/apps/6rah/`, ...). Without a
complete data set it shows which files are missing and exits.

On Android the data goes into the app's folder, see
[android/README.md](../android/README.md). On iOS it is imported on the
start screen or copied into the app's folder with the Files app, see
[ios/README.md](../ios/README.md). On 3DS copy the contents of `6RAH`
into `3ds/PocketKingdom/6rah/` on the SD card. The 3DSX includes the
fallback fonts, so `ceurope.gdr` is optional there too. `game.id` is also
optional; it only supplies the version text shown during loading.

## Save games

Save games use the original `save.dat` layout with its CRC check
(unencrypted). The game saves when the kingdom screen opens. A `save.dat`
copied from the phone is imported when the program is started with that
phone's IMEI: `--imei <15 digits>`.

## Running

    pocketkingdom --data /path/to/6rah

Options: `--lang en|fr|de|it|es`, `--scale N`, `--fullscreen`,
`--audio-rate HZ`, `--no-audio`, `--no-haptics`, `--smooth`, `--online-count`, `--imei DIGITS`,
`--pref DIR`, `--arena-host HOST --arena-test USER PASSWORD`; `--help` lists all.

`--smooth` redraws moving objects, matching text and sprites, camera movement
and curtain transitions at up to 60 FPS between the original frames. Screen
changes, pause screens and scenes using a persistent background fall back to
original frames to avoid visual artifacts. Game logic, timing and sprite-frame
animations retain their original speed; sprite artwork is not interpolated. The
option has no effect on headless `--frames` runs. It is always on for the
Nintendo 3DS.

`--online-count` shows the number of players online, a port addition that is
off by default (the Android app turns it on; see [NETWORK.md](NETWORK.md),
"Players online"). Without it the game looks and behaves as before.

## Keyboard

| Key | N-Gage |
|---|---|
| Arrows / WASD | joypad |
| Enter, Space, 5 | 5 / select |
| F1, Q | left soft key (select, like the original) |
| F2, E, Esc | right soft key (back) |
| Backspace | C (clear) |
| 0-9, *, # | keypad |
| F11 / F12 | fullscreen / screenshot |

In battles the Left and Right keys pan the camera, as in the original.

## Gamepad

A select, B right soft key, X/Start left soft key. On Nintendo 3DS,
B selects and A is the right soft key (back).

## Touch and mouse

| Gesture | Does |
|---|---|
| Tap / left click on a menu entry, list row, button or map cell | moves the cursor there and selects it |
| Tap / left click on a row of a list with an info panel (parties, units, items, shop) | highlights it and shows its info; a tap on the highlighted row selects it |
| Tap / click anywhere on a screen without choices (texts, pop-ups) | 5 (continue) |
| Swipe up / down, mouse wheel | scrolls lists (short menus: moves the cursor) |
| Swipe left / right | left / right (pages, values); in battle pans the battlefield |
| Long press, two-finger tap, right click, the phone's back button | right soft key (back) |
| Tap on the letter's paper / on an amount | opens the on-screen keyboard (numbers: a numeric one) |

In Lab > Upgrade, tapping an upgrade opens a Yes/No confirmation showing its
price before spending loot. This extra touch confirmation is a port deviation;
keyboard and gamepad selection keep the original immediate-purchase behavior.

On the travel map a tap chooses a neighbouring area and a second tap (or a
tap on the panel below) travels there. A tap elsewhere on the map chooses
the neighbour in that direction from the kingdom, also one that is out of
view or on another page.

After winning a spot battle with floors remaining, choose Yes to send the
same party onward. The next floor begins after the normal mission timer.

With touch input the phone gives a short vibration when the game takes a
tap, a swipe step or a back gesture (long press, two-finger tap), so you
know the touch counted; a tap that hits nothing gives none. On Android
this is the system's touch feedback (it follows the "Touch feedback"
setting); on iOS it is UIKit's haptic feedback (it follows the system's
haptics setting). Mouse input never vibrates. `--no-haptics` turns it off
(Android and iOS: start screen, Settings, "Vibrate on touch").

## Online

See [NETWORK.md](NETWORK.md). Each installation gets a synthetic,
persistent, Luhn-valid IMEI with the test prefix `00`, because PhantomLink
binds accounts to the IMEI.
