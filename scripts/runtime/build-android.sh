#!/bin/bash
# Cross-compile the leanclr runtime for Android with the NDK toolchain.
# Usage: ./build-android.sh [-arch <arch>] [-c <config>] [-api <level>] [-cmakeargs "<args>"] [clean]
#
#   -arch  arm64 (default, emitted as arm64-v8a) | arm64-v8a | x64 | x86_64 | x86
#   -c     release (default) | debug
#   -api   26 (default) - Android API level
#   -cmakeargs "<args>"  extra CMake args passed through verbatim
#
# Toolchain discovery (first hit wins):
#   SDK    LEANCLR_ANDROID_SDK / ANDROID_HOME / ANDROID_SDK_ROOT
#          / ~/Library/Android/sdk (macOS) / ~/Android/Sdk (Linux)
#   NDK    LEANCLR_ANDROID_NDK / ANDROID_NDK_ROOT / ANDROID_NDK_HOME
#          / <SDK>/ndk/<LEANCLR_ANDROID_NDK_VERSION> / highest <SDK>/ndk/*
#   cmake  LEANCLR_CMAKE / <SDK>/cmake/*/bin/cmake / PATH
#   ninja  LEANCLR_NINJA / <SDK>/cmake/*/bin/ninja / PATH
#
# The SDK-bundled cmake/ninja are preferred over PATH because they are version-matched
# to the NDK: a much newer standalone CMake rejects the NDK's own toolchain file.
#
# Overrides: LEANCLR_ANDROID_ABI, LEANCLR_ANDROID_API, LEANCLR_ANDROID_NDK_VERSION
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../lib/out-dir.sh
source "$SCRIPT_DIR/../lib/out-dir.sh"
# shellcheck source=../lib/build-args.sh
source "$SCRIPT_DIR/../lib/build-args.sh"

REPO_ROOT="$(leanclr_repo_root)"
RUNTIME_SRC="$REPO_ROOT/src/runtime"

BUILD_TYPE=Release
CLEAN=0
ARCH_ARG=""
API_ARG=""
CMAKE_ARGS=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        -arch) ARCH_ARG="$2"; shift 2 ;;
        -c|-config) BUILD_TYPE="$2"; shift 2 ;;
        -api) API_ARG="$2"; shift 2 ;;
        -cmakeargs) CMAKE_ARGS="$2"; shift 2 ;;
        Debug|Release|debug|release) BUILD_TYPE="$1"; shift ;;
        clean|-clean) CLEAN=1; shift ;;
        *) echo "ERROR: unknown argument '$1'" >&2; exit 1 ;;
    esac
done

BUILD_TYPE="$(leanclr_normalize_build_type "$BUILD_TYPE")"

# arm64-v8a only by design: 32-bit armeabi-v7a is out of scope.
ABI="${LEANCLR_ANDROID_ABI:-arm64-v8a}"
if [[ -n "$ARCH_ARG" ]]; then
    case "$ARCH_ARG" in
        arm64|arm64-v8a) ABI=arm64-v8a ;;
        x64|x86_64) ABI=x86_64 ;;
        x86) ABI=x86 ;;
        *) echo "ERROR: unknown -arch '$ARCH_ARG' for Android. Use arm64, x64 or x86." >&2; exit 1 ;;
    esac
fi
# android-26 is the UE5 minimum SDK, and the first bionic level declaring futimes().
API="${API_ARG:-${LEANCLR_ANDROID_API:-26}}"
# Pinned to the NDK that UE 5.6 ships; the vendored .a must match the engine toolchain.
NDK_VERSION="${LEANCLR_ANDROID_NDK_VERSION:-25.1.8937393}"

SDK="${LEANCLR_ANDROID_SDK:-${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}}"
if [[ -z "$SDK" ]]; then
    if [[ -d "$HOME/Library/Android/sdk" ]]; then
        SDK="$HOME/Library/Android/sdk"
    else
        SDK="$HOME/Android/Sdk"
    fi
fi

PINNED_NDK="$SDK/ndk/$NDK_VERSION"
NDK="${LEANCLR_ANDROID_NDK:-${ANDROID_NDK_ROOT:-${ANDROID_NDK_HOME:-}}}"
if [[ -z "$NDK" ]]; then
    if [[ -f "$PINNED_NDK/build/cmake/android.toolchain.cmake" ]]; then
        NDK="$PINNED_NDK"
    else
        for d in "$SDK"/ndk/*; do
            if [[ -f "$d/build/cmake/android.toolchain.cmake" ]]; then
                NDK="$d"
            fi
        done
    fi
fi
if [[ -z "$NDK" ]]; then
    echo "ERROR: Android NDK not found." >&2
    echo "  Searched: $PINNED_NDK and $SDK/ndk/*" >&2
    echo "  Set LEANCLR_ANDROID_NDK or ANDROID_NDK_ROOT to an NDK root." >&2
    exit 1
fi
if [[ "$NDK" != "$PINNED_NDK" ]]; then
    echo "WARNING: using NDK '$NDK' instead of the pinned $NDK_VERSION." >&2
    echo "WARNING: a vendored libleanclr.a must be built with the NDK that UE ships (P7 §8.6)." >&2
fi

CMAKE_BIN="${LEANCLR_CMAKE:-}"
if [[ -z "$CMAKE_BIN" ]]; then
    for d in "$SDK"/cmake/*; do
        if [[ -x "$d/bin/cmake" ]]; then
            CMAKE_BIN="$d/bin/cmake"
        fi
    done
fi
if [[ -z "$CMAKE_BIN" ]]; then
    CMAKE_BIN="$(command -v cmake || true)"
fi
if [[ -z "$CMAKE_BIN" ]]; then
    echo "ERROR: cmake not found under $SDK/cmake nor on PATH. Set LEANCLR_CMAKE." >&2
    exit 1
fi

NINJA_BIN="${LEANCLR_NINJA:-}"
if [[ -z "$NINJA_BIN" ]]; then
    for d in "$SDK"/cmake/*; do
        if [[ -x "$d/bin/ninja" ]]; then
            NINJA_BIN="$d/bin/ninja"
        fi
    done
fi
if [[ -z "$NINJA_BIN" ]]; then
    NINJA_BIN="$(command -v ninja || true)"
fi
if [[ -n "$NINJA_BIN" ]]; then
    GENERATOR=Ninja
else
    GENERATOR="Unix Makefiles"
fi

CMAKE_BUILD_DIR="$(leanclr_cmake_build_dir runtime "$BUILD_TYPE" "Android-$ABI")"

echo "================================"
echo "Building leanclr for Android"
echo "================================"
echo "Build Type: $BUILD_TYPE"
echo "ABI: $ABI"
echo "API Level: android-$API"
echo "NDK: $NDK"
echo "Generator: $GENERATOR"
echo "CMake: $CMAKE_BIN"
echo "Ninja: $NINJA_BIN"
echo "Build dir: $CMAKE_BUILD_DIR"
echo "================================"

if [[ "$CLEAN" -eq 1 ]]; then
    rm -rf "$CMAKE_BUILD_DIR"
fi
mkdir -p "$CMAKE_BUILD_DIR"

CONFIGURE_ARGS=(
    -S "$RUNTIME_SRC" -B "$CMAKE_BUILD_DIR" -G "$GENERATOR"
    -DCMAKE_TOOLCHAIN_FILE="$NDK/build/cmake/android.toolchain.cmake"
    -DANDROID_ABI="$ABI"
    -DANDROID_PLATFORM="android-$API"
    -DCMAKE_BUILD_TYPE="$BUILD_TYPE"
)
if [[ -n "$NINJA_BIN" ]]; then
    CONFIGURE_ARGS+=(-DCMAKE_MAKE_PROGRAM="$NINJA_BIN")
fi
# shellcheck disable=SC2206
CONFIGURE_ARGS+=($CMAKE_ARGS)

"$CMAKE_BIN" "${CONFIGURE_ARGS[@]}"
"$CMAKE_BIN" --build "$CMAKE_BUILD_DIR" --parallel

echo "Build finished: $CMAKE_BUILD_DIR/libleanclr.a"
