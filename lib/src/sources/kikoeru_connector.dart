import '../models/work.dart';
import '../services/kikoeru_api_service.dart';
import 'source_models.dart';
import 'source_connector.dart';

class KikoeruConnector implements SourceConnector {
  KikoeruConnector(
    this.api, {
    required this.host,
    required this.account,
    required this.connected,
    this.token,
  });
  final KikoeruApiService api;
  final String host, account;
  final bool connected;
  final String? token;
  @override
  String get id => 'kikoeru';
  @override
  String get name => 'ASMR.one / Kikoeru';
  String get scope =>
      '${Uri.parse(host.startsWith('http') ? host : 'https://$host').replace(query: '', fragment: '').toString().replaceFirst(RegExp(r'/$'), '')}/account/${Uri.encodeComponent(account)}';
  @override
  Future<SourcePage> browse(SourceQuery query, {String? cursor}) async {
    if (!connected) {
      throw const SourceException(
        'Sign in to your Kikoeru source to browse it',
      );
    }
    final page = int.tryParse(cursor ?? '1') ?? 1;
    final data = query.text.trim().isEmpty
        ? await api.getWorks(page: page, pageSize: 40)
        : await api.searchWorks(
            keyword: query.text.trim(),
            page: page,
            pageSize: 40,
          );
    final works = (data['works'] as List? ?? []).whereType<Map>().map((item) {
      final work = Work.fromJson(Map<String, dynamic>.from(item));
      final editions = item['language_editions'] as List?;
      String? language = item['audio_language'] as String?;
      if (language == null && editions?.length == 1) {
        language = (editions!.single as Map?)?['lang'] as String?;
      }
      return SourceWork(
        identity: SourceIdentity(id, scope, '${work.id}'),
        title: work.title,
        pageUrl: '$host/work/${work.id}',
        artworkUrl: work.getCoverImageUrl(host, token: token),
        creator: work.name,
        age: work.age,
        language: language,
        release: work.release,
        catalogCode: work.sourceId,
        legacyWork: work,
      );
    }).toList();
    final totalPages = (data['pagination'] as Map?)?['totalPages'] as num?;
    return SourcePage(
      works,
      nextCursor: totalPages != null
          ? (page < totalPages ? '${page + 1}' : null)
          : (works.length == 40 ? '${page + 1}' : null),
    );
  }

  @override
  Future<SourceDetails> details(SourceWork work) => throw const SourceException(
    'Open this work with the existing Kikoeru work screen',
  );
}
