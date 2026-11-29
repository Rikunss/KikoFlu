import 'dart:async';
import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../providers/auth_provider.dart';
import '../services/kikoeru_api_service.dart';
import '../providers/audience_provider.dart';
import 'source_models.dart';
import 'source_connector.dart';
import 'source_catalog.dart';
import 'source_library.dart';
import 'source_download.dart';
import 'kikoeru_connector.dart';
import 'website_connector.dart';

const sourceNames = {
  'kikoeru': 'ASMR.one / Kikoeru',
  'japaneseasmr': 'JapaneseASMR',
  'asmr18': 'ASMR18',
};

final sourceConnectorsProvider = Provider<List<SourceConnector>>((ref) {
  final auth = ref.watch(authProvider);
  return [
    KikoeruConnector(
      ref.watch(kikoeruApiServiceProvider),
      host: auth.host ?? 'https://asmr.one',
      account: '${auth.currentUser?.id ?? auth.currentUser?.name ?? "guest"}',
      connected: auth.isLoggedIn,
      token: auth.token,
    ),
    WebsiteConnector.japaneseAsmr(),
    WebsiteConnector.asmr18(),
  ];
});

class SourceSelection {
  const SourceSelection({
    this.enabled = const {'kikoeru', 'japaneseasmr', 'asmr18'},
    this.language,
    this.ready = false,
  });
  final Set<String> enabled;
  final String? language;
  final bool ready;
}

class SourceSelectionNotifier extends StateNotifier<SourceSelection> {
  SourceSelectionNotifier() : super(const SourceSelection()) {
    unawaited(_load());
  }
  int _revision = 0;
  Future<void> _writes = Future.value();
  Future<void> _load() async {
    final revision = _revision;
    final prefs = await SharedPreferences.getInstance();
    if (!mounted || revision != _revision) return;
    final selected = prefs.getStringList('catalog_sources_v1');
    final language = prefs.getString('catalog_language_v1');
    state = SourceSelection(
      enabled: selected == null
          ? state.enabled
          : selected.where(sourceNames.containsKey).toSet(),
      language: ['en', 'ja'].contains(language) ? language : null,
      ready: true,
    );
  }

  Future<void> select({
    Set<String>? sources,
    String? language,
    bool clearLanguage = false,
  }) {
    _revision++;
    state = SourceSelection(
      enabled: sources ?? state.enabled,
      language: clearLanguage ? null : language ?? state.language,
      ready: true,
    );
    final snapshot = state;
    final write = _writes.catchError((Object _) {}).then((_) async {
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setStringList(
        'catalog_sources_v1',
        snapshot.enabled.toList(),
      )) {
        throw StateError('Source preferences could not be saved');
      }
      if (snapshot.language == null) {
        await prefs.remove('catalog_language_v1');
      } else if (!await prefs.setString(
        'catalog_language_v1',
        snapshot.language!,
      )) {
        throw StateError('Language preference could not be saved');
      }
    });
    _writes = write;
    return write;
  }
}

final sourceSelectionProvider =
    StateNotifierProvider<SourceSelectionNotifier, SourceSelection>(
      (ref) => SourceSelectionNotifier(),
    );
final sourceSearchProvider = StateProvider<String>((ref) {
  ref.watch(audienceProvider.select((state) => state.mode));
  return '';
});

class CatalogNotifier extends StateNotifier<CatalogState> {
  CatalogNotifier(
    List<SourceConnector> connectors,
    SourceQuery query,
    Set<String> selected,
  ) : super(CatalogState(query, const {})) {
    catalog = SourceCatalog(
      connectors,
      onChanged: (next) {
        if (mounted) state = next;
      },
    );
    unawaited(catalog.reset(query, selected));
  }
  late final SourceCatalog catalog;
  Future<void> more() => catalog.loadMore();
  Future<void> retry(String source) => catalog.loadMore(retrySource: source);
  Future<void> refresh() =>
      catalog.reset(state.query, state.sources.keys.toSet());
  @override
  void dispose() {
    catalog.dispose();
    super.dispose();
  }
}

final sourceCatalogProvider =
    StateNotifierProvider.autoDispose<CatalogNotifier, CatalogState>((ref) {
      final selection = ref.watch(sourceSelectionProvider);
      final mode = ref.watch(audienceProvider.select((s) => s.mode));
      return CatalogNotifier(
        ref.watch(sourceConnectorsProvider),
        SourceQuery(
          mode: mode,
          text: ref.watch(sourceSearchProvider),
          language: selection.language,
        ),
        selection.ready ? selection.enabled : {},
      );
    });

final sourceLibraryProvider = FutureProvider<SourceLibrary>((ref) async {
  final root = await getApplicationSupportDirectory();
  final library = SourceLibrary(Directory(p.join(root.path, 'source-library')));
  await library.load();
  return library;
});
final sourceDownloaderProvider = FutureProvider<SourceDownloader>((ref) async {
  final library = await ref.watch(sourceLibraryProvider.future);
  final downloader = SourceDownloader(library);
  void sync() {
    final audience = ref.read(audienceProvider);
    downloader.applyAudience(
      audience.mode,
      audience.ready && !audience.switching,
    );
  }

  ref.listen(audienceProvider, (_, __) => sync());
  sync();
  ref.onDispose(() => unawaited(downloader.dispose()));
  return downloader;
});
final sourceDownloadUpdatesProvider = StreamProvider<void>((ref) async* {
  final downloader = await ref.watch(sourceDownloaderProvider.future);
  yield null;
  yield* downloader.updates;
});

/// Watches one recording's download state without rebuilding every consumer
/// of the global update stream.
final sourceDownloadStateProvider =
    StreamProvider.family<SourceDownloadState?, String>((ref, key) async* {
      final downloader = await ref.watch(sourceDownloaderProvider.future);
      yield downloader.states[key];
      await for (final _ in downloader.updates) {
        yield downloader.states[key];
      }
    });

final sourceLibraryRevisionProvider = StateProvider<int>((ref) => 0);
