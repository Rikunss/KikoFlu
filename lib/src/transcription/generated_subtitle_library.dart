import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import '../models/audience_mode.dart';
import '../services/audience_policy.dart';
import '../sources/source_models.dart';

class GeneratedSubtitleRecord {
  const GeneratedSubtitleRecord({
    required this.identity,
    required this.title,
    required this.output,
    this.age,
    this.version,
  });
  final SourceIdentity identity;
  final String title, output;
  final String? age, version;
}

class GeneratedSubtitleLibrary {
  static bool permits(
    GeneratedSubtitleRecord record,
    AudienceMode mode,
    String account,
  ) =>
      AudiencePolicy.allows(record.age, mode) &&
      (record.identity.source != 'kikoeru' || record.identity.scope == account);
  static Future<List<GeneratedSubtitleRecord>> read(
    Directory directory,
    AudienceMode mode,
    String account,
  ) async {
    final records = <GeneratedSubtitleRecord>[];
    if (!await directory.exists()) return records;
    await for (final file in directory.list()) {
      if (file is! File ||
          !p.basename(file.path).startsWith('binding-') ||
          !file.path.endsWith('.json')) {
        continue;
      }
      try {
        final json = jsonDecode(await file.readAsString()) as Map;
        if (json['complete'] != true ||
            json['identity'] is! String ||
            json['title'] is! String) {
          continue;
        }
        final record = GeneratedSubtitleRecord(
          identity: SourceIdentity.fromKey(json['identity'] as String),
          title: json['title'] as String,
          output: json['output'] as String,
          age: json['age'] as String?,
          version: json['version'] as String?,
        );
        if (!permits(record, mode, account) ||
            !p.isWithin(directory.path, record.output) ||
            !await File(record.output).exists()) {
          continue;
        }
        records.add(record);
      } catch (_) {
        /* Preserve malformed/older records without exposing unclassified metadata. */
      }
    }
    records.sort((a, b) => a.title.compareTo(b.title));
    return records;
  }
}
