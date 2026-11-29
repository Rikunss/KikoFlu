# KikoFlu media_kit patch

Runtime source/assets of media_kit 1.2.1, preserved under its upstream MIT
license. The app continues using its existing native libmpv binaries.
Upstream analyzer settings are retained. Publishing-only screenshot references
are omitted from this runtime subset, and the SDK lower bound is 3.10 to match
the web interop API used in this source (the app's Flutter SDK uses Dart 3.12).

`InitializerNativeCallable.dispose` unregisters libmpv's wakeup callback before
closing the Dart `NativeCallable`. The event drain stops when the corresponding
callback registration is removed. Upstream closed the Dart callback while
libmpv still retained its address; failed media loads followed by disposal could
abort the entire process when delayed native destruction generated a wakeup.

The Windows native regression opens a missing local HLS file, observes the
normal media error, disposes the player, then waits beyond the five-second native
destruction delay. It reproduced a fatal "Callback invoked after it has been
deleted" before this patch. Run after a Windows build with:

```powershell
.\dev-flutter.ps1 test --dart-define=KIKOFLU_NATIVE_MEDIA_TEST=true test/native/media_kit_shutdown_test.dart
```

Other platforms and device playback still need validation. Retain this scoped
patch until the app adopts an upstream release with equivalent lifecycle fixes.
