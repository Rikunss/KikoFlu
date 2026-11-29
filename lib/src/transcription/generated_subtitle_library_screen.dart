import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../l10n/app_localizations.dart';
import '../models/lyric.dart';
import '../providers/audience_provider.dart';
import '../providers/auth_provider.dart';
import '../providers/audio_provider.dart';
import '../widgets/content_access_gate.dart';
import '../widgets/global_audio_player_wrapper.dart';
import '../widgets/audience_mode_control.dart';
import '../sources/source_providers.dart' show sourceNames;
import 'generated_subtitle_library.dart';
import 'transcription_provider.dart';

final generatedSubtitleRecordsProvider =
    FutureProvider.autoDispose<List<GeneratedSubtitleRecord>>((ref) async {
      final mode = ref.watch(audienceProvider.select((s) => s.mode));
      ref.watch(
        authProvider.select(
          (s) => (s.host, s.currentUser?.id ?? s.currentUser?.name),
        ),
      );
      ref.watch(generatedSubtitleRevisionProvider);
      final account = ref.read(transcriptionPlaybackProvider).accountContext;
      return GeneratedSubtitleLibrary.read(
        await ref.watch(transcriptionDirectoryProvider.future),
        mode,
        account,
      );
    });

class GeneratedSubtitleLibraryScreen extends ConsumerWidget {
  const GeneratedSubtitleLibraryScreen({super.key, this.embedded = false});
  final bool embedded;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context),
        records = ref.watch(generatedSubtitleRecordsProvider);
    return GlobalAudioPlayerWrapper(
      showMiniPlayer: !embedded,
      child: Scaffold(
        appBar: embedded
            ? null
            : AppBar(
                title: Text(s.transcriptionGenerated),
                actions: const [AudienceModeControl()],
              ),
        body: records.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) => Center(child: Text('$error')),
          data: (records) => records.isEmpty
              ? Center(child: Text(s.noResults))
              : ListView.builder(
                  itemCount: records.length,
                  itemBuilder: (context, index) {
                    final record = records[index];
                    return ListTile(
                      leading: const Icon(Icons.subtitles_outlined),
                      title: Text(record.title),
                      subtitle: Text(
                        sourceNames[record.identity.source] ??
                            record.identity.source,
                      ),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => _GeneratedPreview(record),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ),
    );
  }
}

class _GeneratedPreview extends ConsumerWidget {
  const _GeneratedPreview(this.record);
  final GeneratedSubtitleRecord record;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final audience = ref.watch(audienceProvider);
    ref.watch(authProvider);
    final coordinator = ref.read(transcriptionPlaybackProvider);
    if (!GeneratedSubtitleLibrary.permits(
      record,
      audience.mode,
      coordinator.accountContext,
    )) {
      return const ContentUnavailableScreen();
    }
    final track = ref.watch(currentTrackProvider).value;
    final version =
        track?.audioVersion ??
        track?.hash ??
        (track == null
            ? null
            : Uri.parse(track.url).replace(query: '').toString());
    final canSeek =
        track != null &&
        coordinator.identity(track) == record.identity.key &&
        record.version != null &&
        record.version == version;
    return GlobalAudioPlayerWrapper(
      child: Scaffold(
        appBar: AppBar(
          title: Text(record.title),
          actions: const [AudienceModeControl()],
        ),
        body: FutureBuilder<String>(
          future: File(record.output).readAsString(),
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Center(child: Text('${snapshot.error}'));
            }
            if (!snapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final lines = LyricParser.parse(snapshot.data!);
            if (lines.isEmpty) {
              return Center(child: Text(S.of(context).transcriptionNoSpeech));
            }
            return ListView.builder(
              itemCount: lines.length,
              itemBuilder: (context, index) {
                final line = lines[index];
                return ListTile(
                  title: Text(line.text),
                  subtitle: Text(line.startTime.toString().split('.').first),
                  onTap: canSeek
                      ? () => ref
                            .read(audioPlayerServiceProvider)
                            .seek(line.startTime)
                      : null,
                );
              },
            );
          },
        ),
      ),
    );
  }
}
