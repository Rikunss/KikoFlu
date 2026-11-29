cmake_minimum_required(VERSION 3.22)
project(kikoflu_asr LANGUAGES C CXX)
# Flutter defines Profile before this plugin enables C; initialize both now.
set(CMAKE_C_FLAGS_PROFILE "${CMAKE_C_FLAGS_RELEASE}")
set(CMAKE_CXX_FLAGS_PROFILE "${CMAKE_CXX_FLAGS_RELEASE}")
include(FetchContent)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)
# Upstream resets its policy version to 3.5. Keep option() from discarding
# this local override (including when an earlier build cached shared=ON).
set(CMAKE_POLICY_DEFAULT_CMP0077 NEW)
set(BUILD_SHARED_LIBS OFF)
set(WHISPER_BUILD_TESTS OFF CACHE BOOL "" FORCE)
set(WHISPER_BUILD_EXAMPLES OFF CACHE BOOL "" FORCE)
set(WHISPER_BUILD_SERVER OFF CACHE BOOL "" FORCE)
set(GGML_OPENMP OFF CACHE BOOL "" FORCE)
set(GGML_NATIVE OFF CACHE BOOL "" FORCE)
set(GGML_METAL OFF CACHE BOOL "" FORCE)
set(GGML_CUDA OFF CACHE BOOL "" FORCE)
set(GGML_VULKAN OFF CACHE BOOL "" FORCE)
# Avoid CPU-specific binaries that fail on older Windows machines/Android CPUs.
set(GGML_AVX OFF CACHE BOOL "" FORCE)
set(GGML_AVX2 OFF CACHE BOOL "" FORCE)
set(GGML_FMA OFF CACHE BOOL "" FORCE)
set(GGML_F16C OFF CACHE BOOL "" FORCE)
set(GGML_BMI2 OFF CACHE BOOL "" FORCE)
set(GGML_CPU_ALL_VARIANTS OFF CACHE BOOL "" FORCE)
set(GGML_BACKEND_DL OFF CACHE BOOL "" FORCE)
# Desktop Flutter builds all plugins in one CMake project. When the app also
# ships whisper_ggml_plus, its `whisper`/`ggml` targets already exist there and
# a second copy collides (CMP0002); link to theirs instead (resolved at
# generate time, so plugin order does not matter).
if(EXISTS "${CMAKE_SOURCE_DIR}/flutter/ephemeral/.plugin_symlinks/whisper_ggml_plus")
  message(STATUS "kikoflu_asr: using whisper from whisper_ggml_plus")
else()
  FetchContent_Declare(kiko_whisper
    URL https://github.com/ggml-org/whisper.cpp/archive/2eeeba56e9edd762b4b38467bab96c2517163158.tar.gz)
  FetchContent_MakeAvailable(kiko_whisper)
  # This is an embedded dependency, not a separately installed SDK. Linked
  # targets still build, but its headers/static libraries/install rules stay out
  # of Flutter's runtime bundle. This works with Android's CMake 3.22 as well.
  set_property(DIRECTORY "${kiko_whisper_SOURCE_DIR}" PROPERTY EXCLUDE_FROM_ALL TRUE)
endif()
add_library(kikoflu_asr SHARED src/asr_bridge.cpp)
target_compile_features(kikoflu_asr PRIVATE cxx_std_17)
target_link_libraries(kikoflu_asr PRIVATE whisper)
if(WIN32)
  target_sources(kikoflu_asr PRIVATE src/decoder_windows.cpp)
  target_link_libraries(kikoflu_asr PRIVATE mfplat mfreadwrite mfuuid ole32 propsys)
  target_compile_definitions(kikoflu_asr PRIVATE NOMINMAX WIN32_LEAN_AND_MEAN)
  target_compile_options(kikoflu_asr PRIVATE /utf-8 "$<$<NOT:$<CONFIG:Debug>>:/O2>")
elseif(ANDROID)
  target_sources(kikoflu_asr PRIVATE src/decoder_android.cpp)
  target_link_libraries(kikoflu_asr PRIVATE mediandk log android)
  target_compile_options(kikoflu_asr PRIVATE -O2)
endif()
set_target_properties(kikoflu_asr PROPERTIES OUTPUT_NAME kikoflu_asr)
