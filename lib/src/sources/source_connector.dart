import 'source_models.dart';

abstract class SourceConnector {
  String get id;
  String get name;
  Future<SourcePage> browse(SourceQuery query, {String? cursor});
  Future<SourceDetails> details(SourceWork work);
}

class SourceException implements Exception {
  const SourceException(this.message);
  final String message;
  @override
  String toString() => message;
}
