# Applied after flutter_litert's top-level project() enables the NDK toolchain.
if(NOT CMAKE_CURRENT_SOURCE_DIR STREQUAL CMAKE_SOURCE_DIR)
    return()
endif()

# Keep DWARF and LLD's content-derived Build ID independent of the build root.
# Clang also expands __FILE__ using the mapped source path.
set(litert_debug_root "/usr/src/flutter_litert")
add_compile_options(
    "-fdebug-compilation-dir=${litert_debug_root}"
    "-ffile-prefix-map=${CMAKE_SOURCE_DIR}=${litert_debug_root}/src"
    "-ffile-prefix-map=${CMAKE_BINARY_DIR}=${litert_debug_root}/build"
    "-ffile-prefix-map=${CMAKE_ANDROID_NDK}=${litert_debug_root}/ndk"
)
