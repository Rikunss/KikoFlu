import 'package:flutter/material.dart';
import '../../l10n/app_localizations.dart';
import '../theme/listening_theme.dart';

enum ListeningDestination { home, search, library }

class ListeningShell extends StatelessWidget {
  const ListeningShell({
    super.key,
    required this.destination,
    required this.onDestinationChanged,
    required this.body,
    required this.onOpenSettings,
    this.player,
    this.rightPanel,
    this.audienceControl,
    this.onOpenDownloads,
    this.showUpdateBadge = false,
    this.searchController,
    this.onSearchChanged,
    this.onSearchSubmitted,
  });

  final ListeningDestination destination;
  final ValueChanged<ListeningDestination> onDestinationChanged;
  final Widget body;
  final VoidCallback onOpenSettings;
  final VoidCallback? onOpenDownloads;
  final Widget? player;
  final Widget? rightPanel;
  final Widget? audienceControl;
  final bool showUpdateBadge;
  final TextEditingController? searchController;
  final ValueChanged<String>? onSearchChanged, onSearchSubmitted;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final panel =
        theme.extension<ListeningColors>()?.panel ?? theme.colorScheme.surface;
    final labels = [s.navHome, s.navSearch, s.listeningLibrary];
    const icons = [
      Icons.home_rounded,
      Icons.search_rounded,
      Icons.library_music_outlined,
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 840;
        final showPanel = constraints.maxWidth >= 1200 && rightPanel != null;
        Widget navigationItem(int index) => Material(
          color: Colors.transparent,
          child: ListTile(
            leading: Icon(icons[index]),
            title: Text(
              labels[index],
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            selected: destination.index == index,
            selectedColor: theme.colorScheme.primary,
            selectedTileColor: theme.colorScheme.surfaceContainerHigh,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(6),
            ),
            onTap: () =>
                onDestinationChanged(ListeningDestination.values[index]),
          ),
        );
        final brand = Row(
          children: [
            Icon(
              Icons.graphic_eq_rounded,
              color: theme.colorScheme.primary,
              size: 30,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                'KikoFlu',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        );
        final header = Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
          child: Row(
            children: [
              Expanded(
                child: compact && destination != ListeningDestination.search
                    ? brand
                    : TextField(
                        controller: searchController,
                        textInputAction: TextInputAction.search,
                        onTap: () =>
                            onDestinationChanged(ListeningDestination.search),
                        onChanged: onSearchChanged,
                        onSubmitted: onSearchSubmitted,
                        decoration: InputDecoration(
                          hintText: s.listeningSearchHint,
                          prefixIcon: const Icon(Icons.search, size: 22),
                          filled: true,
                          fillColor: theme.colorScheme.surfaceContainerHigh,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(40),
                            borderSide: BorderSide.none,
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(40),
                            borderSide: BorderSide.none,
                          ),
                          suffixIcon: searchController?.text.isNotEmpty == true
                              ? IconButton(
                                  tooltip: s.clear,
                                  icon: const Icon(Icons.close),
                                  onPressed: () {
                                    searchController!.clear();
                                    onSearchChanged?.call('');
                                    onSearchSubmitted?.call('');
                                  },
                                )
                              : null,
                        ),
                      ),
              ),
              const SizedBox(width: 8),
              if (audienceControl != null) Flexible(child: audienceControl!),
              IconButton(
                tooltip: s.navSettings,
                onPressed: onOpenSettings,
                icon: Badge(
                  isLabelVisible: showUpdateBadge,
                  child: const Icon(Icons.settings_outlined),
                ),
              ),
            ],
          ),
        );
        return Scaffold(
          body: SafeArea(
            child: Column(
              children: [
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!compact)
                        SizedBox(
                          width: 220,
                          child: Container(
                            margin: const EdgeInsets.fromLTRB(8, 8, 0, 8),
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: panel,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: ListView(
                              children: [
                                Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: brand,
                                ),
                                for (
                                  var index = 0;
                                  index < labels.length;
                                  index++
                                )
                                  navigationItem(index),
                                const Divider(height: 32),
                                if (onOpenDownloads != null)
                                  Material(
                                    color: Colors.transparent,
                                    child: ListTile(
                                      leading: const Icon(
                                        Icons.download_outlined,
                                      ),
                                      title: Text(s.downloaded),
                                      onTap: onOpenDownloads,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      Expanded(
                        child: Column(
                          children: [
                            header,
                            Expanded(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(
                                  compact ? 0 : 10,
                                ),
                                child: body,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (showPanel)
                        SizedBox(
                          width: 280,
                          child: Container(
                            margin: const EdgeInsets.fromLTRB(0, 8, 8, 8),
                            decoration: BoxDecoration(
                              color: panel,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: rightPanel!,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                if (player != null) player!,
                if (compact)
                  NavigationBar(
                    height:
                        72 +
                        (MediaQuery.textScalerOf(context).scale(14) - 14).clamp(
                          0,
                          28,
                        ),
                    selectedIndex: destination.index,
                    onDestinationSelected: (index) => onDestinationChanged(
                      ListeningDestination.values[index],
                    ),
                    destinations: [
                      for (var index = 0; index < labels.length; index++)
                        NavigationDestination(
                          icon: Icon(icons[index]),
                          label: labels[index],
                        ),
                    ],
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
