import 'dart:async';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kikoeru_flutter/src/models/audio_track.dart';
import 'package:kikoeru_flutter/src/models/audience_mode.dart';
import 'package:kikoeru_flutter/src/services/audio_player_service.dart';
import 'package:kikoeru_flutter/src/services/storage_service.dart';
import 'package:kikoeru_flutter/src/sources/source_providers.dart';
import 'audience_audio_service_test.dart' show Backend, general;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    directory = await Directory.systemTemp.createTemp('kiko-preparation-');
    Hive.init(directory.path);
    await StorageService.init();
  });
  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });
  AudioPlayerService service(Backend backend) {
    final result = AudioPlayerService.forTesting(backend, queue: [general]);
    result.audienceGuard.beginTransition(AudienceMode.general);
    result.audienceGuard.finishTransition();
    addTearDown(result.dispose);
    return result;
  }

  test(
    'media play waits for subtitles and starts only after preparation',
    () async {
      final backend = Backend(), ready = Completer<bool>();
      final player = service(backend)
        ..playbackPreparation = (_) => ready.future;
      final playing = player.play();
      await Future<void>.delayed(Duration.zero);
      expect(backend.playCount, 0);
      ready.complete(true);
      await playing;
      expect(backend.playCount, 1);
    },
  );
  test(
    'pause or audience change during preparation cannot restart playback',
    () async {
      final backend = Backend(), ready = Completer<bool>();
      final player = service(backend)
        ..playbackPreparation = (_) => ready.future;
      final playing = player.play();
      await player.pause();
      ready.complete(true);
      await playing;
      expect(backend.playCount, 0);
      final second = Completer<bool>();
      player.playbackPreparation = (_) => second.future;
      final next = player.play();
      player.audienceGuard.beginTransition(AudienceMode.general);
      second.complete(true);
      await next;
      expect(backend.playCount, 0);
    },
  );
  test(
    'track provenance round trips while old records retain legacy identity',
    () {
      final legacy = AudioTrack.fromJson(const {
        'id': 'legacy',
        'title': 'Rain',
        'url': 'file:///rain.wav',
      });
      expect(legacy.sourceKey, isNull);
      expect(legacy.requestHeaders, isEmpty);
      const qualified = AudioTrack(
        id: 'source:key',
        title: 'Rain',
        url: 'https://example.org/rain.mp3',
        sourceKey: 'source:key',
        audioVersion: 'v1',
        language: 'en',
        requestHeaders: {'Referer': 'https://example.org/'},
      );
      expect(AudioTrack.fromJson(qualified.toJson()), qualified);
    },
  );
  test(
    'source selection and language survive restart including empty selection',
    () async {
      final first = SourceSelectionNotifier();
      await first.select(sources: {}, language: 'en');
      final second = SourceSelectionNotifier();
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(second.state.enabled, isEmpty);
      expect(second.state.language, 'en');
      first.dispose();
      second.dispose();
    },
  );
}
