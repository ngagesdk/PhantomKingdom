#!/bin/sh
# SPDX-License-Identifier: MIT
#
# Xcode build phase "Build engine (CMake)": builds the game engine of the
# top-level CMake project (pkcore, pkmain = src/main.c as
# pk_embedded_main, SDL3, SDL3_net) as static libraries for the SDK and
# architectures Xcode is building, and copies them to PK_ENGINE_LIB_DIR,
# where the app target links them.
#
# Needs CMake 3.24 or newer (Homebrew, MacPorts or CMake.app) and network
# access on the first build (FetchContent downloads SDL and SDL_net). Local
# checkouts of the same versions can be used instead: set the build
# settings (or environment variables) PK_SDL3_SOURCE and PK_SDL3NET_SOURCE.
set -eu

: "${SRCROOT:?run from Xcode}"
: "${PK_ENGINE_LIB_DIR:?PK_ENGINE_LIB_DIR is not set}"

for d in /opt/homebrew/bin /usr/local/bin /opt/local/bin /Applications/CMake.app/Contents/bin; do
    [ -d "$d" ] && PATH="$PATH:$d"
done
export PATH
if ! command -v cmake >/dev/null 2>&1; then
    echo "error: CMake 3.24 or newer is needed to build the engine (brew install cmake)" >&2
    exit 1
fi

ROOT="$(cd "$SRCROOT/.." && pwd)"
case "$CONFIGURATION" in
    Debug) TYPE=Debug ;;
    *) TYPE=Release ;;
esac
DEPLOY="${IPHONEOS_DEPLOYMENT_TARGET:-16.0}"
ARCH_LIST="$(echo "${ARCHS:-arm64}" | tr ' ' ';')"
BUILD="${PK_ENGINE_BUILD_DIR:-$TARGET_TEMP_DIR/engine}/$PLATFORM_NAME-$TYPE"

# Xcode's environment (compiler and SDK variables of this target) must not
# leak into the engine's own configuration.
run() {
    env -i PATH="$PATH" HOME="$HOME" TMPDIR="${TMPDIR:-/tmp}" DEVELOPER_DIR="${DEVELOPER_DIR:-}" "$@"
}

STAMP="$BUILD/pk-config.txt"
CONFIG="sdk=$PLATFORM_NAME archs=$ARCH_LIST deploy=$DEPLOY type=$TYPE"
if [ ! -f "$BUILD/CMakeCache.txt" ] || [ "$(cat "$STAMP" 2>/dev/null)" != "$CONFIG" ]; then
    rm -rf "$BUILD"
    mkdir -p "$BUILD"
    set --
    [ -n "${PK_SDL3_SOURCE:-}" ] && set -- "$@" "-DFETCHCONTENT_SOURCE_DIR_SDL3=$PK_SDL3_SOURCE"
    [ -n "${PK_SDL3NET_SOURCE:-}" ] && set -- "$@" "-DFETCHCONTENT_SOURCE_DIR_SDL3_NET=$PK_SDL3NET_SOURCE"
    run cmake -S "$ROOT" -B "$BUILD" \
        -G "Unix Makefiles" \
        -DCMAKE_SYSTEM_NAME=iOS \
        -DCMAKE_OSX_SYSROOT="$PLATFORM_NAME" \
        -DCMAKE_OSX_ARCHITECTURES="$ARCH_LIST" \
        -DCMAKE_OSX_DEPLOYMENT_TARGET="$DEPLOY" \
        -DCMAKE_BUILD_TYPE="$TYPE" \
        -DPK_BUILD_TESTS=OFF \
        "$@"
    echo "$CONFIG" > "$STAMP"
fi

JOBS="$(sysctl -n hw.ncpu 2>/dev/null || echo 4)"
run cmake --build "$BUILD" --parallel "$JOBS"

mkdir -p "$PK_ENGINE_LIB_DIR"
for lib in libpkmain.a libpkcore.a libSDL3.a libSDL3_net.a; do
    found="$(find "$BUILD" -name "$lib" -not -path "*/CMakeFiles/*" | head -n 1)"
    if [ -z "$found" ]; then
        echo "error: $lib was not built" >&2
        exit 1
    fi
    cp -p "$found" "$PK_ENGINE_LIB_DIR/$lib"
done
echo "engine libraries in $PK_ENGINE_LIB_DIR"
