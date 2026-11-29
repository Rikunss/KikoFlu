import 'dart:async';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'failed HLS player survives native callbacks after disposal',
    () async {
      MediaKit.ensureInitialized(
        libmpv: File(
          'build/windows/x64/runner/Debug/libmpv-2.dll',
        ).absolute.path,
      );
      final directory = Directory.systemTemp.createTempSync(
        'kiko-native-shutdown-',
      );
      addTearDown(() => directory.deleteSync(recursive: true));
      final player = Player();
      final failed = Completer<void>();
      final errors = player.stream.error.listen((_) {
        if (!failed.isCompleted) failed.complete();
      });
      await player.open(
        Media(
          File('${directory.path}/missing.m3u8').uri.toString(),
          httpHeaders: {'Referer': 'https://example.org/'},
        ),
      );
      await failed.future.timeout(const Duration(seconds: 10));
      await player.dispose().timeout(const Duration(seconds: 10));
      // media_kit destroys its libmpv handle five seconds after dispose. The
      // process used to abort then by calling an already-deleted Dart callback.
      await Future<void>.delayed(const Duration(seconds: 7));
      await errors.cancel();
    },
    skip:
        !(Platform.isWindows &&
            const bool.fromEnvironment('KIKOFLU_NATIVE_MEDIA_TEST')),
  );
}
