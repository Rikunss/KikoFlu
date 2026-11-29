import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../l10n/app_localizations.dart';
import '../screens/search_screen.dart';
import '../screens/work_detail_screen.dart';
import '../widgets/listening_artwork.dart';
import '../widgets/content_access_gate.dart';
import 'source_models.dart';
import 'source_providers.dart';
import 'source_detail_screen.dart';
import 'source_library_screen.dart';

class SourceCatalogScreen extends ConsumerStatefulWidget {
  const SourceCatalogScreen({
    super.key,
    this.header = const [],
    this.showSearch = true,
  });
  final List<Widget> header;
  final bool showSearch;
  @override
  ConsumerState<SourceCatalogScreen> createState() =>
      _SourceCatalogScreenState();
}

class _SourceCatalogScreenState extends ConsumerState<SourceCatalogScreen> {
  late final TextEditingController _search;
  Timer? _debounce;
  @override
  void initState() {
    super.initState();
    _search = TextEditingController(text: ref.read(sourceSearchProvider));
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _open(Widget screen) => Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => screen));
  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final selection = ref.watch(sourceSelectionProvider);
    final catalog = ref.watch(sourceCatalogProvider);
    final works = catalog.visibleWorks
        .where((w) => ContentAccessGate.permits(context, w.age))
        .toList();
    Future<void> save({
      Set<String>? enabled,
      String? language,
      bool clear = false,
    }) async {
      try {
        await ref
            .read(sourceSelectionProvider.notifier)
            .select(sources: enabled, language: language, clearLanguage: clear);
      } catch (error) {
        if (context.mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('$error')));
        }
      }
    }

    return RefreshIndicator(
      onRefresh: ref.read(sourceCatalogProvider.notifier).refresh,
      child: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
            sliver: SliverList.list(
              children: [
                ...widget.header,
                if (widget.showSearch) ...[
                  TextField(
                    controller: _search,
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search),
                      hintText: s.search,
                    ),
                    onChanged: (value) {
                      _debounce?.cancel();
                      _debounce = Timer(const Duration(milliseconds: 400), () {
                        if (mounted) {
                          ref.read(sourceSearchProvider.notifier).state = value;
                        }
                      });
                    },
                    onSubmitted: (value) {
                      _debounce?.cancel();
                      ref.read(sourceSearchProvider.notifier).state = value;
                    },
                  ),
                  const SizedBox(height: 12),
                ],
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final source in sourceNames.entries)
                      FilterChip(
                        label: Text(source.value),
                        selected: selection.enabled.contains(source.key),
                        onSelected: (enabled) {
                          final next = {...selection.enabled};
                          enabled
                              ? next.add(source.key)
                              : next.remove(source.key);
                          save(enabled: next);
                        },
                      ),
                    ActionChip(
                      label: const Text('ASMRchive'),
                      avatar: const Icon(Icons.info_outline, size: 18),
                      onPressed: () => showDialog<void>(
                        context: context,
                        builder: (_) => AlertDialog(
                          title: Text('ASMRchive · ${s.sourceUnavailable}'),
                          content: Text(s.sourceArchiveReason),
                          actions: [
                            TextButton(
                              onPressed: () => launchUrl(
                                Uri.parse('https://asmrchive.moe/about'),
                                mode: LaunchMode.externalApplication,
                              ),
                              child: Text(s.sourceOpenWebsite),
                            ),
                            TextButton(
                              onPressed: () => Navigator.pop(context),
                              child: Text(s.close),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 16,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    DropdownButton<String>(
                      value: selection.language ?? 'all',
                      hint: Text(s.sourceLanguage),
                      items: [
                        DropdownMenuItem(
                          value: 'all',
                          child: Text(s.sourceAllLanguages),
                        ),
                        DropdownMenuItem(
                          value: 'en',
                          child: Text(s.sourceEnglish),
                        ),
                        DropdownMenuItem(
                          value: 'ja',
                          child: Text(s.sourceJapanese),
                        ),
                      ],
                      onChanged: (value) => save(
                        language: value == 'all' ? null : value,
                        clear: value == 'all',
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () => _open(const SourceLibraryScreen()),
                      icon: const Icon(Icons.download_done),
                      label: Text(s.sourceLibrary),
                    ),
                    TextButton(
                      onPressed: () => _open(
                        const Scaffold(body: SafeArea(child: SearchScreen())),
                      ),
                      child: Text(s.sourceAdvancedSearch),
                    ),
                  ],
                ),
                for (final entry in catalog.sources.entries.where(
                  (e) => e.value.error != null,
                ))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.cloud_off),
                    title: Text(sourceNames[entry.key] ?? entry.key),
                    subtitle: Text(entry.value.error!),
                    trailing: TextButton(
                      onPressed: () => ref
                          .read(sourceCatalogProvider.notifier)
                          .retry(entry.key),
                      child: Text(s.retry),
                    ),
                  ),
                if (selection.ready && selection.enabled.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(s.sourceNoSelection),
                  ),
                if (!catalog.loading &&
                    works.isEmpty &&
                    selection.enabled.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(s.sourceEmpty),
                  ),
              ],
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            sliver: SliverLayoutBuilder(
              builder: (context, constraints) => SliverGrid(
                gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 240,
                  mainAxisExtent:
                      220 + MediaQuery.textScalerOf(context).scale(55),
                  crossAxisSpacing: 16,
                  mainAxisSpacing: 16,
                ),
                delegate: SliverChildBuilderDelegate((context, index) {
                  final work = works[index];
                  return SourceWorkCard(
                    work: work,
                    onTap: () {
                      if (work.legacyWork != null) {
                        _open(WorkDetailScreen(work: work.legacyWork!));
                      } else {
                        _open(SourceDetailScreen(work: work));
                      }
                    },
                  );
                }, childCount: works.length),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Center(
                child: catalog.loading
                    ? const CircularProgressIndicator()
                    : catalog.hasMore
                    ? OutlinedButton(
                        onPressed: ref
                            .read(sourceCatalogProvider.notifier)
                            .more,
                        child: Text(s.sourceLoadMore),
                      )
                    : const SizedBox(height: 16),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class SourceWorkCard extends StatelessWidget {
  const SourceWorkCard({super.key, required this.work, required this.onTap});
  final SourceWork work;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => ContentAccessGate(
    age: work.age,
    builder: (_) => Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: SizedBox(
                  width: double.infinity,
                  child: work.artworkUrl == null
                      ? const ColoredBox(
                          color: Color(0xff242424),
                          child: Icon(Icons.graphic_eq, size: 40),
                        )
                      : ListeningArtwork(url: work.artworkUrl),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                work.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              Text(
                work.creator ??
                    sourceNames[work.identity.source] ??
                    work.identity.source,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                '${sourceNames[work.identity.source] ?? work.identity.source} · ${work.language ?? S.of(context).sourceUnknown}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelSmall,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
