import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/audience_mode.dart';
import '../services/audience_mode_store.dart';
import '../services/audience_runtime_adapter.dart';
import '../services/audience_transition_service.dart';
import '../services/audio_player_service.dart';
import '../services/download_service.dart';
import '../services/floating_lyric_service.dart';
import 'lyric_provider.dart';

final audienceProvider = StateNotifierProvider<AudienceNotifier, AudienceState>(
  (ref) {
    return AudienceNotifier(
      store: AudienceModeStore(),
      applyRuntimeMode: (mode) => AudienceTransitionService(
        AudienceRuntimeAdapter(
          target: mode,
          audio: AudioPlayerService.instance,
          downloads: DownloadService.instance,
          clearPresentation: () async {
            ref.read(lyricControllerProvider.notifier).clearLyrics();
            await FloatingLyricService.instance.hide();
          },
        ),
      ).apply(mode),
    );
  },
);

class AudienceState {
  const AudienceState({
    this.mode = AudienceMode.general,
    this.ready = false,
    this.switching = false,
    this.revision = 0,
    this.error,
  });

  final AudienceMode mode;
  final bool ready;
  final bool switching;
  final int revision;
  final String? error;
}

/// Serializes changes to the player policy before exposing a catalog mode.
/// Runtime dependencies are injected so preference loading cannot start audio.
class AudienceNotifier extends StateNotifier<AudienceState> {
  AudienceNotifier({required this.store, required this.applyRuntimeMode})
    : super(const AudienceState());

  final AudienceModeStore store;
  final Future<void> Function(AudienceMode) applyRuntimeMode;
  Future<void> _pending = Future<void>.value();
  int _revision = 0;

  Future<void> initialize() async {
    final revision = _revision;
    AudienceMode mode;
    try {
      mode = await store.read();
    } catch (_) {
      mode = AudienceMode.general;
    }
    if (!mounted || revision != _revision) return;
    await _schedule(mode, persist: false);
  }

  Future<void> setMode(AudienceMode mode) => _schedule(mode, persist: true);
  Future<void> retry() => setMode(state.mode);

  Future<void> _schedule(AudienceMode mode, {required bool persist}) {
    if (!mounted) return Future<void>.value();
    final revision = ++_revision;
    state = AudienceState(mode: mode, switching: true, revision: revision);
    _pending = _pending.then((_) async {
      if (!mounted || revision != _revision) return;
      try {
        await applyRuntimeMode(mode);
      } catch (error) {
        if (mounted && revision == _revision) {
          state = AudienceState(
            mode: mode,
            revision: revision,
            error: error.toString(),
          );
        }
        return;
      }
      if (!mounted || revision != _revision) return;
      String? error;
      if (persist) {
        try {
          await store.write(mode);
        } catch (failure) {
          error = failure.toString();
        }
      }
      if (!mounted || revision != _revision) return;
      state = AudienceState(
        mode: mode,
        ready: true,
        revision: revision,
        error: error,
      );
    });
    return _pending;
  }
}
