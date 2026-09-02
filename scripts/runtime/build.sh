#!/bin/bash
# Build leanclr runtime library.
# Usage: ./build.sh [-os <target>] [-arch <arch>] [-c <config>] [-api <level>] [clean]
#
#   -os     host (default) | android | ios | linux | macos
#   -arch   host arch by default; -os android: arm64 -> arm64-v8a; -os ios: arm64
#   -c      release (default) | debug
#   -api    Android API level, forwarded to build-android.sh; -os android only
#   -deployment-target <ver>  macOS/iOS min OS version, forwarded to
#                             -DCMAKE_OSX_DEPLOYMENT_TARGET. macOS host default 14.0,
#                             iOS default 15.0 (see build-ios.sh).
#   -cmakeargs "<args>"       extra CMake args passed through verbatim (dotnet/runtime style).
#
# Flag names follow dotnet/runtime's build.sh so the mono and leanclr recipes read alike:
#   ./scripts/build.sh runtime -os android -arch arm64 -c release
#   ./scripts/build.sh runtime -os ios     -arch arm64 -c release
# Legacy positional form still works: ./build.sh [Debug|Release] [clean]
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
TARGET_OS=host
ARCH=""
API_LEVEL=""
CMAKE_ARGS=""
DEPLOYMENT_TARGET=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        -os) TARGET_OS="$2"; shift 2 ;;
        -arch) ARCH="$2"; shift 2 ;;
        -c|-config) BUILD_TYPE="$2"; shift 2 ;;
        -api) API_LEVEL="$2"; shift 2 ;;
        -deployment-target|-minversion) DEPLOYMENT_TARGET="$2"; shift 2 ;;
        -cmakeargs) CMAKE_ARGS="$2"; shift 2 ;;
        Debug|Release|debug|release) BUILD_TYPE="$1"; shift ;;
        clean|-clean) CLEAN=1; shift ;;
        android|Android) TARGET_OS=android; shift ;;
        ios|iOS|IOS) TARGET_OS=ios; shift ;;
        *) echo "ERROR: unknown argument '$1'" >&2; exit 1 ;;
    esac
done

# -c takes dotnet-style lowercase; normalize to the CMake configuration name.
BUILD_TYPE="$(leanclr_normalize_build_type "$BUILD_TYPE")"

HOST_OS=linux
if [[ "$(uname -s)" == "Darwin" ]]; then
    HOST_OS=macos
fi
case "$TARGET_OS" in
    osx|mac|macos) TARGET_OS=macos ;;
    win|windows) echo "ERROR: -os windows requires scripts\\build.bat on a Windows host." >&2; exit 1 ;;
esac
# linux/macos are only reachable as a native build; cross-compiling them needs the UE
# toolchain recipe in P7 §14.2, which is not wired into this script.
if [[ "$TARGET_OS" == "$HOST_OS" ]]; then
    TARGET_OS=host
elif [[ "$TARGET_OS" == "linux" || "$TARGET_OS" == "macos" ]]; then
    echo "ERROR: -os $TARGET_OS from a $HOST_OS host is not wired into this script." >&2
    echo "  Build natively on a $TARGET_OS host, or see P7 §14.2 for the UE cross-toolchain cmake recipe." >&2
    exit 1
fi

# Cross targets have their own toolchain wiring.
if [[ "$TARGET_OS" != "host" ]]; then
    if [[ ! -f "$SCRIPT_DIR/build-$TARGET_OS.sh" ]]; then
        echo "ERROR: unknown -os '$TARGET_OS'. Use host, android, ios, linux or macos." >&2
        exit 1
    fi
    CROSS_ARGS=(-c "$BUILD_TYPE")
    if [[ -n "$ARCH" ]]; then
        CROSS_ARGS+=(-arch "$ARCH")
    fi
    if [[ -n "$API_LEVEL" ]]; then
        if [[ "$TARGET_OS" != "android" ]]; then
            echo "ERROR: -api only applies to -os android." >&2
            exit 1
        fi
        CROSS_ARGS+=(-api "$API_LEVEL")
    fi
    if [[ -n "$CMAKE_ARGS" ]]; then
        CROSS_ARGS+=(-cmakeargs "$CMAKE_ARGS")
    fi
    if [[ -n "$DEPLOYMENT_TARGET" ]]; then
        if [[ "$TARGET_OS" != "ios" ]]; then
            echo "ERROR: -deployment-target only applies to -os ios and the macOS host build." >&2
            exit 1
        fi
        CROSS_ARGS+=(-deployment-target "$DEPLOYMENT_TARGET")
    fi
    if [[ "$CLEAN" -eq 1 ]]; then
        CROSS_ARGS+=(clean)
    fi
    exec "$SCRIPT_DIR/build-$TARGET_OS.sh" "${CROSS_ARGS[@]}"
fi

if [[ -n "$API_LEVEL" ]]; then
    echo "ERROR: -api only applies to -os android." >&2
    exit 1
fi

if [[ -n "$DEPLOYMENT_TARGET" ]] && [[ "$HOST_OS" != "macos" ]]; then
    echo "ERROR: -deployment-target only applies to the macOS host build and -os ios." >&2
    exit 1
fi

if [[ -n "$ARCH" ]]; then
    echo "WARNING: -arch $ARCH ignored; the host build always targets the host architecture." >&2
fi

CMAKE_BUILD_DIR="$(leanclr_cmake_build_dir runtime "$BUILD_TYPE")"

echo "Build dir: $CMAKE_BUILD_DIR"
if [[ "$CLEAN" -eq 1 ]]; then
    rm -rf "$CMAKE_BUILD_DIR"
fi
mkdir -p "$CMAKE_BUILD_DIR"

CONFIGURE_ARGS=(-S "$RUNTIME_SRC" -B "$CMAKE_BUILD_DIR" -DCMAKE_BUILD_TYPE="$BUILD_TYPE")
if [[ "$HOST_OS" == "macos" ]]; then
    CONFIGURE_ARGS+=("-DCMAKE_OSX_DEPLOYMENT_TARGET=${DEPLOYMENT_TARGET:-${LEANCLR_MACOS_DEPLOYMENT_TARGET:-14.0}}")
fi
# shellcheck disable=SC2206
CONFIGURE_ARGS+=($CMAKE_ARGS)

cmake "${CONFIGURE_ARGS[@]}"
cmake --build "$CMAKE_BUILD_DIR" -- -j$(nproc 2>/dev/null || sysctl -n hw.ncpu)

echo "Build finished in $CMAKE_BUILD_DIR"
