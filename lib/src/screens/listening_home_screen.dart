import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../l10n/app_localizations.dart';
import '../providers/auth_provider.dart';
import '../providers/history_provider.dart';
import '../sources/source_catalog_screen.dart';
import '../sources/source_library_screen.dart';
import '../widgets/content_access_gate.dart';
import '../widgets/listening_work_card.dart';
import 'login_screen.dart';

class ListeningHomeScreen extends ConsumerWidget {
  const ListeningHomeScreen({super.key, required this.onOpenLibrary});
  final VoidCallback onOpenLibrary;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final auth = ref.watch(authProvider);
    final history = ref
        .watch(historyProvider)
        .records
        .where((record) => ContentAccessGate.permits(context, record.work.age))
        .take(8)
        .toList();
    void open(Widget screen) => Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => screen));
    return SourceCatalogScreen(
      showSearch: false,
      header: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ActionChip(
              avatar: const Icon(Icons.download_done, size: 18),
              label: Text(s.listeningOfflineLibrary),
              onPressed: onOpenLibrary,
            ),
            ActionChip(
              avatar: const Icon(Icons.library_music, size: 18),
              label: Text(s.sourceLibrary),
              onPressed: () => open(const SourceLibraryScreen()),
            ),
            if (!auth.isLoggedIn)
              ActionChip(
                avatar: const Icon(Icons.login, size: 18),
                label: Text(s.login),
                onPressed: () => open(const LoginScreen()),
              ),
          ],
        ),
        if (history.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Text(
              s.listeningContinue,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
          ),
          SizedBox(
            height: 220 + MediaQuery.textScalerOf(context).scale(64),
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: history.length,
              separatorBuilder: (_, __) => const SizedBox(width: 16),
              itemBuilder: (_, index) => SizedBox(
                width: 175,
                child: ListeningWorkCard(work: history[index].work),
              ),
            ),
          ),
        ],
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 20),
          child: Text(
            s.listeningDiscover,
            style: Theme.of(context).textTheme.headlineSmall,
          ),
        ),
      ],
    );
  }
}
