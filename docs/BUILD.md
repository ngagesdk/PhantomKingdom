# Building

Requirements: CMake 3.24+, a C99 compiler, Git. SDL3 and SDL3_net are
downloaded and built automatically (FetchContent).

    cmake -B build -DCMAKE_BUILD_TYPE=Release
    cmake --build build --config Release
    ctest --test-dir build -C Release

## Platforms

- Windows: Visual Studio 2019+ or MinGW-w64.
- macOS: Xcode command line tools.
- Linux: SDL3's build dependencies for your desktop
  (https://wiki.libsdl.org/SDL3/README-linux#build-dependencies), e.g. on
  Debian/Ubuntu `libx11-dev libxext-dev libxcursor-dev libxi-dev
  libxrandr-dev libxss-dev libwayland-dev libxkbcommon-dev
  libasound2-dev libpulse-dev`.
- Android: a Gradle project in `android/` builds an APK from the same
  sources, see [android/README.md](../android/README.md).
- iOS: an Xcode project in `ios/` builds the app; its first build phase
  configures this CMake project for iOS (`CMAKE_SYSTEM_NAME=iOS`), which
  then builds static libraries (`pkmain` is `src/main.c` built as
  `pk_embedded_main()`), see [ios/README.md](../ios/README.md).

### Nintendo 3DS

Install devkitPro's devkitARM, libctru and 3DS tools, plus CMake, Ninja and
Git. The 3DS cloud-save backend also requires the devkitPro packages
`3ds-curl`, `3ds-mbedtls` and `3ds-zlib`. For example, in WSL with devkitPro
installed at `/opt/devkitpro`:

```sh
sudo dkp-pacman -S 3ds-curl 3ds-mbedtls 3ds-zlib
export DEVKITPRO=/opt/devkitpro
export DEVKITARM=$DEVKITPRO/devkitARM
cmake -S . -B build-3ds -G Ninja \
  -DCMAKE_TOOLCHAIN_FILE="$DEVKITPRO/cmake/3DS.cmake" \
  -DCMAKE_BUILD_TYPE=Release -DPK_BUILD_TESTS=OFF
cmake --build build-3ds --target SDL3_net-static
cmake --build build-3ds --target PhantomKingdom_3dsx
```

The 3DSX includes the fallback font files in RomFS. Copy the contents of
`System/Apps/6RAH` from your own game to `3ds/PocketKingdom/6rah/` on the
SD card; neither `ceurope.gdr` nor `game.id` is required.

The `SDL3_net-static` target includes a libctru wrapper around SDL3_net
3.2.0. It owns the SOC service and its 1 MiB aligned buffer between the
first successful `NET_Init` and final `NET_Quit`; do not independently
initialize or shut down SOC while this wrapper owns it. Destroy network
objects before the final `NET_Quit`. A failed SOC initialization is
reported through `SDL_GetError`. For UDP sockets requesting an automatic local
port, the wrapper tries available ports in the dynamic range instead of binding
port zero, and reports errors if it cannot bind. The wrapper builds a patched
copy of the fetched SDL3_net source without changing the checkout; incompatible
source versions fail configuration. `PK_USE_SYSTEM_SDL` is not supported on 3DS.

This is IPv4-only. SDL3_net's upstream fallback does not enumerate local
interfaces or detect interface changes on this platform, so APIs depending
on interface enumeration, including broadcast discovery, are unavailable.

### Sony PSP

The PSP build uses PSPDEV, its curl package for cloud-save HTTPS, and a
patched copy of the fetched SDL3_net 3.2.0; `PK_USE_SYSTEM_SDL` is not
supported. The adapter uses the PSP network and resolver services for IPv4
TCP and UDP. It does not enumerate interfaces or support IPv6 and interface-
based broadcast discovery. It owns these services
from the first successful `NET_Init` until the final `NET_Quit`; destroy
network objects before the final shutdown.

Configure and build with the PSPDEV toolchain, for example:

```sh
cmake -S . -B build-psp -G Ninja \
  -DCMAKE_TOOLCHAIN_FILE="$PSPDEV/psp/share/pspdev.cmake" \
  -DCMAKE_BUILD_TYPE=Release -DPK_BUILD_TESTS=OFF
cmake --build build-psp
```

The build uses PSPDEV's `create_pbp_file` to fix imports and generate
`build-psp/EBOOT.PBP`; release builds also strip the executable. Copy
`EBOOT.PBP` and the adjacent `assets` directory into the game's PSP folder.

Copy the contents of your own game's `System/Apps/6RAH` directory to
`ngagesdk/PocketKingdom/6rah` inside the game's PSP folder. Configure Wi-Fi
connection 1 in the PSP's Network Settings before starting the game.
Association starts asynchronously, so wait for the connection before
attempting online play. Initialization and access-point failures are logged;
the game can still be played offline. PSP networking has been cross-compiled
but has not yet been verified on hardware or in an emulator.

### PlayStation Vita

Copy the contents of your own game's `System/Apps/6RAH` directory to
`ux0:/data/ngagesdk/PocketKingdom/6rah`. Files such as `6rah.app` must be
inside that folder, and `english/mestext.dat` must be in its `english`
subfolder. Alternatively, place the whole game card root there; the program
also looks in `6rah/system/apps/6rah` for the game files. If startup cannot
find a complete data set, the error and SDL log list the required files that
could not be found or accessed in the recommended location.
The log also reports whether the directory can be inspected and enumerated,
the number of entries visible to the app and up to 20 entry names. On Vita,
it reports native directory read errors as well. These diagnostics are only
written when game data cannot be found.
Configure and connect Wi-Fi in the Vita's system settings before playing online.
The VitaSDK build uses its curl
package and SDK pthread library for cloud-save HTTPS, a patched copy of the
fetched SDL3_net 3.2.0, and native SceNet IPv4 TCP, UDP and DNS;
`PK_USE_SYSTEM_SDL` is not supported. IPv6, interface enumeration and broadcast are unavailable.
Destroy network objects before the final `NET_Quit`, and coordinate SceNet's
process-wide lifetime with any other network subsystem.
The SDK's default DNS timeout and shutdown behavior have not been verified on
hardware. Neither console's networking has been tested on hardware or in an
emulator.

## Options

- `-DPK_USE_SYSTEM_SDL=ON` uses installed SDL3/SDL3_net packages instead.
- `-DPK_ENABLE_ASSET_VIEWER=ON` adds the port-only asset viewer (`--viewer`).
- Debug builds (also the Android debug APK) unlock the N-Gage Arena entry
  on the title screen without the progress the original asks for, to
  test online play; Release builds keep the original rule.
  `-DPK_DEBUG_UNLOCK_ARENA=OFF` turns this off.

The build copies `assets/` next to the executable; `cmake --install` puts
the executable, `assets/` and the license files into one folder.

## Continuous integration

`.github/workflows/continuous-integration.yml` builds and tests Linux and
Windows, builds Android APKs and Nintendo 3DS, PSP and Vita homebrew, and
tests the iOS app in the simulator. The rolling CI release includes the Android
app, 3DSX, PSP ZIP and Vita VPK. The console builds are experimental; packages
contain no game data. The Linux job also runs `tools/check_reset.py`
to check that `pk_reset_all()` (`src/core/pk_reset.h`) resets every static and global
variable of the engine, so the iOS app can start the game more than once
in one process.

## Source layout

    src/core      logging, files, text, random numbers, 6RAH.APP tables
    src/gfx       MBM decoder, frame buffer and image cache, bitmap font
    src/audio     music and sound effects
    src/input     keypad mapping (keyboard, gamepad), touch and mouse gestures
    src/engine    game object, main loop, task objects, text queue
    src/game      modes and objects of the game, data tables, asset viewer
    src/net       identity, Arena login, SNAP
    src/platform  window and presentation
    tests         unit tests (no game data needed)
    android       Android app (Gradle; SDL's Java activity + the CMake project)
    ios           iOS app (Xcode, SwiftUI start screen + the CMake project)
    tools/re      reverse engineering scripts (work on your own copy)
    assets/fonts  the two built-in fonts as PNG atlases + BMFont .fnt files
    docs          documentation
