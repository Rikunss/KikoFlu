# Local Windows build patch

Based on the published `smtc_windows` 0.1.3 package (MIT; see LICENSE).
The Dart library and package metadata are unchanged. This runtime subset contains
the Dart library, Windows build file, and upstream documentation/license; native
binaries remain downloaded from the upstream versioned release.

The Windows CMake file downloads/extracts into the resolved binary directory.
Upstream extracts inside its source directory, reached through Flutter's
`.plugin_symlinks`; CMake 4.3.1's archive extractor refuses this path. Download and
extraction failures now stop configuration with an explicit error. The build also
verifies the requested platform DLL exists before advertising it for bundling.

Do not add downloaded archives or DLLs to this directory. They belong in `build/`.
