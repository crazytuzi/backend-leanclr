if(NOT DEFINED ENV{LINUX_MULTIARCH_ROOT})
    message(FATAL_ERROR "LINUX_MULTIARCH_ROOT env var is required: point it at the UE Linux toolchain root.")
endif()

file(TO_CMAKE_PATH "$ENV{LINUX_MULTIARCH_ROOT}" LINUX_TOOLCHAIN_ROOT)

set(CMAKE_SYSTEM_NAME Linux)
set(CMAKE_SYSTEM_PROCESSOR x86_64)
set(CMAKE_TRY_COMPILE_TARGET_TYPE STATIC_LIBRARY)

set(SYSROOT "${LINUX_TOOLCHAIN_ROOT}/x86_64-unknown-linux-gnu")

if(EXISTS "${SYSROOT}/include/c++/v1")
    set(LEANCLR_LINUX_STDLIB "libc++")
    set(LEANCLR_LINUX_CXX_STDLIB_FLAGS "-nostdinc++ -isystem ${SYSROOT}/include/c++/v1")
else()
    set(LEANCLR_LINUX_STDLIB "libstdc++")
    set(LEANCLR_LINUX_CXX_STDLIB_FLAGS "")
endif()
message(STATUS "LeanCLR Linux stdlib: ${LEANCLR_LINUX_STDLIB}")

set(CMAKE_C_COMPILER "${SYSROOT}/bin/clang.exe")
set(CMAKE_CXX_COMPILER "${SYSROOT}/bin/clang++.exe")
set(CMAKE_AR "${SYSROOT}/bin/llvm-ar.exe")
if(LEANCLR_LINUX_RANLIB)
    file(TO_CMAKE_PATH "${LEANCLR_LINUX_RANLIB}" LEANCLR_LINUX_RANLIB_CMAKE)
    set(CMAKE_RANLIB "${LEANCLR_LINUX_RANLIB_CMAKE}")
else()
    set(CMAKE_RANLIB "${SYSROOT}/bin/llvm-ranlib.exe")
endif()

set(CMAKE_SYSROOT "${SYSROOT}")

set(CMAKE_C_FLAGS_INIT "--target=x86_64-unknown-linux-gnu -fPIC")
set(CMAKE_CXX_FLAGS_INIT "--target=x86_64-unknown-linux-gnu -fPIC ${LEANCLR_LINUX_CXX_STDLIB_FLAGS}")
