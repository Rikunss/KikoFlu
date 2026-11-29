# KikoFlu local ASR bridge

This app-owned FFI plugin builds whisper.cpp v1.8.3, commit
`2eeeba56e9edd762b4b38467bab96c2517163158`, from its official source archive.
The first native build needs network access to GitHub. No inference server is
used. Windows uses Media Foundation and Android uses MediaExtractor/MediaCodec
to decode bounded intervals, followed by mono conversion/resampling to 16 kHz.
No microphone access or PC/phone connection is needed.

whisper.cpp and its ggml dependencies are MIT licensed; the fetched source
contains their LICENSE files. Preserve those notices with distributions. Model
files are separately downloadable; the app validates the multilingual tiny/base
files against hashes published in the pinned upstream models/README.md.

Android needs API 24+, CMake 3.22.1 and NDK 28.2.13676358. Windows needs the
Flutter C++ toolchain and Media Foundation (Windows N needs its Media Feature
Pack). Models remain in local app storage. Inference runs on an isolate, with at
most four CPU threads and 30-second decoded audio chunks. CPU-specific AVX flags
are disabled for broad compatibility. Validate release-build performance on the
actual devices; debug native code may be much slower.

The engine supports cancellation between decode buffers and during Whisper
inference. It returns explicit errors for unsupported codecs/containers. It
does not claim speech detection can perfectly distinguish whispered speech from
all non-speech ASMR sounds. Near-digital silence and segments with high model
no-speech probability are omitted; no fallback subtitle text is fabricated.
