import 'package:shared_preferences/shared_preferences.dart';

import '../models/audience_mode.dart';

class AudienceModeStore {
  static const _key = 'audience_mode_v1';

  Future<AudienceMode> read() async {
    final preferences = await SharedPreferences.getInstance();
    return preferences.get(_key) == AudienceMode.r18.name
        ? AudienceMode.r18
        : AudienceMode.general;
  }

  Future<void> write(AudienceMode mode) async {
    final preferences = await SharedPreferences.getInstance();
    if (!await preferences.setString(_key, mode.name)) {
      throw StateError('Could not save audience mode');
    }
  }
}
