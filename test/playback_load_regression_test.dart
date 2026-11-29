import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smtc_windows/smtc_windows.dart';

import 'package:kikoeru_flutter/src/models/audio_track.dart';
import 'package:kikoeru_flutter/src/models/audience_mode.dart';
import 'package:kikoeru_flutter/src/services/audio_player_service.dart';
import 'package:kikoeru_flutter/src/services/playback_session_store.dart';
import 'package:kikoeru_flutter/src/services/storage_service.dart';

const _track = AudioTrack(
  id: 'general',
  title: 'General',
  url: 'https://example.test/general',
  age: 'general',
);

class _Backend extends Fake implements AudioPlayer {
  Object? loadError;
  Completer<Duration?>? pendingLoad;
  int stopCount = 0;

  @override
  Stream<Duration> get positionStream => const Stream.empty();
  @override
  Stream<Duration?> get durationStream => const Stream.empty();
  @override
  Stream<PlayerState> get playerStateStream => const Stream.empty();
  @override
  bool get playing => false;
  @override
  Duration get position => Duration.zero;
  @override
  Duration? get duration => const Duration(minutes: 10);
  @override
  ProcessingState get processingState => ProcessingState.ready;
  @override
  Future<void> play() async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> stop() async {
    stopCount++;
  }

  @override
  Future<Duration?> setUrl(
    String url, {
    Map<String, String>? headers,
    Duration? initialPosition,
    bool preload = true,
    dynamic tag,
  }) async {
    if (loadError != null) throw loadError!;
    return pendingLoad == null ? const Duration(minutes: 10) : await pendingLoad!.future;
  }

  @override
  Future<void> dispose() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory storageDirectory;
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    storageDirectory = await Directory.systemTemp.createTemp(
      'kikoflu-load-regression-',
    );
    Hive.init(storageDirectory.path);
    await StorageService.init();
  });
  tearDownAll(() async {
    await Hive.close();
    await storageDirectory.delete(recursive: true);
  });
  setUp(() async {
    await const SharedPreferencesPlaybackSessionStore().clear();
    await StorageService.remove('server_host');
    await StorageService.remove('current_user');
  });

  void openAudienceGuard(AudioPlayerService service) {
    service.audienceGuard.beginTransition(AudienceMode.general);
    service.audienceGuard.finishTransition();
  }

  test(
    'a failed source load releases its pending slot without an unhandled '
    'platform-adapter type error',
    () async {
      final backend = _Backend()
        ..loadError = const SocketException('source unreachable');
      final service = AudioPlayerService.forTesting(backend);
      addTearDown(service.dispose);
      openAudienceGuard(service);

      // Edge logs source failures instead of rethrowing them to the caller.
      await service.updateQueue(const [_track]);
      await Future<void>.delayed(Duration.zero);

      expect(service.hasPendingSourceLoads, isFalse);
    },
  );

  test('a completed source load releases its pending slot', () async {
    final service = AudioPlayerService.forTesting(_Backend());
    addTearDown(service.dispose);
    openAudienceGuard(service);

    await service.updateQueue(const [_track]);
    await Future<void>.delayed(Duration.zero);

    expect(service.hasPendingSourceLoads, isFalse);
    expect(service.currentTrack, _track);
  });

}
