@echo off
setlocal enabledelayedexpansion
rem Cross-compile the leanclr runtime for Android with the NDK toolchain.
rem Usage: build-android.bat [-arch <arch>] [-c <config>] [-api <level>] [clean]
rem
rem   -arch  arm64 (default, emitted as arm64-v8a) | arm64-v8a | x64 | x86_64 | x86
rem   -c     release (default) | debug
rem   -api   26 (default) - Android API level
rem
rem Toolchain discovery (first hit wins):
rem   SDK    LEANCLR_ANDROID_SDK / ANDROID_HOME / ANDROID_SDK_ROOT / %LOCALAPPDATA%\Android\Sdk
rem   NDK    LEANCLR_ANDROID_NDK / ANDROID_NDK_ROOT / ANDROID_NDK_HOME
rem          / <SDK>\ndk\<LEANCLR_ANDROID_NDK_VERSION> / highest <SDK>\ndk\*
rem   cmake  LEANCLR_CMAKE / <SDK>\cmake\*\bin\cmake.exe / PATH
rem   ninja  LEANCLR_NINJA / <SDK>\cmake\*\bin\ninja.exe / PATH
rem
rem The SDK-bundled cmake/ninja are preferred over PATH because they are version-matched
rem to the NDK: a much newer standalone CMake rejects the NDK's own toolchain file.
rem
rem Overrides: LEANCLR_ANDROID_ABI, LEANCLR_ANDROID_API, LEANCLR_ANDROID_NDK_VERSION

call "%~dp0..\lib\repo-root.bat"
call "%REPO_ROOT%\scripts\lib\out-dir-init.bat"

set "RUNTIME_SRC=%REPO_ROOT%\src\runtime"

set "BUILD_TYPE=Release"
set "CLEAN=0"
set "ARCH_ARG="
set "API_ARG="

:parse_args
if "%~1"=="" goto end_parse
if /i "%~1"=="-arch" goto opt_arch
if /i "%~1"=="-c" goto opt_config
if /i "%~1"=="-config" goto opt_config
if /i "%~1"=="-api" goto opt_api
if /i "%~1"=="Debug" set "BUILD_TYPE=Debug"
if /i "%~1"=="Release" set "BUILD_TYPE=Release"
if /i "%~1"=="clean" set "CLEAN=1"
if /i "%~1"=="-clean" set "CLEAN=1"
shift
goto parse_args

:opt_arch
set "ARCH_ARG=%~2"
shift
shift
goto parse_args

:opt_config
set "BUILD_TYPE=%~2"
shift
shift
goto parse_args

:opt_api
set "API_ARG=%~2"
shift
shift
goto parse_args

:end_parse

if /i "%BUILD_TYPE%"=="debug" set "BUILD_TYPE=Debug"
if /i "%BUILD_TYPE%"=="release" set "BUILD_TYPE=Release"
if not "%BUILD_TYPE%"=="Debug" if not "%BUILD_TYPE%"=="Release" (
    echo ERROR: unknown configuration "%BUILD_TYPE%". Use debug or release.
    exit /b 1
)

if defined ARCH_ARG (
    if /i "%ARCH_ARG%"=="arm64" set "LEANCLR_ANDROID_ABI=arm64-v8a"
    if /i "%ARCH_ARG%"=="arm64-v8a" set "LEANCLR_ANDROID_ABI=arm64-v8a"
    if /i "%ARCH_ARG%"=="x64" set "LEANCLR_ANDROID_ABI=x86_64"
    if /i "%ARCH_ARG%"=="x86_64" set "LEANCLR_ANDROID_ABI=x86_64"
    if /i "%ARCH_ARG%"=="x86" set "LEANCLR_ANDROID_ABI=x86"
    if not defined LEANCLR_ANDROID_ABI (
        echo ERROR: unknown -arch "%ARCH_ARG%" for Android. Use arm64, x64 or x86.
        exit /b 1
    )
)
if defined API_ARG set "LEANCLR_ANDROID_API=%API_ARG%"

rem arm64-v8a only by design: 32-bit armeabi-v7a is out of scope.
if not defined LEANCLR_ANDROID_ABI set "LEANCLR_ANDROID_ABI=arm64-v8a"
rem android-26 is the UE5 minimum SDK, and the first bionic level declaring futimes().
if not defined LEANCLR_ANDROID_API set "LEANCLR_ANDROID_API=26"
rem Pinned to the NDK that UE 5.6 ships; the vendored .a must match the engine toolchain.
if not defined LEANCLR_ANDROID_NDK_VERSION set "LEANCLR_ANDROID_NDK_VERSION=25.1.8937393"

set "ANDROID_SDK="
if defined LEANCLR_ANDROID_SDK set "ANDROID_SDK=%LEANCLR_ANDROID_SDK%"
if not defined ANDROID_SDK if defined ANDROID_HOME set "ANDROID_SDK=%ANDROID_HOME%"
if not defined ANDROID_SDK if defined ANDROID_SDK_ROOT set "ANDROID_SDK=%ANDROID_SDK_ROOT%"
if not defined ANDROID_SDK set "ANDROID_SDK=%LOCALAPPDATA%\Android\Sdk"

set "NDK="
if defined LEANCLR_ANDROID_NDK set "NDK=%LEANCLR_ANDROID_NDK%"
if not defined NDK if defined ANDROID_NDK_ROOT set "NDK=%ANDROID_NDK_ROOT%"
if not defined NDK if defined ANDROID_NDK_HOME set "NDK=%ANDROID_NDK_HOME%"
if not defined NDK if exist "%ANDROID_SDK%\ndk\%LEANCLR_ANDROID_NDK_VERSION%\build\cmake\android.toolchain.cmake" set "NDK=%ANDROID_SDK%\ndk\%LEANCLR_ANDROID_NDK_VERSION%"
if not defined NDK for /d %%D in ("%ANDROID_SDK%\ndk\*") do if exist "%%~fD\build\cmake\android.toolchain.cmake" set "NDK=%%~fD"
if not defined NDK (
    echo ERROR: Android NDK not found.
    echo   Searched: "%ANDROID_SDK%\ndk\%LEANCLR_ANDROID_NDK_VERSION%" and "%ANDROID_SDK%\ndk\*"
    echo   Set LEANCLR_ANDROID_NDK or ANDROID_NDK_ROOT to an NDK root.
    exit /b 1
)
if /i not "%NDK%"=="%ANDROID_SDK%\ndk\%LEANCLR_ANDROID_NDK_VERSION%" (
    echo WARNING: using NDK "%NDK%" instead of the pinned %LEANCLR_ANDROID_NDK_VERSION%.
    echo WARNING: a vendored libleanclr.a must be built with the NDK that UE ships - see P7 section 8.6.
)

set "CMAKE_EXE="
if defined LEANCLR_CMAKE set "CMAKE_EXE=%LEANCLR_CMAKE%"
if not defined CMAKE_EXE for /d %%D in ("%ANDROID_SDK%\cmake\*") do if exist "%%~fD\bin\cmake.exe" set "CMAKE_EXE=%%~fD\bin\cmake.exe"
if not defined CMAKE_EXE for /f "delims=" %%I in ('where cmake 2^>nul') do if not defined CMAKE_EXE set "CMAKE_EXE=%%~fI"
if not defined CMAKE_EXE (
    echo ERROR: cmake not found under "%ANDROID_SDK%\cmake" nor on PATH.
    echo   Set LEANCLR_CMAKE to a cmake executable.
    exit /b 1
)

set "NINJA_EXE="
if defined LEANCLR_NINJA set "NINJA_EXE=%LEANCLR_NINJA%"
if not defined NINJA_EXE for /d %%D in ("%ANDROID_SDK%\cmake\*") do if exist "%%~fD\bin\ninja.exe" set "NINJA_EXE=%%~fD\bin\ninja.exe"
if not defined NINJA_EXE for /f "delims=" %%I in ('where ninja 2^>nul') do if not defined NINJA_EXE set "NINJA_EXE=%%~fI"
if not defined NINJA_EXE (
    echo ERROR: ninja not found under "%ANDROID_SDK%\cmake" nor on PATH.
    echo   Set LEANCLR_NINJA to a ninja executable.
    exit /b 1
)

call "%REPO_ROOT%\scripts\lib\cmake-dir.bat" "runtime" "%BUILD_TYPE%" "Android-%LEANCLR_ANDROID_ABI%"

echo ================================
echo Building leanclr for Android
echo ================================
echo Build Type: %BUILD_TYPE%
echo ABI: %LEANCLR_ANDROID_ABI%
echo API Level: android-%LEANCLR_ANDROID_API%
echo NDK: %NDK%
echo CMake: %CMAKE_EXE%
echo Ninja: %NINJA_EXE%
echo Build Directory: %CMAKE_BUILD_DIR%
echo ================================

if %CLEAN%==1 (
    echo Cleaning build directory...
    if exist "%CMAKE_BUILD_DIR%" rmdir /s /q "%CMAKE_BUILD_DIR%"
)

if not exist "%CMAKE_BUILD_DIR%" mkdir "%CMAKE_BUILD_DIR%"

echo.
echo [1/2] CMake configure...
"%CMAKE_EXE%" -S "%RUNTIME_SRC%" -B "%CMAKE_BUILD_DIR%" -G Ninja ^
    -DCMAKE_MAKE_PROGRAM="%NINJA_EXE%" ^
    -DCMAKE_TOOLCHAIN_FILE="%NDK%\build\cmake\android.toolchain.cmake" ^
    -DANDROID_ABI=%LEANCLR_ANDROID_ABI% ^
    -DANDROID_PLATFORM=android-%LEANCLR_ANDROID_API% ^
    -DCMAKE_BUILD_TYPE=%BUILD_TYPE%
if errorlevel 1 (
    echo ERROR: CMake generation failed.
    echo   If the build tree was configured with another generator or NDK, re-run with "clean".
    exit /b 1
)

echo.
echo [2/2] Building project...
"%CMAKE_EXE%" --build "%CMAKE_BUILD_DIR%" --parallel
if errorlevel 1 (
    echo ERROR: Build failed.
    exit /b 1
)

echo.
echo ================================
echo Build completed successfully.
echo Output: %CMAKE_BUILD_DIR%\libleanclr.a
echo ================================

endlocal
exit /b 0
