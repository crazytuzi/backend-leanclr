# Scripts

Repository-level build, test, and developer scripts. Current validation is centered on the `.NET 10` smoke and host bridge gates under `scripts/dotnet10`.

All build and intermediate outputs go under `out/` at the repository root (override with `LEANCLR_OUT_ROOT`). Source trees under `src/` stay clean.

```text
out/
├── cmake/<module>/<Config>-<Arch>/   # CMake build trees and native binaries
└── dotnet/<ProjectName>/<Config>/    # .NET assemblies

artifacts/
└── net10-aot/
    ├── core/generated/               # .NET 10 core runtime assemblies AOT compile smoke C++
    ├── smoke/generated/              # ManagedNet10.Smoke AOT native run C++
    ├── legacy/generated/             # ManagedNet10.LegacyTests AOT native run C++
    ├── benchmarks/generated/         # ManagedNet10.Benchmarks AOT performance comparison C++
    └── nkg/generated/                # NKG/Odin workload AOT native run C++
└── net10-benchmarks/                 # Markdown/CSV/JSON performance comparison reports
```

Clean all outputs: `scripts\dev\clean-out.bat` (Windows) or `./scripts/dev/clean-out.sh` (Unix).

## Quick Start

| Task | Windows |
| --- | --- |
| Default interpreter smoke | `powershell -ExecutionPolicy Bypass -File scripts\dotnet10\interp-smoke.ps1 -Configuration Release` |
| Legacy net10 regression | `powershell -ExecutionPolicy Bypass -File scripts\dotnet10\interp-smoke.ps1 -Configuration Release -AssemblyName ManagedNet10.LegacyTests -Entry "ManagedNet10.LegacyTests.Program::RunAll"` |
| Legacy managed asset audit | `powershell -ExecutionPolicy Bypass -File scripts\dotnet10\legacy-managed-audit.ps1` |
| Interpreter smoke matrix | `powershell -ExecutionPolicy Bypass -File scripts\dotnet10\interp-smoke-matrix.ps1 -Configuration Release` |
| API whitelist scan | `powershell -ExecutionPolicy Bypass -File scripts\dotnet10\api-scan.ps1 -Configuration Release` |
| NKG/Odin workload smoke | `powershell -ExecutionPolicy Bypass -File scripts\dotnet10\nkg-smoke.ps1 -Configuration Release` |
| NKG/Odin interpreter matrix | `powershell -ExecutionPolicy Bypass -File scripts\dotnet10\nkg-smoke-matrix.ps1 -Configuration Release` |
| Core runtime assemblies AOT compile smoke | `powershell -ExecutionPolicy Bypass -File scripts\dotnet10\corelib-aot-smoke.ps1 -Configuration Release` (`System.Console` is opt-in via `-IncludeConsoleAot`) |
| Legacy net10 interpreter matrix | `powershell -ExecutionPolicy Bypass -File scripts\dotnet10\interp-smoke-matrix.ps1 -Configuration Release -AssemblyName ManagedNet10.LegacyTests` |
| Legacy net10 AOT smoke | `powershell -ExecutionPolicy Bypass -File scripts\dotnet10\legacy-aot-smoke.ps1 -Configuration Release -Entry "ManagedNet10.LegacyTests.Program::RunLegacyDiscoverySmoke"` |
| Legacy net10 AOT matrix | `powershell -ExecutionPolicy Bypass -File scripts\dotnet10\legacy-aot-smoke-matrix.ps1 -Configuration Release -Entries RunLegacyDiscoverySmoke` |
| NKG/Odin full AOT smoke | `powershell -ExecutionPolicy Bypass -File scripts\dotnet10\nkg-aot-smoke.ps1 -Configuration Release` |
| .NET 10 / LeanCLR perf comparison | `powershell -ExecutionPolicy Bypass -File scripts\dotnet10\perf-bench.ps1 -Configuration Release` |
| Host bridge smoke | Run `powershell -ExecutionPolicy Bypass -File scripts\dotnet10\host-bridge-smoke.ps1 -Configuration Release -Scenario <scenario>` for `AbiSkeleton`, `HandleRegistry`, `Dispatcher`, `EventCallback`, `EngineAdapter`, `ValueMarshal`, and `Diagnostics` |
| NLS invariant smoke | `powershell -ExecutionPolicy Bypass -File scripts\dotnet10\nls-invariant-smoke.ps1 -Configuration Release` |
| Runtime API signature gate | `python src\generator\check_runtime_api_signatures.py --profile coreclr-net10 --repo-root .` |
| LeanAOT net10 native smoke | `powershell -ExecutionPolicy Bypass -File scripts\dotnet10\aot-smoke.ps1 -Configuration Release -NativeRun` |
| Build runtime | `scripts\build.bat runtime Release` |
| Build runtime for Android (arm64) | `scripts\build.bat runtime -os android -arch arm64 -c release` |
| Build runtime for iOS (arm64) | `./scripts/build.sh runtime -os ios -arch arm64 -c release` (macOS + Xcode only) |
| Build LeanAOT | `scripts\build.bat leanaot Release` |
| Format runtime C++ | `scripts\dev\format-cpp-files.bat` |

## Layout

```text
scripts/
├── build.sh / build.bat     # Orchestration entry point
├── ci.sh                    # CI entry
├── dotnet10/                # .NET 10 smoke, API scan, NKG and host bridge gates
├── runtime/                 # leanclr runtime library (build.bat/.sh + build-android, build-ios)
├── leanaot/                 # LeanAOT tooling
├── generator/               # Opcode and runtime API checks
├── dev/                     # clean-out, format-cpp-files
└── lib/                     # repo-root, out-dir-init, cmake-dir
```

## Cross-compiling the runtime

`runtime` takes dotnet/runtime-style flags, so the leanclr recipe reads like the mono one:

| Target | Host | Command |
| --- | --- | --- |
| Windows x64 | Windows | `scripts\build.bat runtime -os windows -arch x64 -c release` |
| Android arm64 | Windows | `scripts\build.bat runtime -os android -arch arm64 -c release` |
| Android arm64 | Linux / macOS | `./scripts/build.sh runtime -os android -arch arm64 -c release` |
| iOS arm64 | macOS + Xcode | `./scripts/build.sh runtime -os ios -arch arm64 -c release` |
| Linux / macOS (native) | same OS | `./scripts/build.sh runtime -c release` |

Add `clean` to wipe the build tree first, and `-api <level>` to override the Android API level.
Output lands in `out/cmake/runtime/<Config>-<Arch>/` — e.g. `Release-Android-arm64-v8a/libleanclr.a`,
`Release-iOS-arm64/libleanclr.a`.

Toolchains are discovered automatically (Android NDK and its version-matched cmake/ninja under
the SDK, iOS SDK via `xcrun`) and can be pinned with `LEANCLR_ANDROID_NDK`, `LEANCLR_ANDROID_API`,
`LEANCLR_IOS_SYSROOT`, `LEANCLR_CMAKE`, `LEANCLR_NINJA` — see the header comment of each
`scripts/runtime/build-*` script. The Android NDK defaults to the version UE ships
(`LEANCLR_ANDROID_NDK_VERSION`, currently `25.1.8937393`) and warns if it falls back to another
one: a library vendored into UE must be built with the engine's own toolchain.

Not covered here: Linux/macOS **cross** builds from a different host. Those need the UE-bundled
clang sysroot (`LINUX_MULTIARCH_ROOT`) and are still a manual cmake invocation.

The old `scripts/test` Mono/mono-4.5 entry points were removed with the Mono profile cleanup. Use the `scripts/dotnet10` gates for current validation.

Current AOT smoke scripts clean their own `artifacts\net10-aot\...\generated` directory before generating C++. `aot-smoke.ps1`, `legacy-aot-smoke.ps1`, and `nkg-aot-smoke.ps1` run the core runtime assemblies AOT compile smoke first unless `-SkipCoreLibAot` is passed. The default core runtime AOT smoke excludes `System.Console`; pass `-IncludeConsoleAot` to compile that surface explicitly. Older `artifacts\net10-aot-*` directories are historical local outputs and are not part of the current validation matrix.
