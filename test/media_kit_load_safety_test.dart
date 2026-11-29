import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio_media_kit/mediakit_player.dart';
import 'package:just_audio_media_kit/src/pending_load.dart';
import 'package:media_kit/media_kit.dart';

void main() {
  test('a pending media load fails after its bound instead of hanging', () async {
    final pending = MediaKitPendingLoad(
      timeout: const Duration(milliseconds: 30),
    );

    await expectLater(
      pending.future,
      throwsA(
        isA<PlatformException>().having(
          (error) => error.code,
          'code',
          MediaKitPendingLoad.errorCode,
        ),
      ),
    );
  });

  test('a completed media load cancels its timeout', () async {
    final pending = MediaKitPendingLoad(
      timeout: const Duration(milliseconds: 30),
    );
    pending.complete(const Duration(seconds: 12));

    await Future<void>.delayed(const Duration(milliseconds: 80));

    expect(await pending.future, const Duration(seconds: 12));
  });

  test('a stale playlist index cannot index past the media list', () {
    final media = Media('file:///recording.mp3');

    expect(mediaAtPlaylistIndex([media], 1), same(media));
    expect(mediaAtPlaylistIndex([media], -1), same(media));
    expect(mediaAtPlaylistIndex(const [], 0), isNull);
  });
}
