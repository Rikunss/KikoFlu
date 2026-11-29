import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoeru_flutter/src/models/audience_mode.dart';
import 'package:kikoeru_flutter/src/sources/source_models.dart';
import 'package:kikoeru_flutter/src/transcription/generated_subtitle_library.dart';

void main() {
  test(
    'generated library filters ratings, private account scope and missing files',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'kiko-generated-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final subtitle = await File(
        '${directory.path}/output.srt',
      ).writeAsString('1\n00:00:00,000 --> 00:00:01,000\nRain\n');
      for (final item in [
        ('public', 'public', 'general'),
        ('adult', 'public', 'r18'),
        ('kikoeru', 'account-a', 'general'),
        ('kikoeru', 'account-b', 'general'),
        ('unknown', 'public', null),
      ]) {
        await File(
          '${directory.path}/binding-${item.$1}-${item.$2}.json',
        ).writeAsString(
          jsonEncode({
            'identity': SourceIdentity(item.$1, item.$2, '1').key,
            'age': item.$3,
            'title': '${item.$1}:${item.$2}',
            'output': subtitle.path,
            'complete': true,
          }),
        );
      }
      final general = await GeneratedSubtitleLibrary.read(
        directory,
        AudienceMode.general,
        'account-a',
      );
      expect(general.map((r) => r.title).toSet(), {
        'public:public',
        'kikoeru:account-a',
      });
      final adult = await GeneratedSubtitleLibrary.read(
        directory,
        AudienceMode.r18,
        'account-a',
      );
      expect(adult.length, 4);
      await subtitle.delete();
      expect(
        await GeneratedSubtitleLibrary.read(
          directory,
          AudienceMode.r18,
          'account-a',
        ),
        isEmpty,
      );
    },
  );
}
