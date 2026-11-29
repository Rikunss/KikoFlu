import 'package:flutter_test/flutter_test.dart';
import 'package:kikoeru_flutter/src/models/audience_mode.dart';
import 'package:kikoeru_flutter/src/models/download_task.dart';
import 'package:kikoeru_flutter/src/services/download_service.dart';

void main() {
  test(
    'downloads stay closed until policy loads and reject unknown and R15 in General',
    () async {
      final service = DownloadService.instance;
      DownloadTask task(Map<String, dynamic>? metadata) => DownloadTask(
        id: 'test',
        workId: 1,
        workTitle: 'Fixture',
        fileName: 'a.mp3',
        downloadUrl: 'https://example.test/a',
        createdAt: DateTime(2026),
        workMetadata: metadata,
      );
      expect(service.isTaskAllowed(task({'age': 'general'})), isFalse);
      await service.applyAudienceMode(AudienceMode.r18);
      expect(service.isTaskAllowed(task(null)), isTrue);
      expect(service.isTaskAllowed(task({'age': 'R15'})), isTrue);
      await service.applyAudienceMode(AudienceMode.general);
      expect(service.isTaskAllowed(task({'age': 'general'})), isTrue);
      expect(
        service.isTaskAllowed(task({'age_category_string': '全年齢'})),
        isTrue,
      );
      expect(service.isTaskAllowed(task(null)), isFalse);
      expect(service.isTaskAllowed(task({'age': 'R15'})), isFalse);
      expect(service.isTaskAllowed(task({'age': 'adult'})), isFalse);
    },
  );
}
