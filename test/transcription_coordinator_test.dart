import 'dart:async';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kikoeru_flutter/src/models/audio_track.dart';
import 'package:kikoeru_flutter/src/models/user.dart';
import 'package:kikoeru_flutter/src/providers/auth_provider.dart';
import 'package:kikoeru_flutter/src/providers/audio_provider.dart';
import 'package:kikoeru_flutter/src/providers/audience_provider.dart';
import 'package:kikoeru_flutter/src/providers/lyric_provider.dart';
import 'package:kikoeru_flutter/src/services/audio_player_service.dart';
import 'package:kikoeru_flutter/src/services/storage_service.dart';
import 'package:kikoeru_flutter/src/transcription/asr_engine.dart';
import 'package:kikoeru_flutter/src/transcription/asr_models.dart';
import 'package:kikoeru_flutter/src/transcription/transcription_provider.dart';
import 'audience_audio_service_test.dart' show Backend;
import 'transcription_test.dart' show FakeEngine;

class _Auth extends StateNotifier<AuthState> implements AuthNotifier {
  _Auth()
    : super(
        const AuthState(
          host: 'https://server.example.org',
          isLoggedIn: true,
          currentUser: User(id: 1, name: 'A'),
        ),
      );
  void changeAccount() {
    state = const AuthState(
      host: 'https://server.example.org',
      isLoggedIn: true,
      currentUser: User(id: 2, name: 'B'),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Audience extends StateNotifier<AudienceState>
    implements AudienceNotifier {
  _Audience() : super(const AudienceState(ready: true));
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Models extends AsrModelStore {
  _Models(super.directory);
  @override
  Future<bool> ready(WhisperModelSpec model) async => true;
}

class _BlockingEngine extends FakeEngine {
  final started = Completer<void>(), unblock = Completer<void>();
  @override
  void cancel() {
    super.cancel();
    if (started.isCompleted && !unblock.isCompleted) unblock.complete();
  }

  @override
  Future<DecodedChunk> decode(
    String input,
    String output,
    Duration offset,
    Duration length,
  ) async {
    if (!started.isCompleted) started.complete();
    await unblock.future;
    if (cancelled) throw StateError('Cancelled');
    return super.decode(input, output, offset, length);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late AudioTrack track;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    directory = await Directory.systemTemp.createTemp('kiko-coordinator-');
    Hive.init(directory.path);
    await StorageService.init();
    final file = await File(
      '${directory.path}/audio.wav',
    ).writeAsBytes([1, 2, 3]);
    track = AudioTrack(
      id: 'legacy',
      title: 'Rain',
      url: file.uri.toString(),
      age: 'general',
    );
  });
  tearDown(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });
  ProviderContainer setup(
    AsrEngine engine, {
    List<Override> extras = const [],
    _Auth? auth,
  }) {
    final player = AudioPlayerService.forTesting(Backend());
    final container = ProviderContainer(
      overrides: [
        authProvider.overrideWith((_) => auth ?? _Auth()),
        audienceProvider.overrideWith((_) => _Audience()),
        asrEngineProvider.overrideWithValue(engine),
        transcriptionDirectoryProvider.overrideWith((_) async => directory),
        asrModelStoreProvider.overrideWith((_) async => _Models(directory)),
        audioPlayerServiceProvider.overrideWithValue(player),
        currentTrackProvider.overrideWith((_) => const Stream.empty()),
        ...extras,
      ],
    );
    addTearDown(() async {
      container.dispose();
      await player.dispose();
    });
    return container;
  }

  test('startup installs subtitle hooks before audio initialization', () async {
    final container = setup(FakeEngine());
    // The app reads this once before initializing audio/audience state.
    container.read(generatedSubtitleLookupProvider);
    expect(
      () => container.read(transcriptionBootstrapProvider)(),
      returnsNormally,
    );
    expect(
      container.read(audioPlayerServiceProvider).playbackPreparation,
      isNotNull,
    );
    expect(container.read(generatedSubtitleLookupProvider), isNotNull);
    await container.read(transcriptionOptionsProvider.notifier).loaded;
  });

  test(
    'account switch cancels old inference and prevents cross-account binding',
    () async {
      final auth = _Auth(), engine = _BlockingEngine();
      final container = setup(engine, auth: auth);
      await container.read(transcriptionOptionsProvider.notifier).loaded;
      final coordinator = container.read(transcriptionPlaybackProvider);
      final generation = coordinator.generate(track);
      await engine.started.future;
      auth.changeAccount();
      if (!engine.unblock.isCompleted) engine.unblock.complete();
      await expectLater(generation, throwsStateError);
      final bindings = await directory
          .list()
          .where((f) => f.path.contains('binding-'))
          .toList();
      expect(bindings, isEmpty);
    },
  );
  test(
    'cancel during materialization cannot dispatch a stale native job',
    () async {
      final started = Completer<void>(), materialized = Completer<String>();
      final engine = FakeEngine();
      final container = setup(
        engine,
        extras: [
          audioMaterializerProvider.overrideWithValue((path) {
            started.complete();
            return materialized.future;
          }),
        ],
      );
      await container.read(transcriptionOptionsProvider.notifier).loaded;
      final coordinator = container.read(transcriptionPlaybackProvider);
      final generation = coordinator.generate(track);
      await started.future;
      coordinator.cancel();
      materialized.complete(Uri.parse(track.url).toFilePath());
      await expectLater(generation, throwsStateError);
      expect(engine.decodes, 0);
    },
  );
}
