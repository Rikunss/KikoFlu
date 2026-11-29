import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../l10n/app_localizations.dart';
import '../providers/audience_provider.dart';
import '../providers/auth_provider.dart';
import '../providers/settings_provider.dart';
import '../providers/update_provider.dart';
import '../widgets/audience_mode_control.dart';
import '../widgets/listening_player.dart';
import '../widgets/listening_shell.dart';
import 'downloads_screen.dart';
import 'listening_home_screen.dart';
import 'my_screen.dart';
import '../sources/source_catalog_screen.dart';
import '../sources/source_providers.dart';
import 'settings_screen.dart';

class MainScreen extends ConsumerWidget {
  const MainScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(audienceProvider.select((state) => state.mode));
    // Reset search fields and selections across audiences, but retain each tab
    // during ordinary navigation within the selected audience.
    return _ListeningMain(key: ValueKey(mode));
  }
}

class _ListeningMain extends ConsumerStatefulWidget {
  const _ListeningMain({super.key});
  @override
  ConsumerState<_ListeningMain> createState() => _ListeningMainState();
}

class _ListeningMainState extends ConsumerState<_ListeningMain> {
  ListeningDestination _destination = ListeningDestination.home;
  final PageStorageBucket _bucket = PageStorageBucket();
  late final TextEditingController _search;
  Timer? _searchDebounce;

  @override
  void initState() {
    super.initState();
    _search = TextEditingController(text: ref.read(sourceSearchProvider));
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _submitSearch(String value) {
    _searchDebounce?.cancel();
    ref.read(sourceSearchProvider.notifier).state = value;
  }

  void _changeSearch(String value) {
    setState(() => _destination = ListeningDestination.search);
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 400), () {
      if (mounted) _submitSearch(value);
    });
  }

  void _open(Widget screen) => Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => screen));

  @override
  Widget build(BuildContext context) {
    ref.listen(sourceSearchProvider, (_, value) {
      if (_search.text != value) {
        _search.value = TextEditingValue(
          text: value,
          selection: TextSelection.collapsed(offset: value.length),
        );
      }
    });
    final auth = ref.watch(authProvider);
    final audience = ref.watch(audienceProvider);
    final offline =
        auth.currentUser != null && !auth.isLoggedIn && auth.error != null;
    return ListeningShell(
      destination: _destination,
      onDestinationChanged: (destination) =>
          setState(() => _destination = destination),
      onOpenSettings: () {
        ref.read(settingsCacheRefreshTriggerProvider.notifier).state++;
        _open(const SettingsScreen());
      },
      onOpenDownloads: () => _open(const DownloadsScreen()),
      showUpdateBadge: ref.watch(showUpdateRedDotProvider),
      searchController: _search,
      onSearchChanged: _changeSearch,
      onSearchSubmitted: _submitSearch,
      audienceControl: const AudienceModeControl(),
      player: const ListeningPlayer(),
      rightPanel: const ListeningNowPlayingPanel(),
      body: Column(
        children: [
          if (offline)
            MaterialBanner(
              content: Text(S.of(context).offlineModeMessage),
              leading: const Icon(Icons.cloud_off),
              actions: [
                TextButton(
                  onPressed: ref.read(authProvider.notifier).retryConnection,
                  child: Text(S.of(context).retry),
                ),
              ],
            ),
          if (audience.ready && audience.error != null)
            MaterialBanner(
              content: Text(S.of(context).audienceChangeFailed),
              actions: [
                TextButton(
                  onPressed: () => ref
                      .read(audienceProvider.notifier)
                      .setMode(audience.mode),
                  child: Text(S.of(context).retry),
                ),
              ],
            ),
          Expanded(
            child: PageStorage(
              bucket: _bucket,
              child: IndexedStack(
                index: _destination.index,
                children: [
                  HeroMode(
                    enabled: _destination == ListeningDestination.home,
                    child: ListeningHomeScreen(
                      onOpenLibrary: () => setState(
                        () => _destination = ListeningDestination.library,
                      ),
                    ),
                  ),
                  HeroMode(
                    enabled: _destination == ListeningDestination.search,
                    child: const SourceCatalogScreen(showSearch: false),
                  ),
                  HeroMode(
                    enabled: _destination == ListeningDestination.library,
                    child: const MyScreen(),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
