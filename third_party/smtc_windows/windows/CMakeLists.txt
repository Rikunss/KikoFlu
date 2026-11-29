set(LibraryVersion "smtc_windows-v0.1.3") # generated; do not edit

# The Flutter tooling requires that developers have a version of Visual Studio
# installed that includes CMake 3.14 or later. You should not increase this
# version, as doing so will cause the plugin to fail to compile for some
# customers of the plugin.
cmake_minimum_required(VERSION 3.14)

# Project-level configuration.
set(PROJECT_NAME "smtc_windows")
project(${PROJECT_NAME} LANGUAGES CXX)

# Download the binaries if they are not already present.
# Flutter reaches this source through .plugin_symlinks. Recent CMake/libarchive
# refuses extraction through a symlink; keep downloaded/generated files in the
# real build directory instead of the package source directory.
get_filename_component(BinaryRoot "${CMAKE_CURRENT_BINARY_DIR}" REALPATH)
set(LibRoot "${BinaryRoot}/${LibraryVersion}")
set(ArchivePath "${LibRoot}.tar.gz")
if(NOT EXISTS "${ArchivePath}")
  file(DOWNLOAD
    "https://github.com/KRTirtho/frb_plugins/releases/download/${LibraryVersion}/windows.tar.gz"
    "${ArchivePath}"
    TLS_VERIFY ON
    STATUS DownloadStatus
  )
  list(GET DownloadStatus 0 DownloadCode)
  if(NOT DownloadCode EQUAL 0)
    file(REMOVE "${ArchivePath}")
    message(FATAL_ERROR "SMTC binary download failed: ${DownloadStatus}")
  endif()
endif()

# Extract the binaries, overriding any already present.
file(MAKE_DIRECTORY "${LibRoot}")
execute_process(
  COMMAND "${CMAKE_COMMAND}" -E tar xzf "${ArchivePath}"
  WORKING_DIRECTORY "${LibRoot}"
  RESULT_VARIABLE ExtractResult
)
if(NOT ExtractResult STREQUAL "0")
  message(FATAL_ERROR "SMTC binary extraction failed: ${ExtractResult}")
endif()
if(NOT EXISTS "${LibRoot}/${FLUTTER_TARGET_PLATFORM}/smtc_windows.dll")
  message(FATAL_ERROR "SMTC archive is missing the ${FLUTTER_TARGET_PLATFORM} DLL")
endif()

# List of absolute paths to libraries that should be bundled with the plugin.
# This list could contain prebuilt libraries, or libraries created by an
# external build triggered from this build file.
set(smtc_windows_bundled_libraries
  "${LibRoot}/${FLUTTER_TARGET_PLATFORM}/smtc_windows.dll"
  PARENT_SCOPE
)
