import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../l10n/app_localizations.dart';
import '../providers/audio_provider.dart';
import '../providers/lyric_provider.dart';
import '../screens/audio_player_screen.dart';
import 'content_access_gate.dart';
import 'listening_artwork.dart';
import 'player/lyric_display_widget.dart';

class ListeningPlayer extends ConsumerWidget {
  const ListeningPlayer({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(lyricAutoLoaderProvider);
    final s = S.of(context);
    final track = ref.watch(currentTrackProvider).valueOrNull;
    if (track == null || !ContentAccessGate.permits(context, track.age)) {
      return const SizedBox.shrink();
    }
    final controller = ref.read(audioPlayerControllerProvider.notifier);
    final playing = ref.watch(isPlayingProvider);
    final duration = ref.watch(durationProvider).valueOrNull ?? Duration.zero;
    final position = ref.watch(positionProvider).valueOrNull ?? Duration.zero;
    final loading = ref.watch(isTrackLoadingProvider).valueOrNull ?? false;
    final total = duration.inMilliseconds.toDouble();
    final progress = total <= 0
        ? 0.0
        : (position.inMilliseconds / total).clamp(0.0, 1.0);
    void openPlayer() => Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const AudioPlayerScreen()));
    String time(Duration value) =>
        '${value.inMinutes}:${(value.inSeconds % 60).toString().padLeft(2, '0')}';
    Widget playButton() => IconButton.filled(
      tooltip: playing ? s.pause : s.resume,
      onPressed: loading
          ? null
          : playing
          ? controller.pause
          : controller.play,
      icon: loading
          ? const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 840;
        final identity = InkWell(
          onTap: openPlayer,
          child: Row(
            children: [
              SizedBox(
                width: 48,
                height: 48,
                child: ListeningArtwork(url: track.artworkUrl),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    if (track.artist != null)
                      Text(
                        track.artist!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
        return Material(
          color: Theme.of(context).colorScheme.surface,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: compact
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Expanded(child: identity),
                          const SizedBox(width: 12),
                          playButton(),
                        ],
                      ),
                      const SizedBox(height: 8),
                      LinearProgressIndicator(value: progress, minHeight: 2),
                    ],
                  )
                : Row(
                    children: [
                      Expanded(flex: 3, child: identity),
                      Expanded(
                        flex: 5,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                IconButton(
                                  tooltip: s.listeningPrevious,
                                  onPressed: controller.skipToPrevious,
                                  icon: const Icon(Icons.skip_previous_rounded),
                                ),
                                playButton(),
                                IconButton(
                                  tooltip: s.listeningNext,
                                  onPressed: ref.watch(canSkipNextProvider)
                                      ? controller.skipToNext
                                      : null,
                                  icon: const Icon(Icons.skip_next_rounded),
                                ),
                              ],
                            ),
                            Row(
                              children: [
                                Text(
                                  time(position),
                                  style: Theme.of(context).textTheme.labelSmall,
                                ),
                                Expanded(
                                  child: Slider(
                                    value: progress,
                                    onChanged: total > 0
                                        ? (value) => controller.seek(
                                            Duration(
                                              milliseconds: (value * total)
                                                  .round(),
                                            ),
                                          )
                                        : null,
                                    onChangeEnd: total > 0
                                        ? (value) => controller.seekAndPersist(
                                            Duration(
                                              milliseconds: (value * total)
                                                  .round(),
                                            ),
                                          )
                                        : null,
                                  ),
                                ),
                                Text(
                                  time(duration),
                                  style: Theme.of(context).textTheme.labelSmall,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        flex: 2,
                        child: Row(
                          children: [
                            IconButton(
                              tooltip: s.listeningNowPlaying,
                              onPressed: openPlayer,
                              icon: const Icon(Icons.open_in_full, size: 18),
                            ),
                            const Icon(Icons.volume_up_outlined, size: 20),
                            Expanded(
                              child: Slider(
                                value: ref
                                    .watch(audioPlayerControllerProvider)
                                    .volume
                                    .clamp(0.0, 1.0),
                                semanticFormatterCallback: (value) =>
                                    '${s.volume} ${(value * 100).round()}%',
                                onChanged: controller.setVolume,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
          ),
        );
      },
    );
  }
}

class ListeningNowPlayingPanel extends ConsumerWidget {
  const ListeningNowPlayingPanel({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final track = ref.watch(currentTrackProvider).valueOrNull;
    if (track == null || !ContentAccessGate.permits(context, track.age)) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(s.listeningNothingPlaying, textAlign: TextAlign.center),
        ),
      );
    }
    final queue = ref.watch(queueProvider).valueOrNull ?? [];
    final lyrics = ref.watch(lyricControllerProvider);
    return DefaultTabController(
      length: 2,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              s.listeningNowPlaying,
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: AspectRatio(
              aspectRatio: 1,
              child: ListeningArtwork(url: track.artworkUrl),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              track.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
            ),
          ),
          TabBar(
            tabs: [
              Tab(text: s.listeningQueue),
              Tab(text: s.listeningSubtitles),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: [
                ListView.builder(
                  itemCount: queue.length,
                  itemBuilder: (context, index) {
                    final item = queue[index];
                    if (!ContentAccessGate.permits(context, item.age)) {
                      return const SizedBox.shrink();
                    }
                    return Material(
                      color: Colors.transparent,
                      child: ListTile(
                        dense: true,
                        selected: item.id == track.id,
                        leading: Icon(
                          item.id == track.id
                              ? Icons.graphic_eq
                              : Icons.music_note_outlined,
                          size: 20,
                        ),
                        title: Text(
                          item.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onTap: () => ref
                            .read(audioPlayerControllerProvider.notifier)
                            .skipToIndex(index),
                      ),
                    );
                  },
                ),
                lyrics.lyrics.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text(s.listeningNoSubtitles),
                        ),
                      )
                    : const FullLyricDisplay(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
