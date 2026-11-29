import '../services/audience_policy.dart';
import 'source_connector.dart';
import 'source_models.dart';

class SourceResult {
  const SourceResult({
    this.works = const [],
    this.cursor,
    this.started = false,
    this.loading = false,
    this.error,
  });
  final List<SourceWork> works;
  final String? cursor;
  final bool started, loading;
  final String? error;
  bool get hasMore => !started || cursor != null;
}

class CatalogState {
  const CatalogState(this.query, this.sources);
  final SourceQuery query;
  final Map<String, SourceResult> sources;
  bool get loading => sources.values.any((s) => s.loading);
  bool get hasMore => sources.values.any((s) => s.hasMore && s.error == null);
  List<SourceWork> get visibleWorks {
    final lists = sources.values.map((s) => s.works).toList();
    final result = <SourceWork>[];
    final seen = <String>{};
    final length = lists.fold<int>(0, (n, l) => l.length > n ? l.length : n);
    for (var row = 0; row < length; row++) {
      for (final list in lists) {
        if (row >= list.length) continue;
        final work = list[row];
        if (!AudiencePolicy.allows(work.age, query.mode)) continue;
        if (query.language != null && query.language != work.language) continue;
        if (seen.add(work.identity.key)) result.add(work);
      }
    }
    return result;
  }
}

class SourceCatalog {
  SourceCatalog(List<SourceConnector> connectors, {this.onChanged})
    : connectors = {for (final source in connectors) source.id: source};
  final Map<String, SourceConnector> connectors;
  final void Function(CatalogState)? onChanged;
  late CatalogState state;
  int _revision = 0;
  void _publish(CatalogState value) {
    state = value;
    onChanged?.call(value);
  }

  Future<void> reset(SourceQuery query, Set<String> enabled) async {
    _revision++;
    _publish(
      CatalogState(query, {
        for (final id in connectors.keys)
          if (enabled.contains(id)) id: const SourceResult(),
      }),
    );
    await loadMore();
  }

  Future<void> loadMore({String? retrySource}) async {
    final revision = _revision;
    final pending = <Future<void>>[];
    for (final entry in state.sources.entries.toList()) {
      final old = entry.value;
      if (old.loading ||
          (retrySource == null && (!old.hasMore || old.error != null)) ||
          (retrySource != null && retrySource != entry.key)) {
        continue;
      }
      final source = connectors[entry.key]!;
      _publish(
        CatalogState(state.query, {
          ...state.sources,
          entry.key: SourceResult(
            works: old.works,
            cursor: old.cursor,
            started: old.started,
            loading: true,
          ),
        }),
      );
      pending.add(() async {
        SourceResult next;
        try {
          final page = await source.browse(state.query, cursor: old.cursor);
          next = SourceResult(
            works: [...old.works, ...page.works],
            started: true,
            cursor: page.nextCursor == old.cursor ? null : page.nextCursor,
          );
        } catch (e) {
          next = SourceResult(
            works: old.works,
            cursor: old.cursor,
            started: old.started,
            error: e.toString(),
          );
        }
        if (revision == _revision) {
          _publish(
            CatalogState(state.query, {...state.sources, source.id: next}),
          );
        }
      }());
    }
    await Future.wait(pending);
  }

  void dispose() {
    _revision++;
  }
}
