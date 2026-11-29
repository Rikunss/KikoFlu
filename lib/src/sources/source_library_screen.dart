import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../l10n/app_localizations.dart';
import '../widgets/content_access_gate.dart';
import '../widgets/audience_mode_control.dart';
import 'source_providers.dart';
import 'source_detail_screen.dart';

class SourceLibraryScreen extends ConsumerWidget {
  const SourceLibraryScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    ref.watch(sourceLibraryRevisionProvider);
    final library = ref.watch(sourceLibraryProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(s.sourceLibrary),
        actions: const [AudienceModeControl()],
      ),
      body: library.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stack) => Center(child: Text('$error')),
        data: (library) {
          final works = library.entries
              .where(
                (entry) => ContentAccessGate.permits(context, entry.work.age),
              )
              .toList();
          return works.isEmpty
              ? Center(child: Text(s.noResults))
              : ListView.builder(
                  itemCount: works.length,
                  itemBuilder: (context, index) {
                    final entry = works[index];
                    return ListTile(
                      leading: const Icon(Icons.library_music),
                      title: Text(entry.work.title),
                      subtitle: Text(
                        sourceNames[entry.work.identity.source] ??
                            entry.work.identity.source,
                      ),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => SourceDetailScreen(
                            work: entry.work,
                            saved: entry,
                          ),
                        ),
                      ),
                    );
                  },
                );
        },
      ),
    );
  }
}
