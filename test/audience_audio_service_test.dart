import 'dart:async';
import 'dart:io';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smtc_windows/smtc_windows.dart';
import 'package:kikoeru_flutter/src/models/audio_track.dart';
import 'package:kikoeru_flutter/src/models/audience_mode.dart';
import 'package:kikoeru_flutter/src/services/audio_player_service.dart';
import 'package:kikoeru_flutter/src/services/storage_service.dart';
import 'package:kikoeru_flutter/src/services/playback_session_store.dart';

const general = AudioTrack(
  id: 'g',
  title: 'General',
  url: 'https://example.test/g',
  age: 'general',
);
const adult = AudioTrack(
  id: 'r',
  title: 'Adult',
  url: 'https://example.test/r',
  age: 'adult',
);

class DesktopMedia extends Fake implements SMTCWindows {
  String? cover = 'restricted-cover';
  @override
  Future<void> updateMetadata(MusicMetadata metadata) async {
    // The native implementation retains fields omitted from an update.
    cover = metadata.thumbnail ?? cover;
  }

  @override
  Future<void> clearMetadata() async {
    cover = null;
  }

  @override
  Future<void> setPlaybackStatus(PlaybackStatus status) async {}
}

class Backend extends Fake implements AudioPlayer {
  int playCount = 0;
  int pauseCount = 0;
  int stopCount = 0;
  final loads = <String>[];
  Completer<Duration?>? pendingLoad;
  final loadStarted = Completer<void>();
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
  Future<void> play() async {
    playCount++;
  }

  @override
  Future<void> pause() async {
    pauseCount++;
  }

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
    loads.add(url);
    if (!loadStarted.isCompleted) loadStarted.complete();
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
      'kikoflu-audience-',
    );
    Hive.init(storageDirectory.path);
    await StorageService.init();
  });
  tearDownAll(() async {
    await Hive.close();
    await storageDirectory.delete(recursive: true);
  });

  test('media-key play is rejected while audience policy is closed', () async {
    final backend = Backend();
    final service = AudioPlayerService.forTesting(backend, queue: [adult]);
    addTearDown(service.dispose);
    await service.play();
    expect(backend.playCount, 0);
  });

  test('General clears the Windows media cover as well as its text', () async {
    final desktop = DesktopMedia();
    final service = AudioPlayerService.forTesting(
      Backend(),
      queue: [adult],
      smtc: desktop,
    );
    addTearDown(service.dispose);
    service.audienceGuard.beginTransition(AudienceMode.general);
    await service.filterAudienceQueue(AudienceMode.general);
    expect(desktop.cover, isNull);
  });

  test(
    'initial policy setup preserves the saved session for restoration',
    () async {
      const store = SharedPreferencesPlaybackSessionStore();
      await store.save(
        const PlaybackSessionSnapshot(
          queue: [general],
          currentIndex: 0,
          position: Duration(seconds: 42),
          ownerKey: 'owner',
        ),
      );
      final service = AudioPlayerService.forTesting(Backend());
      addTearDown(service.dispose);
      service.audienceGuard.beginTransition(AudienceMode.general);
      await service.filterAudienceQueue(AudienceMode.general);
      expect((await store.load())?.position, const Duration(seconds: 42));
    },
  );

  test(
    'switching to General retains allowed queue items without autoplay',
    () async {
      final backend = Backend();
      final service = AudioPlayerService.forTesting(
        backend,
        queue: [adult, general],
      );
      addTearDown(service.dispose);
      service.audienceGuard.beginTransition(AudienceMode.general);
      await service.filterAudienceQueue(AudienceMode.general);
      service.audienceGuard.finishTransition();
      expect(service.queue, [general]);
      expect(service.currentTrack, isNull);
      await service.play();
      expect(backend.playCount, 0);
      expect(backend.stopCount, greaterThan(0));
    },
  );

  test(
    'a late restricted load cannot publish a track after a mode change',
    () async {
      final backend = Backend()..pendingLoad = Completer<Duration?>();
      final service = AudioPlayerService.forTesting(backend);
      addTearDown(service.dispose);
      service.audienceGuard.beginTransition(AudienceMode.r18);
      service.audienceGuard.finishTransition();
      final published = <AudioTrack?>[];
      final subscription = service.currentTrackStream.listen(published.add);
      addTearDown(subscription.cancel);
      final loading = service.updateQueue([adult]);
      await backend.loadStarted.future;
      // Edge announces the selection before loading; only later events count.
      published.clear();
      service.audienceGuard.beginTransition(AudienceMode.general);
      final filtering = service.filterAudienceQueue(AudienceMode.general);
      backend.pendingLoad!.complete(const Duration(minutes: 10));
      await Future.wait([loading, filtering]);
      service.audienceGuard.finishTransition();
      await Future<void>.delayed(Duration.zero);
      expect(published.whereType<AudioTrack>(), isEmpty);
      expect(service.queue, isEmpty);
      expect(backend.playCount, 0);
    },
  );

  test(
    'switch during an allowed load cannot retain the previous adult source',
    () async {
      final backend = Backend();
      final service = AudioPlayerService.forTesting(backend);
      addTearDown(service.dispose);
      service.audienceGuard.beginTransition(AudienceMode.r18);
      service.audienceGuard.finishTransition();
      await service.updateQueue([adult]);
      await service.play();
      backend.pendingLoad = Completer<Duration?>();
      final loading = service.updateQueue([general]);
      while (backend.loads.length < 2) {
        await Future<void>.delayed(Duration.zero);
      }
      service.audienceGuard.beginTransition(AudienceMode.general);
      final filtering = service.filterAudienceQueue(AudienceMode.general);
      backend.pendingLoad!.complete(const Duration(minutes: 10));
      await Future.wait([loading, filtering]);
      service.audienceGuard.finishTransition();
      expect(backend.stopCount, greaterThan(0));
      expect(service.currentTrack, isNull);
      expect(service.queue, [general]);
      await service.play();
      expect(backend.playCount, 1);
    },
  );
}
