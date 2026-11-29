import 'package:flutter_test/flutter_test.dart';
import 'package:kikoeru_flutter/src/models/audience_mode.dart';
import 'package:kikoeru_flutter/src/services/audience_policy.dart';

void main() {
  test('General accepts only explicit all-ages classifications', () {
    for (final age in ['general', 'ALL AGES', '全年齢', '全年龄']) {
      expect(
        AudiencePolicy.allows(age, AudienceMode.general),
        isTrue,
        reason: age,
      );
    }
    for (final age in <String?>[
      null,
      '',
      'unknown',
      'R-15',
      '15+',
      'adult',
      'R18',
      'custom',
    ]) {
      expect(
        AudiencePolicy.allows(age, AudienceMode.general),
        isFalse,
        reason: '$age must not enter the all-ages catalog',
      );
    }
  });

  test('R18 mode includes general, R15, adult and unclassified content', () {
    for (final age in <String?>[null, 'general', 'R15', 'adult', 'custom']) {
      expect(AudiencePolicy.allows(age, AudienceMode.r18), isTrue);
    }
  });
}
