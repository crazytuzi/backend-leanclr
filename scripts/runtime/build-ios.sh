#!/bin/bash
# Cross-compile the leanclr runtime for iOS. Requires macOS + Xcode.
# Usage: ./build-ios.sh [-arch <arch>] [-c <config>] [-deployment-target <ver>] [-cmakeargs "<args>"] [clean]
#
#   -arch  arm64 (default)
#   -c     release (default) | debug
#   -deployment-target <ver>  iOS min OS version (overrides LEANCLR_IOS_DEPLOYMENT_TARGET)
#   -cmakeargs "<args>"       extra CMake args passed through verbatim
#
# Pure interpreter, no JIT: the resulting static library generates no executable
# memory, so it satisfies the iOS W^X restriction without an AOT pipeline.
#
# Overrides:
#   LEANCLR_IOS_ARCH               arm64 (default)
#   LEANCLR_IOS_DEPLOYMENT_TARGET  15.0 (default)
#   LEANCLR_IOS_SYSROOT            iphoneos (default) | iphonesimulator
#   LEANCLR_CMAKE / LEANCLR_NINJA  explicit tool paths
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../lib/out-dir.sh
source "$SCRIPT_DIR/../lib/out-dir.sh"
# shellcheck source=../lib/build-args.sh
source "$SCRIPT_DIR/../lib/build-args.sh"

REPO_ROOT="$(leanclr_repo_root)"
RUNTIME_SRC="$REPO_ROOT/src/runtime"

if [[ "$(uname -s)" != "Darwin" ]]; then
    echo "ERROR: iOS cross-compilation requires macOS and Xcode (host is $(uname -s))." >&2
    exit 1
fi

BUILD_TYPE=Release
CLEAN=0
ARCH_ARG=""
DEPLOYMENT_TARGET_ARG=""
CMAKE_ARGS=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        -arch) ARCH_ARG="$2"; shift 2 ;;
        -c|-config) BUILD_TYPE="$2"; shift 2 ;;
        -deployment-target|-minversion) DEPLOYMENT_TARGET_ARG="$2"; shift 2 ;;
        -cmakeargs) CMAKE_ARGS="$2"; shift 2 ;;
        Debug|Release|debug|release) BUILD_TYPE="$1"; shift ;;
        clean|-clean) CLEAN=1; shift ;;
        *) echo "ERROR: unknown argument '$1'" >&2; exit 1 ;;
    esac
done

BUILD_TYPE="$(leanclr_normalize_build_type "$BUILD_TYPE")"

ARCH="${ARCH_ARG:-${LEANCLR_IOS_ARCH:-arm64}}"
DEPLOYMENT_TARGET="${DEPLOYMENT_TARGET_ARG:-${LEANCLR_IOS_DEPLOYMENT_TARGET:-15.0}}"
SYSROOT="${LEANCLR_IOS_SYSROOT:-iphoneos}"

if ! xcrun --sdk "$SYSROOT" --show-sdk-path >/dev/null 2>&1; then
    echo "ERROR: SDK '$SYSROOT' not available. Install Xcode and run 'xcode-select --install'." >&2
    exit 1
fi

CMAKE_BIN="${LEANCLR_CMAKE:-$(command -v cmake || true)}"
if [[ -z "$CMAKE_BIN" ]]; then
    echo "ERROR: cmake not found on PATH. Set LEANCLR_CMAKE." >&2
    exit 1
fi

# Ninja preferred; Unix Makefiles is the single-config fallback so the archive
# still lands at the build-tree root (an Xcode generator would nest it per-config).
NINJA_BIN="${LEANCLR_NINJA:-$(command -v ninja || true)}"
if [[ -n "$NINJA_BIN" ]]; then
    GENERATOR=Ninja
else
    GENERATOR="Unix Makefiles"
fi

CMAKE_BUILD_DIR="$(leanclr_cmake_build_dir runtime "$BUILD_TYPE" "iOS-$ARCH")"

echo "================================"
echo "Building leanclr for iOS"
echo "================================"
echo "Build Type: $BUILD_TYPE"
echo "Architecture: $ARCH"
echo "SDK: $SYSROOT (deployment target $DEPLOYMENT_TARGET)"
echo "Generator: $GENERATOR"
echo "CMake: $CMAKE_BIN"
echo "Build dir: $CMAKE_BUILD_DIR"
echo "================================"

if [[ "$CLEAN" -eq 1 ]]; then
    rm -rf "$CMAKE_BUILD_DIR"
fi
mkdir -p "$CMAKE_BUILD_DIR"

CONFIGURE_ARGS=(
    -S "$RUNTIME_SRC" -B "$CMAKE_BUILD_DIR" -G "$GENERATOR"
    -DCMAKE_SYSTEM_NAME=iOS
    -DCMAKE_OSX_ARCHITECTURES="$ARCH"
    -DCMAKE_OSX_DEPLOYMENT_TARGET="$DEPLOYMENT_TARGET"
    -DCMAKE_OSX_SYSROOT="$SYSROOT"
    -DCMAKE_BUILD_TYPE="$BUILD_TYPE"
    # Cross build: probe the compiler by compiling only. Without this CMake links a
    # test executable during ABI detection and fails.
    -DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY
)
if [[ -n "$NINJA_BIN" ]]; then
    CONFIGURE_ARGS+=(-DCMAKE_MAKE_PROGRAM="$NINJA_BIN")
fi
# shellcheck disable=SC2206
CONFIGURE_ARGS+=($CMAKE_ARGS)

"$CMAKE_BIN" "${CONFIGURE_ARGS[@]}"
"$CMAKE_BIN" --build "$CMAKE_BUILD_DIR" --parallel

echo "Build finished: $CMAKE_BUILD_DIR/libleanclr.a"
echo "Verify with: lipo -info <lib>  /  otool -l <obj> | grep -A3 LC_BUILD_VERSION  (expect platform 2)"
