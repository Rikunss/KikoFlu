import '../models/audience_mode.dart';
import 'audience_policy.dart';

/// A synchronous gate shared by direct playback, restoration and media keys.
class AudiencePlaybackGuard {
  AudienceMode _mode = AudienceMode.general;
  bool _blocked = true;
  int _revision = 0;

  int get revision => _revision;
  bool get blocked => _blocked;
  AudienceMode get mode => _mode;

  void beginTransition(AudienceMode target) {
    _blocked = true;
    _mode = target;
    _revision++;
  }

  void finishTransition() => _blocked = false;

  bool allows(String? age) => !_blocked && AudiencePolicy.allows(age, _mode);

  bool permitsCompletion(int revision, String? age) =>
      revision == _revision && allows(age);
}
