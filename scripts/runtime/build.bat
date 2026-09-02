@echo off
setlocal enabledelayedexpansion
rem Build leanclr runtime library.
rem Usage: build.bat [-os <target>] [-arch <arch>] [-c <config>] [-api <level>] [clean] [shared] [sln]
rem
rem   -os     windows (default) | android | ios | linux | macos
rem   -arch   x64 (default) | x86 | arm64        rem -os android: arm64 -> arm64-v8a
rem   -c      release (default) | debug
rem   -api    Android API level, forwarded to build-android.bat; -os android only
rem   -vs     17/22/2022 (VS 2022) | 18/26/2026 (VS 2026); auto-detected for Windows builds
rem
rem Flag names follow dotnet/runtime's build.sh so the mono and leanclr recipes read alike:
rem   scripts\build.bat runtime -os android -arch arm64 -c release
rem Legacy positional form still works: build.bat [Debug|Release] [x64|x86] [clean] [shared] [sln]

rem Capture the script directory up front: the parse loop below shifts, and plain
rem "shift" renumbers %0 too, so %~dp0 is no longer this script after parsing.
set "SCRIPT_DIR=%~dp0"

call "%~dp0..\lib\repo-root.bat"
call "%REPO_ROOT%\scripts\lib\out-dir-init.bat"

set "RUNTIME_SRC=%REPO_ROOT%\src\runtime"

set BUILD_TYPE=Release
set "ARCH="
set "API_LEVEL="
set "VS_ARG="
set "VS_VERSION="
set "VSW=%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe"
set CLEAN=0
set BUILD_SHARED=0
set GENERATE_SLN=0
set TARGET_OS=windows

:parse_args
if "%~1"=="" goto end_parse
if /i "%~1"=="-os" goto opt_os
if /i "%~1"=="-arch" goto opt_arch
if /i "%~1"=="-c" goto opt_config
if /i "%~1"=="-config" goto opt_config
if /i "%~1"=="-api" goto opt_api
if /i "%~1"=="-vs" goto opt_vs
if /i "%~1"=="sln" (set GENERATE_SLN=1) & goto next_arg
if /i "%~1"=="Debug" (set BUILD_TYPE=Debug) & goto next_arg
if /i "%~1"=="Release" (set BUILD_TYPE=Release) & goto next_arg
if /i "%~1"=="clean" (set CLEAN=1) & goto next_arg
if /i "%~1"=="-clean" (set CLEAN=1) & goto next_arg
if /i "%~1"=="x86" (set ARCH=x86) & goto next_arg
if /i "%~1"=="x64" (set ARCH=x64) & goto next_arg
if /i "%~1"=="shared" (set BUILD_SHARED=1) & goto next_arg
if /i "%~1"=="android" (set TARGET_OS=android) & goto next_arg
if /i "%~1"=="ios" (set TARGET_OS=ios) & goto next_arg
echo ERROR: unknown argument "%~1".
endlocal
exit /b 1

:next_arg
shift
goto parse_args

:opt_os
set "TARGET_OS=%~2"
shift
shift
goto parse_args

:opt_arch
set "ARCH=%~2"
shift
shift
goto parse_args

:opt_config
set "BUILD_TYPE=%~2"
shift
shift
goto parse_args

:opt_api
set "API_LEVEL=%~2"
shift
shift
goto parse_args

:opt_vs
set "VS_ARG=%~2"
shift
shift
goto parse_args

:end_parse

if defined VS_ARG (
    if /i "%VS_ARG%"=="17" set "VS_VERSION=17 2022"
    if /i "%VS_ARG%"=="22" set "VS_VERSION=17 2022"
    if /i "%VS_ARG%"=="2022" set "VS_VERSION=17 2022"
    if /i "%VS_ARG%"=="18" set "VS_VERSION=18 2026"
    if /i "%VS_ARG%"=="26" set "VS_VERSION=18 2026"
    if /i "%VS_ARG%"=="2026" set "VS_VERSION=18 2026"
)
if defined VS_ARG if not defined VS_VERSION (
    echo ERROR: unknown -vs "%VS_ARG%". Use 17/22/2022 for VS 2022, or 18/26/2026 for VS 2026.
    endlocal
    exit /b 1
)
if not defined VS_VERSION (
    if exist "%VSW%" for /f "tokens=1 delims=." %%V in ('"%VSW%" -latest -property installationVersion 2^>nul') do (
        if "%%V"=="18" set "VS_VERSION=18 2026"
        if "%%V"=="17" set "VS_VERSION=17 2022"
    )
)
if not defined VS_VERSION set "VS_VERSION=17 2022"

rem -c takes dotnet-style lowercase; normalize to the CMake configuration name.
if /i "%BUILD_TYPE%"=="debug" set BUILD_TYPE=Debug
if /i "%BUILD_TYPE%"=="release" set BUILD_TYPE=Release
if not "%BUILD_TYPE%"=="Debug" if not "%BUILD_TYPE%"=="Release" (
    echo ERROR: unknown configuration "%BUILD_TYPE%". Use debug or release.
    endlocal
    exit /b 1
)

if /i "%TARGET_OS%"=="win" set TARGET_OS=windows
if /i "%TARGET_OS%"=="osx" set TARGET_OS=macos
if /i "%TARGET_OS%"=="mac" set TARGET_OS=macos

if defined API_LEVEL if /i not "%TARGET_OS%"=="android" (
    echo ERROR: -api only applies to -os android.
    endlocal
    exit /b 1
)

rem Cross targets have their own toolchain wiring; the VS generator options above do not apply.
if /i "%TARGET_OS%"=="android" goto build_android
if /i "%TARGET_OS%"=="ios" goto build_ios
if /i "%TARGET_OS%"=="linux" goto build_linux
if /i "%TARGET_OS%"=="macos" goto no_cross
if /i not "%TARGET_OS%"=="windows" goto bad_os

if not defined ARCH set ARCH=x64
if /i not "%ARCH%"=="x64" if /i not "%ARCH%"=="x86" (
    echo ERROR: -os windows supports -arch x64 or x86, got "%ARCH%".
    endlocal
    exit /b 1
)

if %GENERATE_SLN%==1 (
    call "%REPO_ROOT%\scripts\lib\cmake-dir.bat" "runtime" "vs-sln" "%ARCH%"
) else (
    call "%REPO_ROOT%\scripts\lib\cmake-dir.bat" "runtime" "%BUILD_TYPE%" "%ARCH%"
)

echo ================================
if %GENERATE_SLN%==1 (
    echo Generate Visual Studio solution
) else (
    echo Building leanclr
)
echo ================================
if %GENERATE_SLN%==1 (
    echo Mode: sln only ^(no compile^)
) else (
    echo Build Type: %BUILD_TYPE%
)
echo Architecture: %ARCH%
echo Build Directory: %CMAKE_BUILD_DIR%
echo ================================

if %CLEAN%==1 (
    echo Cleaning build directory...
    if exist "%CMAKE_BUILD_DIR%" rmdir /s /q "%CMAKE_BUILD_DIR%"
)

if not exist "%CMAKE_BUILD_DIR%" mkdir "%CMAKE_BUILD_DIR%"

call "%REPO_ROOT%\scripts\lib\cmake-ensure-platform.bat"

echo.
if %GENERATE_SLN%==1 (
    echo CMake configure ^(generate .sln^)...
) else (
    echo [1/2] CMake configure...
)
if %BUILD_SHARED%==1 (
    cmake -S "%RUNTIME_SRC%" -B "%CMAKE_BUILD_DIR%" -G "Visual Studio %VS_VERSION%" -A %CMAKE_GENERATOR_ARCH% -DBUILD_SHARED_LEANCLR=ON
) else (
    cmake -S "%RUNTIME_SRC%" -B "%CMAKE_BUILD_DIR%" -G "Visual Studio %VS_VERSION%" -A %CMAKE_GENERATOR_ARCH%
)
if errorlevel 1 (
    echo ERROR: CMake generation failed.
    exit /b 1
)

if %GENERATE_SLN%==1 (
    echo.
    set "SLN="
    for %%F in ("%CMAKE_BUILD_DIR%\*.sln") do set "SLN=%%~fF"
    if defined SLN (
        echo Solution generated: "!SLN!"
    ) else (
        echo Warning: .sln not found under "%CMAKE_BUILD_DIR%"
    )
    echo ================================
    endlocal
    exit /b 0
)

echo.
echo [2/2] Building project...
cmake --build "%CMAKE_BUILD_DIR%" --config %BUILD_TYPE% --parallel
if errorlevel 1 (
    echo ERROR: Build failed.
    exit /b 1
)

echo.
echo ================================
echo Build completed successfully!
echo Output: %CMAKE_BUILD_DIR%
echo ================================

endlocal
exit /b 0

:build_android
set "CROSS_ARGS=-c %BUILD_TYPE%"
if defined ARCH set "CROSS_ARGS=%CROSS_ARGS% -arch %ARCH%"
if defined API_LEVEL set "CROSS_ARGS=%CROSS_ARGS% -api %API_LEVEL%"
if %CLEAN%==1 set "CROSS_ARGS=%CROSS_ARGS% clean"
call "%SCRIPT_DIR%build-android.bat" %CROSS_ARGS%
endlocal & exit /b %ERRORLEVEL%

:build_ios
echo ERROR: -os ios requires a macOS host with Xcode.
echo   On a Mac run: ./scripts/build.sh runtime -os ios -arch arm64 -c %BUILD_TYPE%
endlocal
exit /b 1

:build_linux
set "LINUX_ROOT=%LINUX_MULTIARCH_ROOT%"
if not defined LINUX_ROOT (
    echo ERROR: -os linux needs LINUX_MULTIARCH_ROOT pointing at the UE Linux toolchain root.
    echo   e.g. D:\software\UnrealToolchains\v25_clang-18.1.0-rockylinux8
    endlocal
    exit /b 1
)

set "NINJA_EXE="
if defined LEANCLR_NINJA set "NINJA_EXE=%LEANCLR_NINJA%"
if not defined NINJA_EXE for /d %%D in ("%LOCALAPPDATA%\Android\Sdk\cmake\*") do if exist "%%~fD\bin\ninja.exe" set "NINJA_EXE=%%~fD\bin\ninja.exe"
if not defined NINJA_EXE for /f "delims=" %%I in ('where ninja 2^>nul') do if not defined NINJA_EXE set "NINJA_EXE=%%~fI"
if not defined NINJA_EXE (
    echo ERROR: ninja not found. Set LEANCLR_NINJA or add ninja to PATH.
    endlocal
    exit /b 1
)

set "CMAKE_EXE="
if defined LEANCLR_CMAKE set "CMAKE_EXE=%LEANCLR_CMAKE%"
if not defined CMAKE_EXE for /f "delims=" %%I in ('where cmake 2^>nul') do if not defined CMAKE_EXE set "CMAKE_EXE=%%~fI"
if not defined CMAKE_EXE (
    echo ERROR: cmake not found. Set LEANCLR_CMAKE to a cmake.exe ^(>=3.15^) or add cmake to PATH.
    endlocal
    exit /b 1
)

set "RANLIB_EXE="
if defined LEANCLR_LINUX_RANLIB set "RANLIB_EXE=%LEANCLR_LINUX_RANLIB%"
if not defined RANLIB_EXE for /d %%D in ("%LOCALAPPDATA%\Android\Sdk\ndk\*") do if exist "%%~fD\toolchains\llvm\prebuilt\windows-x86_64\bin\llvm-ranlib.exe" set "RANLIB_EXE=%%~fD\toolchains\llvm\prebuilt\windows-x86_64\bin\llvm-ranlib.exe"
if not defined RANLIB_EXE (
    echo ERROR: llvm-ranlib.exe not found under the Android NDK.
    echo   Set LEANCLR_LINUX_RANLIB to an llvm-ranlib.exe path.
    endlocal
    exit /b 1
)

call "%REPO_ROOT%\scripts\lib\cmake-dir.bat" "runtime" "%BUILD_TYPE%" "Linux-x86_64"

echo ================================
echo Building leanclr for Linux ^(cross-compile from Windows^)
echo ================================
echo Toolchain: %LINUX_ROOT%
echo Cmake: %CMAKE_EXE%
echo Ranlib: %RANLIB_EXE%
echo Build dir: %CMAKE_BUILD_DIR%
echo ================================

if %CLEAN%==1 (
    if exist "%CMAKE_BUILD_DIR%" rmdir /s /q "%CMAKE_BUILD_DIR%"
)
if not exist "%CMAKE_BUILD_DIR%" mkdir "%CMAKE_BUILD_DIR%"

echo.
echo [1/2] CMake configure...
"%CMAKE_EXE%" -S "%RUNTIME_SRC%" -B "%CMAKE_BUILD_DIR%" -G Ninja ^
    -DCMAKE_MAKE_PROGRAM="%NINJA_EXE%" ^
    -DCMAKE_TOOLCHAIN_FILE="%SCRIPT_DIR%linux-toolchain.cmake" ^
    -DLEANCLR_LINUX_RANLIB="%RANLIB_EXE%" ^
    -DCMAKE_BUILD_TYPE=%BUILD_TYPE%
if errorlevel 1 (
    echo ERROR: CMake generation failed.
    endlocal
    exit /b 1
)

echo.
echo [2/2] Building project...
"%CMAKE_EXE%" --build "%CMAKE_BUILD_DIR%" --parallel
if errorlevel 1 (
    echo ERROR: Build failed.
    endlocal
    exit /b 1
)

echo Build completed. Output: %CMAKE_BUILD_DIR%\libleanclr.a
endlocal
exit /b 0

:no_cross
echo ERROR: -os %TARGET_OS% is not wired into this script.
echo   Native build: run scripts/build.sh runtime on a %TARGET_OS% host.
echo   Linux from a Windows host needs the UE cross toolchain - see P7 section 14.2 for the cmake recipe.
endlocal
exit /b 1

:bad_os
echo ERROR: unknown -os "%TARGET_OS%". Use windows, android, ios, linux or macos.
endlocal
exit /b 1
