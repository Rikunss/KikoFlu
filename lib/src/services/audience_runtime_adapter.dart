import '../models/audience_mode.dart';
import 'audience_policy.dart';
import 'audience_transition_service.dart';
import 'audio_player_service.dart';
import 'download_service.dart';

class AudienceRuntimeAdapter implements AudienceRuntime {
  AudienceRuntimeAdapter({
    required this.target,
    required this.audio,
    required this.downloads,
    required this.clearPresentation,
  });

  final AudienceMode target;
  final AudioPlayerService audio;
  final DownloadService downloads;
  final Future<void> Function() clearPresentation;

  @override
  Future<void> blockPlaybackCommands() async {
    audio.audienceGuard.beginTransition(target);
  }

  @override
  Future<void> pauseRestrictedPlayback(AudienceMode target) async {
    final current = audio.currentTrack;
    if (audio.hasPendingSourceLoads ||
        (current != null && !AudiencePolicy.allows(current.age, target))) {
      await audio.pause();
    }
  }

  @override
  Future<void> filterQueue(AudienceMode target) =>
      audio.filterAudienceQueue(target);

  @override
  Future<void> clearRestrictedPresentation(AudienceMode target) async {
    if (target == AudienceMode.general) await clearPresentation();
  }

  @override
  Future<void> pauseRestrictedJobs(AudienceMode target) =>
      downloads.applyAudienceMode(target);

  @override
  Future<void> applyPlaybackPolicy(AudienceMode target) async {
    // beginTransition installed the target synchronously while keeping it closed.
  }

  @override
  Future<void> unblockPlaybackCommands() async =>
      audio.audienceGuard.finishTransition();
}
