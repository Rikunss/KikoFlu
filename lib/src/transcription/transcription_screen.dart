import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../l10n/app_localizations.dart';
import '../models/audience_mode.dart';
import '../providers/audience_provider.dart';
import '../providers/audio_provider.dart';
import '../widgets/content_access_gate.dart';
import '../widgets/audience_mode_control.dart';
import 'transcription_jobs.dart';
import 'transcription_provider.dart';
import 'generated_subtitle_library_screen.dart';

class TranscriptionScreen extends ConsumerStatefulWidget {
  const TranscriptionScreen({super.key});
  @override
  ConsumerState<TranscriptionScreen> createState() =>
      _TranscriptionScreenState();
}

class _TranscriptionScreenState extends ConsumerState<TranscriptionScreen> {
  CancelToken? _download;
  bool _busy = false;
  double _progress = 0;
  String? _error;
  int _modelRevision = 0;
  @override
  void dispose() {
    _download?.cancel('Closed');
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _progress = 0;
    });
    try {
      await action();
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _modelRevision++;
        });
      }
    }
  }

  Future<void> _update({
    SubtitleGenerationMode? mode,
    String? model,
    String? language,
  }) async {
    try {
      await ref
          .read(transcriptionOptionsProvider.notifier)
          .update(mode: mode, model: model, language: language);
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final options = ref.watch(transcriptionOptionsProvider);
    final store = ref.watch(asrModelStoreProvider);
    ref.watch(transcriptionUpdatesProvider);
    final jobs = ref.watch(transcriptionJobsProvider).value;
    final track = ref.watch(currentTrackProvider).value;
    final audience = ref.watch(audienceProvider);
    final showJob =
        audience.mode == AudienceMode.r18 ||
        (track != null &&
            ContentAccessGate.permits(context, track.age) &&
            ref.read(transcriptionPlaybackProvider).identity(track) ==
                jobs?.state.identity);
    final state = jobs?.state;
    return Scaffold(
      appBar: AppBar(
        title: Text(s.transcriptionTitle),
        actions: const [AudienceModeControl()],
      ),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text(s.transcriptionEnableHint),
          const SizedBox(height: 16),
          DropdownButtonFormField<SubtitleGenerationMode>(
            isExpanded: true,
            initialValue: options.mode,
            key: ValueKey(options.mode),
            decoration: InputDecoration(labelText: s.transcriptionTitle),
            items: [
              DropdownMenuItem(
                value: SubtitleGenerationMode.off,
                child: Text(s.transcriptionOff),
              ),
              DropdownMenuItem(
                value: SubtitleGenerationMode.before,
                child: Text(s.transcriptionBefore),
              ),
              DropdownMenuItem(
                value: SubtitleGenerationMode.whileListening,
                child: Text(s.transcriptionWhile),
              ),
            ],
            onChanged: (value) => _update(mode: value),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: options.model,
            key: ValueKey('model-${options.model}'),
            decoration: InputDecoration(labelText: s.transcriptionModel),
            items: [
              DropdownMenuItem(value: 'tiny', child: Text(s.transcriptionTiny)),
              DropdownMenuItem(value: 'base', child: Text(s.transcriptionBase)),
            ],
            onChanged: _busy || state?.active == true
                ? null
                : (value) => _update(model: value),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: options.language,
            key: ValueKey('language-${options.language}'),
            decoration: InputDecoration(labelText: s.transcriptionLanguage),
            items: [
              DropdownMenuItem(value: 'auto', child: Text(s.transcriptionAuto)),
              DropdownMenuItem(value: 'ja', child: Text(s.sourceJapanese)),
              DropdownMenuItem(value: 'en', child: Text(s.sourceEnglish)),
            ],
            onChanged: (value) => _update(language: value),
          ),
          const SizedBox(height: 20),
          store.when(
            loading: () => const LinearProgressIndicator(),
            error: (error, _) => Text('$error'),
            data: (models) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FutureBuilder<bool>(
                  key: ValueKey('${options.model}-$_modelRevision'),
                  future: models.ready(options.modelSpec),
                  builder: (context, result) => Text(
                    result.data == true
                        ? s.transcriptionModelReady
                        : s.transcriptionNotReady,
                  ),
                ),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: _busy || state?.active == true
                          ? null
                          : () => _run(() async {
                              _download = CancelToken();
                              await models.download(
                                options.modelSpec,
                                _download!,
                                (progress) {
                                  if (mounted) {
                                    setState(() => _progress = progress);
                                  }
                                },
                              );
                            }),
                      icon: const Icon(Icons.download),
                      label: Text(s.transcriptionDownloadModel),
                    ),
                    OutlinedButton(
                      onPressed: _busy || state?.active == true
                          ? null
                          : () => _run(() async {
                              final picked = await FilePicker.pickFiles(
                                    type: FileType.custom,
                                    allowedExtensions: ['bin'],
                                  );
                              if (picked?.files.single.path != null) {
                                await models.importModel(
                                  picked!.files.single.path!,
                                  options.modelSpec,
                                );
                              }
                            }),
                      child: Text(s.transcriptionImportModel),
                    ),
                    TextButton(
                      onPressed: _busy || state?.active == true
                          ? null
                          : () => _run(() => models.delete(options.modelSpec)),
                      child: Text(s.transcriptionDeleteModel),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (_busy) ...[
            const SizedBox(height: 12),
            LinearProgressIndicator(value: _progress > 0 ? _progress : null),
            TextButton(
              onPressed: () => _download?.cancel('Cancelled'),
              child: Text(s.cancel),
            ),
          ],
          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(_error!),
            ),
          const SizedBox(height: 12),
          Text(s.transcriptionStorage),
          TextButton.icon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const GeneratedSubtitleLibraryScreen(),
              ),
            ),
            icon: const Icon(Icons.library_books_outlined),
            label: Text(s.transcriptionGenerated),
          ),
          const SizedBox(height: 24),
          Text(
            s.transcriptionJobs,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          if (track != null &&
              ContentAccessGate.permits(context, track.age)) ...[
            Text(track.title),
            FilledButton.icon(
              onPressed: _busy || state?.active == true
                  ? null
                  : () => _run(() async {
                      await ref
                          .read(transcriptionPlaybackProvider)
                          .generate(track);
                    }),
              icon: const Icon(Icons.subtitles_outlined),
              label: Text(s.transcriptionGenerate),
            ),
          ] else
            Text(s.transcriptionNoTrack),
          if (showJob &&
              state != null &&
              state.phase != TranscriptionPhase.idle) ...[
            const SizedBox(height: 12),
            Text(state.title ?? ''),
            if (state.active)
              LinearProgressIndicator(
                value: state.totalMs != null && state.totalMs! > 0
                    ? (state.completedMs / state.totalMs!).clamp(0, 1)
                    : null,
              ),
            Text(
              Duration(
                milliseconds: state.completedMs,
              ).toString().split('.').first,
            ),
            if (state.live && state.active) Text(s.transcriptionLag),
            if (state.phase == TranscriptionPhase.complete)
              Text(s.transcriptionReady),
            if (state.phase == TranscriptionPhase.noSpeech)
              Text(s.transcriptionNoSpeech),
            if (state.phase == TranscriptionPhase.paused)
              Text(s.transcriptionResume),
            if (state.error != null) Text(state.error!),
            if (state.active)
              TextButton(
                onPressed: ref.read(transcriptionPlaybackProvider).cancel,
                child: Text(s.cancel),
              ),
          ],
        ],
      ),
    );
  }
}

class TranscriptionOverlay extends StatelessWidget {
  const TranscriptionOverlay({
    super.key,
    required this.child,
    required this.onOpen,
  });
  final Widget child;
  final VoidCallback onOpen;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(child: child),
      TranscriptionStatusBanner(onOpen: onOpen),
    ],
  );
}

class TranscriptionStatusBanner extends ConsumerWidget {
  const TranscriptionStatusBanner({super.key, this.onOpen});
  final VoidCallback? onOpen;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(transcriptionPreparationStatusProvider);
    final track = status.track;
    if (track == null || !ContentAccessGate.permits(context, track.age)) {
      return const SizedBox.shrink();
    }
    if (!status.waiting && status.error == null) return const SizedBox.shrink();
    final s = S.of(context);
    return SafeArea(
      top: false,
      child: MaterialBanner(
        leading: const Icon(Icons.subtitles_outlined),
        content: Text(
          status.error ?? '${s.transcriptionProgress}: ${track.title}',
        ),
        actions: [
          TextButton(
            onPressed: ref.read(transcriptionPlaybackProvider).skip,
            child: Text(s.transcriptionSkip),
          ),
          TextButton(
            onPressed:
                onOpen ??
                () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const TranscriptionScreen(),
                  ),
                ),
            child: Text(s.transcriptionTitle),
          ),
        ],
      ),
    );
  }
}
