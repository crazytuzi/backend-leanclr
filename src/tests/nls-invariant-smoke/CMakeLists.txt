cmake_minimum_required(VERSION 3.15)
project(nls_invariant_smoke CXX)

# platform/nls_invariant.h is header-only, so nothing links against the runtime.
add_executable(nls-invariant-smoke main.cpp)

target_include_directories(nls-invariant-smoke PRIVATE
    ${CMAKE_CURRENT_LIST_DIR}/../../runtime
)

set_target_properties(nls-invariant-smoke PROPERTIES
    CXX_STANDARD 11
    CXX_STANDARD_REQUIRED ON
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/bin"
)
