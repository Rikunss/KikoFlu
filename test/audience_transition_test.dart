import 'package:flutter_test/flutter_test.dart';
import 'package:kikoeru_flutter/src/models/audience_mode.dart';
import 'package:kikoeru_flutter/src/services/audience_transition_service.dart';

class RecordingRuntime implements AudienceRuntime {
  final calls = <String>[];
  bool failClear = false;
  @override
  Future<void> blockPlaybackCommands() async => calls.add('block');
  @override
  Future<void> pauseRestrictedPlayback(AudienceMode target) async =>
      calls.add('pause');
  @override
  Future<void> filterQueue(AudienceMode target) async => calls.add('filter');
  @override
  Future<void> clearRestrictedPresentation(AudienceMode target) async {
    calls.add('clear');
    if (failClear) throw StateError('Could not clear metadata');
  }

  @override
  Future<void> pauseRestrictedJobs(AudienceMode target) async =>
      calls.add('jobs');
  @override
  Future<void> applyPlaybackPolicy(AudienceMode target) async =>
      calls.add('policy');
  @override
  Future<void> unblockPlaybackCommands() async => calls.add('unblock');
}

void main() {
  test(
    'switch blocks commands before clearing restricted playback and jobs',
    () async {
      final runtime = RecordingRuntime();
      await AudienceTransitionService(runtime).apply(AudienceMode.general);
      expect(runtime.calls, [
        'block',
        'pause',
        'filter',
        'clear',
        'jobs',
        'policy',
        'unblock',
      ]);
    },
  );

  test('failed cleanup leaves playback blocked', () async {
    final runtime = RecordingRuntime()..failClear = true;
    await expectLater(
      AudienceTransitionService(runtime).apply(AudienceMode.general),
      throwsStateError,
    );
    expect(runtime.calls, ['block', 'pause', 'filter', 'clear']);
  });
}
