import '../models/audience_mode.dart';

abstract class AudienceRuntime {
  Future<void> blockPlaybackCommands();
  Future<void> pauseRestrictedPlayback(AudienceMode target);
  Future<void> filterQueue(AudienceMode target);
  Future<void> clearRestrictedPresentation(AudienceMode target);
  Future<void> pauseRestrictedJobs(AudienceMode target);
  Future<void> applyPlaybackPolicy(AudienceMode target);
  Future<void> unblockPlaybackCommands();
}

class AudienceTransitionService {
  const AudienceTransitionService(this.runtime);
  final AudienceRuntime runtime;

  Future<void> apply(AudienceMode target) async {
    await runtime.blockPlaybackCommands();
    await runtime.pauseRestrictedPlayback(target);
    await runtime.filterQueue(target);
    await runtime.clearRestrictedPresentation(target);
    await runtime.pauseRestrictedJobs(target);
    await runtime.applyPlaybackPolicy(target);
    // Deliberately not in finally: failed cleanup must keep commands blocked.
    await runtime.unblockPlaybackCommands();
  }
}
