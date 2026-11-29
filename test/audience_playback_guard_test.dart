import 'package:flutter_test/flutter_test.dart';
import 'package:kikoeru_flutter/src/models/audience_mode.dart';
import 'package:kikoeru_flutter/src/services/audience_playback_guard.dart';

void main() {
  test(
    'startup and mode transitions block even general media-key playback',
    () {
      final guard = AudiencePlaybackGuard();
      expect(guard.allows('general'), isFalse);
      guard.beginTransition(AudienceMode.r18);
      expect(guard.allows('adult'), isFalse);
      guard.finishTransition();
      expect(guard.allows('adult'), isTrue);
      guard.beginTransition(AudienceMode.general);
      expect(guard.allows('general'), isFalse);
      guard.finishTransition();
      expect(guard.allows('general'), isTrue);
      expect(guard.allows('adult'), isFalse);
      expect(guard.allows(null), isFalse);
    },
  );

  test('late resolutions from an earlier audience revision cannot commit', () {
    final guard = AudiencePlaybackGuard();
    guard.beginTransition(AudienceMode.r18);
    guard.finishTransition();
    final ticket = guard.revision;
    guard.beginTransition(AudienceMode.general);
    guard.finishTransition();
    expect(guard.permitsCompletion(ticket, 'adult'), isFalse);
    expect(guard.permitsCompletion(ticket, 'general'), isFalse);
    expect(guard.permitsCompletion(guard.revision, 'general'), isTrue);
  });
}
