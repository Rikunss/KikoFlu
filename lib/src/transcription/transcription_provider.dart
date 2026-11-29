import 'dart:async';
import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/audio_track.dart';
import '../providers/audience_provider.dart';
import '../providers/audio_provider.dart';
import '../providers/auth_provider.dart';
import '../providers/lyric_provider.dart';
import '../sources/source_providers.dart';
import 'asr_engine.dart';
import 'asr_models.dart';
import 'audio_input.dart';
import 'transcription_jobs.dart';
import 'transcription_coordinator.dart';

enum SubtitleGenerationMode { off, before, whileListening }

class TranscriptionOptions {
  const TranscriptionOptions({
    this.mode = SubtitleGenerationMode.off,
    this.model = 'tiny',
    this.language = 'auto',
    this.ready = false,
  });
  final SubtitleGenerationMode mode;
  final String model, language;
  final bool ready;
  WhisperModelSpec get modelSpec =>
      model == 'base' ? WhisperModelSpec.base : WhisperModelSpec.tiny;
}

class TranscriptionOptionsNotifier extends StateNotifier<TranscriptionOptions> {
  TranscriptionOptionsNotifier() : super(const TranscriptionOptions()) {
    loaded = _load();
  }
  late final Future<void> loaded;
  int _revision = 0;
  Future<void> _pending = Future.value();
  Future<void> _load() async {
    final revision = _revision;
    final prefs = await SharedPreferences.getInstance();
    if (!mounted || revision != _revision) return;
    state = TranscriptionOptions(
      ready: true,
      mode: SubtitleGenerationMode.values.firstWhere(
        (m) => m.name == prefs.getString('asr_mode_v1'),
        orElse: () => SubtitleGenerationMode.off,
      ),
      model: prefs.getString('asr_model_v1') == 'base' ? 'base' : 'tiny',
      language: ['en', 'ja'].contains(prefs.getString('asr_language_v1'))
          ? prefs.getString('asr_language_v1')!
          : 'auto',
    );
  }

  Future<void> update({
    SubtitleGenerationMode? mode,
    String? model,
    String? language,
  }) {
    _revision++;
    state = TranscriptionOptions(
      ready: true,
      mode: mode ?? state.mode,
      model: model ?? state.model,
      language: language ?? state.language,
    );
    final next = state;
    final write = _pending.catchError((Object _) {}).then((_) async {
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setString('asr_mode_v1', next.mode.name) ||
          !await prefs.setString('asr_model_v1', next.model) ||
          !await prefs.setString('asr_language_v1', next.language)) {
        throw StateError('Subtitle preferences could not be saved');
      }
    });
    _pending = write;
    return write;
  }
}

final transcriptionOptionsProvider =
    StateNotifierProvider<TranscriptionOptionsNotifier, TranscriptionOptions>(
      (ref) => TranscriptionOptionsNotifier(),
    );
final generatedSubtitleRevisionProvider = StateProvider<int>((ref) => 0);
final transcriptionDirectoryProvider = FutureProvider<Directory>((ref) async {
  final directory = Directory(
    p.join((await getApplicationSupportDirectory()).path, 'local-subtitles'),
  );
  await directory.create(recursive: true);
  return directory;
});
final asrEngineProvider = Provider<AsrEngine>((ref) => NativeAsrEngine());
final audioMaterializerProvider = Provider<Future<String> Function(String)>(
  (ref) => materializeAudio,
);
final asrModelStoreProvider = FutureProvider<AsrModelStore>(
  (ref) async =>
      AsrModelStore(await ref.watch(transcriptionDirectoryProvider.future)),
);
final transcriptionJobsProvider = FutureProvider<TranscriptionJobs>((
  ref,
) async {
  final jobs = TranscriptionJobs(
    await ref.watch(transcriptionDirectoryProvider.future),
    ref.watch(asrEngineProvider),
  );
  ref.onDispose(() => unawaited(jobs.dispose()));
  return jobs;
});
final transcriptionUpdatesProvider = StreamProvider<void>((ref) async* {
  final jobs = await ref.watch(transcriptionJobsProvider.future);
  yield null;
  yield* jobs.updates;
});

class TranscriptionPreparationStatus {
  const TranscriptionPreparationStatus({
    this.track,
    this.waiting = false,
    this.error,
  });
  final AudioTrack? track;
  final bool waiting;
  final String? error;
}

final transcriptionPreparationStatusProvider =
    StateProvider<TranscriptionPreparationStatus>(
      (ref) => const TranscriptionPreparationStatus(),
    );

final transcriptionPlaybackProvider =
    Provider<TranscriptionPlaybackCoordinator>((ref) {
      final coordinator = TranscriptionPlaybackCoordinator(ref);
      ref.listen(
        authProvider.select(
          (auth) => (auth.host, auth.currentUser?.id ?? auth.currentUser?.name),
        ),
        (previous, next) {
          if (previous != null && previous != next) {
            coordinator.accountChanged();
          }
        },
      );
      ref.listen(audienceProvider, (_, next) {
        if (!next.ready || next.switching) {
          coordinator.cancel();
          ref.read(transcriptionPreparationStatusProvider.notifier).state =
              const TranscriptionPreparationStatus();
        }
      });
      ref.listen(transcriptionOptionsProvider, (previous, next) {
        if (previous != null &&
            (previous.mode != next.mode ||
                previous.model != next.model ||
                previous.language != next.language)) {
          coordinator.cancel();
          ref.read(transcriptionPreparationStatusProvider.notifier).state =
              const TranscriptionPreparationStatus();
        }
      });
      ref.listen(currentTrackProvider, (previous, next) {
        coordinator.trackChanged(next.value);
      });
      ref.onDispose(coordinator.dispose);
      return coordinator;
    });

/// The app invokes the returned installer before restoration, after provider
/// construction. Updating the lyric lookup during provider creation violates
/// Riverpod's initialization rules and aborts startup.
final transcriptionBootstrapProvider = Provider<void Function()>((ref) {
  final coordinator = ref.read(transcriptionPlaybackProvider);
  final service = ref.read(audioPlayerServiceProvider);
  var lastCheckpoint = -1;
  ref.listen(positionProvider, (_, next) {
    final position = next.value;
    final track = service.currentTrack;
    if (position == null ||
        track?.sourceKey == null ||
        position.inSeconds ~/ 5 == lastCheckpoint) {
      return;
    }
    lastCheckpoint = position.inSeconds ~/ 5;
    final library = ref.read(sourceLibraryProvider).value;
    if (library != null) {
      unawaited(
        library
            .checkpoint(track!.sourceKey!, position.inMilliseconds)
            .catchError((Object _) {}),
      );
    }
  });
  ref.onDispose(() {
    service.playbackPreparation = null;
  });
  return () {
    service.playbackPreparation = coordinator.beforePlayback;
    ref.read(generatedSubtitleLookupProvider.notifier).state =
        coordinator.cachedSubtitle;
  };
});
