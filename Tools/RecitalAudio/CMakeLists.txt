cmake_minimum_required(VERSION 3.24)
project(HappyPianistRecitalAudio LANGUAGES C CXX)

if(NOT APPLE)
    message(FATAL_ERROR "This offline renderer is verified on macOS.")
endif()
set(CMAKE_POLICY_VERSION_MINIMUM 3.5 CACHE STRING "")
set(CMAKE_BUILD_TYPE Release CACHE STRING "")
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)
set(HP_SFIZZ_REVISION 342cd99dd9eec2cab8f750db23f32f77492177df)

include(FetchContent)
FetchContent_Declare(hp_sfizz
    URL https://codeload.github.com/sfztools/sfizz/tar.gz/${HP_SFIZZ_REVISION}
    URL_HASH SHA256=7761d6c6683895b36b1c12d5ac70843b79df6a8ff9d9ec8823d3d820ed782d8a
    DOWNLOAD_EXTRACT_TIMESTAMP TRUE SOURCE_SUBDIR population-only)
FetchContent_MakeAvailable(hp_sfizz)

# ponytail: 上游源码归档不含子模块；固定其原提交和归档校验值，不改采样器源码。
function(sfizz_submodule name directory url digest)
    FetchContent_Declare(${name} URL ${url} URL_HASH SHA256=${digest}
        DOWNLOAD_EXTRACT_TIMESTAMP TRUE
        SOURCE_DIR "${hp_sfizz_SOURCE_DIR}/${directory}" SOURCE_SUBDIR population-only)
    FetchContent_MakeAvailable(${name})
endfunction()
sfizz_submodule(hp_abseil external/abseil-cpp
    https://codeload.github.com/abseil/abseil-cpp/tar.gz/4a2c63365eff8823a5221db86ef490e828306f9d
    2926ae3b70cb9a4cd4f6bb73eac2f16b7c02fa709a87a32a89634eaecc3ac208)
sfizz_submodule(hp_dr_libs external/st_audiofile/thirdparty/dr_libs
    https://codeload.github.com/mackron/dr_libs/tar.gz/e4a7765e598e9e54dc0f520b7e4416359bee80cc
    605b811a714e1e98717f6986dc9afe3b8fb65399b3b471e5e3ac41bd16fa05d3)
sfizz_submodule(hp_libaiff external/st_audiofile/thirdparty/libaiff
    https://codeload.github.com/sfztools/libaiff/tar.gz/78864a4a2e769e426be8cfd78ae7f5f72e236c33
    a0db06448a9cf8de4df08f40d7ad7169c73e97b78a4477feb31dfbd2662277df)
sfizz_submodule(hp_filesystem external/filesystem
    https://codeload.github.com/gulrak/filesystem/tar.gz/8a2edd6d92ed820521d42c94d179462bf06b5ed3
    3742a0d47da885da0e671008d72e7de5b7dbc3ccd3eed731166268b52e176cd4)
sfizz_submodule(hp_simde external/simde
    https://codeload.github.com/simd-everywhere/simde/tar.gz/2bf459d4ed6d7ed6b9f31bd9e07c91bace5009e0
    03f466eae94075d8bf5224d81eb9a396d2acfd2a37fc622d0941dfba1bf52e5d)
sfizz_submodule(hp_wavpack external/st_audiofile/thirdparty/wavpack
    https://codeload.github.com/dbry/WavPack/tar.gz/07ffb331d23c16e2d2979370441f63ea722760bc
    d96f0b92720cd222eb869ad0db1068bfd5abc5f9dc37746ebce68ba73c4790f4)
sfizz_submodule(hp_invoke external/invoke.hpp
    https://codeload.github.com/BlackMATov/invoke.hpp/tar.gz/2c1eabc2e20ab02961f95c704ff0c0818671ddd1
    649dd4b022070286fe0d114c62ebf73c52b04187da9594e147fe1440618ff3f8)

if(CMAKE_OSX_ARCHITECTURES STREQUAL "arm64" OR
   (NOT CMAKE_OSX_ARCHITECTURES AND CMAKE_SYSTEM_PROCESSOR MATCHES "^(arm64|aarch64)$"))
    # ponytail: 上游 arm.* 分支使用32位ARM选项；aarch64保留原生64位目标。
    set(PROJECT_SYSTEM_PROCESSOR aarch64 CACHE STRING "" FORCE)
endif()
set(SFIZZ_JACK OFF CACHE BOOL "" FORCE)
set(SFIZZ_RENDER OFF CACHE BOOL "" FORCE)
set(SFIZZ_SHARED OFF CACHE BOOL "" FORCE)
set(SFIZZ_TESTS ON CACHE BOOL "" FORCE)
set(SFIZZ_USE_SNDFILE OFF CACHE BOOL "" FORCE)
set(ENABLE_LTO OFF CACHE BOOL "" FORCE)
add_subdirectory("${hp_sfizz_SOURCE_DIR}" sfizz)

include(CheckCXXCompilerFlag)
check_cxx_compiler_flag("-Wno-error=missing-template-arg-list-after-template-kw" HP_LEGACY_TEMPLATE_WARNING)
foreach(target sfizz_internal sfizz_static sfizz_tests)
    # ponytail: Clang21的fast-math会消除NaN检查并改变曲线边界；离线渲染保留严格数值语义。
    target_compile_options(${target} PRIVATE -fno-fast-math -ffp-contract=off)
    if(HP_LEGACY_TEMPLATE_WARNING)
        target_compile_options(${target} PRIVATE -Wno-error=missing-template-arg-list-after-template-kw)
    endif()
endforeach()

add_executable(recital-audio-render render.cpp)
set_target_properties(recital-audio-render PROPERTIES CXX_STANDARD 17 CXX_STANDARD_REQUIRED ON)
target_link_libraries(recital-audio-render PRIVATE sfizz::sfizz)
target_compile_options(recital-audio-render PRIVATE -fno-fast-math -ffp-contract=off)
target_compile_definitions(recital-audio-render PRIVATE HP_SFIZZ_REVISION="${HP_SFIZZ_REVISION}")
add_custom_target(verify-engine
    COMMAND $<TARGET_FILE:sfizz_tests>
    WORKING_DIRECTORY "${hp_sfizz_SOURCE_DIR}"
    DEPENDS sfizz_tests USES_TERMINAL)
