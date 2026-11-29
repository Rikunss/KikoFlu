import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import '../models/audio_track.dart';
import '../providers/audience_provider.dart';
import '../providers/audio_provider.dart';
import '../providers/auth_provider.dart';
import '../providers/lyric_provider.dart';
import '../services/audience_policy.dart';
import '../services/cache_service.dart';
import '../services/storage_service.dart';
import '../sources/source_models.dart';
import '../sources/source_download.dart';
import '../sources/source_providers.dart';
import '../utils/local_file_url.dart';
import 'transcription_jobs.dart';
import 'transcription_provider.dart';

class _Request {
  const _Request(
    this.track,
    this.identity,
    this.account,
    this.options,
    this.revision,
  );
  final AudioTrack track;
  final String identity, account;
  final TranscriptionOptions options;
  final int revision;
}

class TranscriptionPlaybackCoordinator {
  TranscriptionPlaybackCoordinator(this.ref);
  final Ref ref;
  int _revision = 0;
  bool _disposed = false;
  Completer<bool>? _skip;
  AudioTrack? _requested;
  TranscriptionJobs? _jobs;
  SourceDownloader? _inputDownloader;
  String? _inputKey, _skipOnceFor;
  String? preparationError;

  String get accountContext {
    final auth = ref.read(authProvider);
    return '${auth.host ?? "local"}/account/${auth.currentUser?.id ?? auth.currentUser?.name ?? "guest"}';
  }

  String identity(AudioTrack track) =>
      track.sourceKey ??
      SourceIdentity(
        'kikoeru',
        accountContext,
        '${track.workId ?? "audio"}/${track.hash ?? track.id}',
      ).key;
  bool _permitted(AudioTrack track) {
    if (_disposed) return false;
    final audience = ref.read(audienceProvider);
    return audience.ready &&
        !audience.switching &&
        AudiencePolicy.allows(track.age, audience.mode);
  }

  bool _active(_Request request) =>
      !_disposed &&
      request.revision == _revision &&
      request.account == accountContext &&
      _permitted(request.track);
  void _check(_Request request) {
    if (!_active(request)) throw StateError('Generation paused');
  }

  void _status(TranscriptionPreparationStatus value) {
    if (!_disposed) {
      ref.read(transcriptionPreparationStatusProvider.notifier).state = value;
    }
  }

  Future<File> _binding(_Request request) async {
    final key = sha256
        .convert(
          utf8.encode(
            jsonEncode([
              request.identity,
              request.track.audioVersion ??
                  request.track.hash ??
                  Uri.parse(request.track.url).replace(query: '').toString(),
              request.options.model,
              request.options.language,
            ]),
          ),
        )
        .toString();
    return File(
      p.join(
        (await ref.read(transcriptionDirectoryProvider.future)).path,
        'binding-$key.json',
      ),
    );
  }

  Future<String?> cachedSubtitle(AudioTrack track) async {
    final account = accountContext, id = identity(track);
    await ref.read(transcriptionOptionsProvider.notifier).loaded;
    if (!_permitted(track) || account != accountContext) return null;
    return _cached(
      _Request(
        track,
        id,
        account,
        ref.read(transcriptionOptionsProvider),
        _revision,
      ),
    );
  }

  Future<String?> _cached(_Request request) async {
    try {
      final binding = await _binding(request);
      if (!_active(request) || !await binding.exists()) return null;
      final record = jsonDecode(await binding.readAsString()) as Map;
      final root = await ref.read(transcriptionDirectoryProvider.future);
      final output = record['output'] as String,
          input = File(record['input'] as String);
      if (!p.isWithin(root.path, output) ||
          !await File(output).exists() ||
          !await input.exists()) {
        return null;
      }
      final stat = await input.stat();
      if (record['size'] != stat.size ||
          record['modified'] != stat.modified.millisecondsSinceEpoch) {
        return null;
      }
      return record['complete'] == true && _active(request) ? output : null;
    } catch (_) {
      return null;
    }
  }

  void cancel() {
    _revision++;
    _requested = null;
    _skipOnceFor = null;
    _jobs?.cancel();
    if (_inputKey != null) _inputDownloader?.pause(_inputKey!);
    final waiting = _skip;
    _skip = null;
    if (waiting != null && !waiting.isCompleted) waiting.complete(false);
    _status(const TranscriptionPreparationStatus());
  }

  void dispose() {
    _disposed = true;
    cancel();
  }

  void accountChanged() {
    cancel();
    if (!_disposed) {
      unawaited(
        ref.read(audioPlayerServiceProvider).pause().catchError((Object _) {}),
      );
    }
  }

  void trackChanged(AudioTrack? track) {
    if (_requested != null &&
        (_requested!.id != track?.id || _requested!.url != track?.url)) {
      cancel();
    }
  }

  Future<void> skip() async {
    final requested = _requested;
    _revision++;
    _jobs?.cancel();
    if (_inputKey != null) _inputDownloader?.pause(_inputKey!);
    final waiting = _skip;
    _skip = null;
    if (waiting != null && !waiting.isCompleted) waiting.complete(true);
    _status(const TranscriptionPreparationStatus());
    if (waiting == null && requested != null && _permitted(requested)) {
      _skipOnceFor = requested.id;
      await ref.read(audioPlayerServiceProvider).play();
    }
  }

  Future<bool> beforePlayback(AudioTrack track) async {
    final account = accountContext, id = identity(track);
    await ref.read(transcriptionOptionsProvider.notifier).loaded;
    if (!_permitted(track) || account != accountContext) return false;
    if (_skipOnceFor == track.id) {
      _skipOnceFor = null;
      return true;
    }
    final options = ref.read(transcriptionOptionsProvider);
    if (options.mode == SubtitleGenerationMode.off) return true;
    cancel();
    _requested = track;
    preparationError = null;
    final request = _Request(track, id, account, options, _revision);
    final before = options.mode == SubtitleGenerationMode.before;
    _status(TranscriptionPreparationStatus(track: track, waiting: before));
    if (before) _skip = Completer<bool>();
    final waiting = _skip;
    final operation = _prepare(request, live: !before)
        .then((_) => true)
        .catchError((Object error) {
          if (_active(request)) {
            preparationError = '$error';
            _status(
              TranscriptionPreparationStatus(track: track, error: '$error'),
            );
          }
          return false;
        });
    if (!before) {
      unawaited(operation);
      return true;
    }
    final allow = await Future.any([operation, waiting!.future]);
    if (identical(_skip, waiting)) _skip = null;
    if (_active(request) && allow) {
      _status(const TranscriptionPreparationStatus());
    }
    // Explicit skip invalidates inference but can still permit this playback;
    // the player independently checks its selected track and pause generation.
    return allow && _permitted(track) && account == accountContext;
  }

  Future<void> _prepare(_Request request, {required bool live}) async {
    final track = request.track;
    // Same file list Edge's own lyric loading uses for the playing work.
    final files = ref.read(fileListControllerProvider).files;
    _check(request);
    await ref
        .read(lyricControllerProvider.notifier)
        .loadLyricForTrack(track, files);
    _check(request);
    if (ref.read(lyricControllerProvider).lyrics.isNotEmpty) return;
    final cached = await _cached(request);
    _check(request);
    if (cached != null) {
      await ref
          .read(lyricControllerProvider.notifier)
          .loadLyricFromLocalFile(cached);
      return;
    }
    await _generate(request, live: live);
  }

  Future<String> generate(AudioTrack track, {bool live = false}) async {
    final account = accountContext, id = identity(track);
    cancel();
    _requested = track;
    final revision = _revision;
    await ref.read(transcriptionOptionsProvider.notifier).loaded;
    final request = _Request(
      track,
      id,
      account,
      ref.read(transcriptionOptionsProvider),
      revision,
    );
    _check(request);
    return _generate(request, live: live);
  }

  Future<String> _generate(_Request request, {required bool live}) async {
    _check(request);
    final track = request.track, options = request.options;
    final models = await ref.read(asrModelStoreProvider.future);
    _check(request);
    if (!await models.ready(options.modelSpec)) {
      throw StateError(
        'Download or import a verified Whisper model in Local subtitles',
      );
    }
    _check(request);
    final jobs = await ref.read(transcriptionJobsProvider.future);
    _check(request);
    _jobs = jobs;
    String? local = LocalFileUrl.pathFromUrl(track.url);
    if (local == null && track.hash != null) {
      local = await CacheService.getCachedAudioFile(track.hash!);
    }
    _check(request);
    if (local == null) {
      final downloader = await ref.read(sourceDownloaderProvider.future);
      _check(request);
      _inputDownloader = downloader;
      _inputKey = request.identity;
      final headers = {...track.requestHeaders};
      if (track.sourceKey == null) {
        final host = ref.read(authProvider).host ?? '';
        final server = Uri.tryParse(
          host.startsWith('http') ? host : 'https://$host',
        );
        if (Uri.tryParse(track.url)?.host == server?.host) {
          headers.addAll(StorageService.serverCookieHeaders);
        }
      }
      local = await downloader.download(
        SourceTrack(
          identity: SourceIdentity.fromKey(request.identity),
          title: track.title,
          url: track.url,
          age: track.age,
          headers: headers,
          version: track.audioVersion ?? track.hash,
        ),
      );
      if (_active(request)) _inputKey = null;
    }
    _check(request);
    final input = await ref.read(audioMaterializerProvider)(local);
    _check(request);
    Future<void> publish(String path) async {
      if (!_active(request)) return;
      final current = ref.read(audioPlayerServiceProvider).currentTrack;
      if (current?.id == track.id && current?.url == track.url) {
        await ref
            .read(lyricControllerProvider.notifier)
            .loadLyricFromLocalFile(path);
      }
    }

    final output = await jobs.generate(
      identity: request.identity,
      inputPath: input,
      modelPath: models.file(options.modelSpec).path,
      modelId: options.modelSpec.checksum,
      language: options.language,
      title: track.title,
      totalMs: track.duration?.inMilliseconds,
      live: live,
      onPartial: live ? publish : null,
    );
    _check(request);
    final stat = await File(input).stat();
    final binding = await _binding(request);
    _check(request);
    final temp = File('${binding.path}.tmp');
    await temp.writeAsString(
      jsonEncode({
        'identity': request.identity,
        'title': track.title,
        'age': track.age,
        'version':
            track.audioVersion ??
            track.hash ??
            Uri.parse(track.url).replace(query: '').toString(),
        'input': input,
        'size': stat.size,
        'modified': stat.modified.millisecondsSinceEpoch,
        'output': output,
        'complete': true,
      }),
      flush: true,
    );
    _check(request);
    await temp.rename(binding.path);
    _check(request);
    ref.read(generatedSubtitleRevisionProvider.notifier).state++;
    await publish(output);
    return output;
  }
}
