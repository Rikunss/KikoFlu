import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;
import '../models/audience_mode.dart';
import '../services/audience_policy.dart';
import 'source_connector.dart';
import 'source_library.dart';
import 'source_models.dart';

extension _CancellationCheck on CancelToken {
  void throwIfCancellationRequested() {
    if (isCancelled) throw cancelError!;
  }
}

Map<String, String> sourceHeadersForRedirect(
  Uri initial,
  Uri destination,
  Map<String, String> headers,
) {
  if (initial.origin == destination.origin) return Map.of(headers);
  const publicHeaders = {
    'referer',
    'origin',
    'user-agent',
    'accept',
    'range',
    'if-range',
  };
  return {
    for (final entry in headers.entries)
      if (publicHeaders.contains(entry.key.toLowerCase()))
        entry.key: entry.value,
  };
}

class HlsSegment {
  const HlsSegment(this.url, this.fileName, {this.duration});
  final Uri url;
  final String fileName;
  /// Seconds from the preceding `#EXTINF` tag, when the playlist has one.
  final double? duration;
}

class HlsManifest {
  const HlsManifest(this.segments, this.localText);
  final List<HlsSegment> segments;
  final String localText;
  double get totalDuration =>
      segments.fold(0, (total, segment) => total + (segment.duration ?? 0));
  static Uri? bestVariant(String text, Uri base) {
    final lines = const LineSplitter().convert(text);
    final variants = <(int, Uri)>[];
    for (var index = 0; index < lines.length; index++) {
      final line = lines[index].trim();
      if (line.startsWith('#EXT-X-MEDIA:') && line.contains('TYPE=AUDIO')) {
        final uri = RegExp(r'URI="([^"]+)"').firstMatch(line)?.group(1);
        if (uri != null) return base.resolve(uri);
      }
      if (!line.startsWith('#EXT-X-STREAM-INF:')) continue;
      final bandwidth =
          int.tryParse(
            RegExp(r'(?:^|[:,])BANDWIDTH=(\d+)').firstMatch(line)?.group(1) ??
                '',
          ) ??
          0;
      for (var next = index + 1; next < lines.length; next++) {
        if (lines[next].trim().isEmpty || lines[next].startsWith('#')) continue;
        variants.add((bandwidth, base.resolve(lines[next].trim())));
        break;
      }
    }
    variants.sort((a, b) => b.$1.compareTo(a.$1));
    return variants.firstOrNull?.$2;
  }

  static HlsManifest media(String text, Uri base) {
    if (!text.trimLeft().startsWith('#EXTM3U') ||
        !text.contains('#EXT-X-ENDLIST')) {
      throw const SourceException(
        'Only finite HLS recordings can be downloaded',
      );
    }
    if (RegExp(r'#EXT-X-KEY:(?!METHOD=NONE)').hasMatch(text) ||
        text.contains('#EXT-X-SESSION-KEY:')) {
      throw const SourceException('Encrypted HLS downloads are unsupported');
    }
    if (text.contains('#EXT-X-BYTERANGE') || text.contains('BYTERANGE=')) {
      throw const SourceException('HLS byte-range downloads are unsupported');
    }
    final segments = <HlsSegment>[];
    final output = <String>[];
    double? pendingDuration;
    Uri resolve(String raw) {
      final uri = base.resolve(raw);
      if (uri.scheme != 'https' || uri.userInfo.isNotEmpty) {
        throw const SourceException('Unsupported media URL');
      }
      return uri;
    }

    for (final raw in const LineSplitter().convert(text)) {
      final line = raw.trim();
      if (line.startsWith('#EXTINF:')) {
        pendingDuration = double.tryParse(
          line.substring('#EXTINF:'.length).split(',').first.trim(),
        );
      }
      if (line.startsWith('#EXT-X-MAP:')) {
        final match = RegExp(r'URI="([^"]+)"').firstMatch(line);
        if (match == null) {
          throw const SourceException('Invalid HLS initialization segment');
        }
        final name = 'init${segments.length}.mp4';
        segments.add(HlsSegment(resolve(match.group(1)!), name));
        output.add(line.replaceRange(match.start, match.end, 'URI="$name"'));
      } else if (line.isNotEmpty && !line.startsWith('#')) {
        final uri = resolve(line);
        final ext = uri.path.endsWith('.m4s')
            ? '.m4s'
            : uri.path.endsWith('.aac')
            ? '.aac'
            : '.ts';
        final name = 'segment${segments.length.toString().padLeft(5, '0')}$ext';
        segments.add(HlsSegment(uri, name, duration: pendingDuration));
        pendingDuration = null;
        output.add(name);
      } else {
        output.add(line);
      }
    }
    if (segments.isEmpty) throw const SourceException('Empty HLS recording');
    return HlsManifest(segments, '${output.join('\n')}\n');
  }
}

enum SourceDownloadPhase { downloading, paused, failed, complete }

class SourceDownloadState {
  const SourceDownloadState(
    this.track,
    this.phase, {
    this.progress = 0,
    this.error,
  });
  final SourceTrack track;
  final SourceDownloadPhase phase;
  final double progress;
  final String? error;
}

class SourceDownloader {
  SourceDownloader(this.library, {Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 20),
              receiveTimeout: const Duration(seconds: 60),
            ),
          );
  final SourceLibrary library;
  final Dio _dio;
  final states = <String, SourceDownloadState>{};
  final _updates = StreamController<void>.broadcast();
  final _tokens = <String, CancelToken>{};
  final _pending = <String, Future<String>>{};
  final _lastNotifyProgress = <String, double>{};
  final _lastNotifyTime = <String, DateTime>{};
  static const Duration _notifyInterval = Duration(milliseconds: 200);
  static const double _notifyProgressStep = 0.01;
  Future<Response<T>> _get<T>(
    Uri original,
    Map<String, String> headers,
    CancelToken token,
    ResponseType type, {
    Uri? credentialOrigin,
  }) async {
    var uri = original;
    for (var redirects = 0; redirects < 6; redirects++) {
      if (uri.scheme != 'https' || uri.userInfo.isNotEmpty) {
        throw const SourceException('Unsupported media URL');
      }
      final result = await _dio.get<T>(
        uri.toString(),
        options: Options(
          responseType: type,
          followRedirects: false,
          validateStatus: (status) =>
              status != null && status >= 200 && status < 400,
          headers: sourceHeadersForRedirect(
            credentialOrigin ?? original,
            uri,
            headers,
          ),
        ),
        cancelToken: token,
      );
      if (result.statusCode! < 300) return result;
      final location = result.headers.value('location');
      if (result.data is ResponseBody) {
        await (result.data as ResponseBody).stream.drain<void>();
      }
      if (location == null) {
        throw const SourceException('Source redirect has no destination');
      }
      uri = uri.resolve(location);
    }
    throw const SourceException('Too many source redirects');
  }

  AudienceMode _mode = AudienceMode.general;
  bool _ready = false;
  Stream<void> get updates => _updates.stream;
  void applyAudience(AudienceMode mode, bool ready) {
    _mode = mode;
    _ready = ready;
    for (final entry in _tokens.entries.toList()) {
      if (!_allowed(states[entry.key]!.track)) {
        entry.value.cancel('Audience changed');
      }
    }
  }

  bool _allowed(SourceTrack track) =>
      _ready && AudiencePolicy.allows(track.age, _mode);
  void pause(String key) => _tokens[key]?.cancel('Paused');
  void _notify(
    SourceTrack track,
    SourceDownloadPhase phase, {
    double progress = 0,
    String? error,
  }) {
    final key = track.identity.key;
    final previous = states[key];
    states[key] = SourceDownloadState(
      track,
      phase,
      progress: progress,
      error: error,
    );

    // Network chunks arrive far faster than a frame. Updating the state map
    // stays cheap, but notifying listeners on every chunk forces every
    // watching screen to rebuild hundreds of times per download.
    final now = DateTime.now();
    final lastProgress = _lastNotifyProgress[key];
    final lastTime = _lastNotifyTime[key];
    final progressOnly =
        phase == SourceDownloadPhase.downloading && error == null;
    final changedEnough =
        lastProgress == null ||
        (progress - lastProgress).abs() >= _notifyProgressStep;
    final elapsed = lastTime == null || now.difference(lastTime) >= _notifyInterval;
    final phaseChanged = previous?.phase != phase;
    if (!progressOnly || phaseChanged || changedEnough || elapsed) {
      _lastNotifyProgress[key] = progress;
      _lastNotifyTime[key] = now;
      if (!_updates.isClosed) _updates.add(null);
    }
  }

  Future<String> download(SourceTrack track) {
    final key = track.identity.key;
    if (!_allowed(track)) {
      return Future.error(
        const SourceException(
          'Recording unavailable in the current audience mode',
        ),
      );
    }
    return _pending.putIfAbsent(key, () {
      final future = _download(track);
      unawaited(
        future.then<void>(
          (_) {
            _pending.remove(key);
          },
          onError: (Object _, StackTrace __) {
            _pending.remove(key);
          },
        ),
      );
      return future;
    });
  }

  Future<String> _download(SourceTrack track) async {
    if (!track.downloadable) {
      throw const SourceException('This source does not support downloads');
    }
    final token = CancelToken();
    _tokens[track.identity.key] = token;
    _notify(track, SourceDownloadPhase.downloading);
    try {
      final existing = await library.localPath(track);
      if (existing != null) {
        _notify(track, SourceDownloadPhase.complete, progress: 1);
        return existing;
      }
      final directory = library.trackDirectory(track);
      await directory.create(recursive: true);
      String path;
      if (track.isHls) {
        path = await _hls(track, directory, token);
      } else {
        final ext = p.extension(Uri.parse(track.url).path).toLowerCase();
        path = p.join(
          directory.path,
          'audio${RegExp(r"^\.[a-z0-9]{1,5}$").hasMatch(ext) ? ext : ".audio"}',
        );
        await _file(
          Uri.parse(track.url),
          File(path),
          track,
          token,
          onProgress: (value) =>
              _notify(track, SourceDownloadPhase.downloading, progress: value),
        );
      }
      token.throwIfCancellationRequested();
      if (!_allowed(track)) throw const SourceException('Audience changed');
      await library.saveDownload(track, path);
      _notify(track, SourceDownloadPhase.complete, progress: 1);
      return path;
    } catch (e) {
      final paused =
          (e is DioException && CancelToken.isCancel(e)) || token.isCancelled;
      _notify(
        track,
        paused ? SourceDownloadPhase.paused : SourceDownloadPhase.failed,
        error: paused ? null : e.toString(),
      );
      rethrow;
    } finally {
      _tokens.remove(track.identity.key);
    }
  }

  Future<String> _hls(
    SourceTrack track,
    Directory directory,
    CancelToken token,
  ) async {
    var uri = Uri.parse(track.url);
    String text = '';
    for (var depth = 0; depth < 4; depth++) {
      final response = await _get<String>(
        uri,
        track.headers,
        token,
        ResponseType.plain,
        credentialOrigin: Uri.parse(track.url),
      );
      text = response.data ?? '';
      uri = response.realUri;
      final variant = HlsManifest.bestVariant(text, uri);
      if (variant == null) break;
      uri = variant;
    }
    final manifest = HlsManifest.media(text, uri);
    final digest = sha256.convert(utf8.encode(text)).toString();
    final fingerprint = File(p.join(directory.path, 'manifest.sha256'));
    if (await fingerprint.exists() &&
        await fingerprint.readAsString() != digest) {
      throw const SourceException(
        'The audio version changed; its previous partial download was preserved',
      );
    }
    await fingerprint.writeAsString(digest, flush: true);
    for (var index = 0; index < manifest.segments.length; index++) {
      token.throwIfCancellationRequested();
      if (!_allowed(track)) throw const SourceException('Audience changed');
      final segment = manifest.segments[index];
      final file = File(p.join(directory.path, segment.fileName));
      if (!await file.exists() || await file.length() == 0) {
        await _file(segment.url, file, track, token);
      }
      _notify(
        track,
        SourceDownloadPhase.downloading,
        progress: (index + 1) / manifest.segments.length,
      );
    }
    final playlist = File(p.join(directory.path, 'index.m3u8'));
    await playlist.writeAsString(manifest.localText, flush: true);
    return playlist.path;
  }

  Future<void> _file(
    Uri uri,
    File destination,
    SourceTrack track,
    CancelToken token, {
    void Function(double)? onProgress,
  }) async {
    if (uri.scheme != 'https' || uri.userInfo.isNotEmpty) {
      throw const SourceException('Unsupported audio URL');
    }
    final part = File('${destination.path}.part');
    final metadata = File('${destination.path}.etag');
    final etag = await metadata.exists() ? await metadata.readAsString() : null;
    final offset = etag != null && await part.exists()
        ? await part.length()
        : 0;
    final response = await _get<ResponseBody>(
      uri,
      {
        ...track.headers,
        if (offset > 0) 'Range': 'bytes=$offset-',
        if (offset > 0) 'If-Range': etag!,
      },
      token,
      ResponseType.stream,
      credentialOrigin: Uri.parse(track.url),
    );
    final append = offset > 0 && response.statusCode == 206;
    if (append &&
        !((response.headers.value('content-range') ?? '').startsWith(
          'bytes $offset-',
        ))) {
      throw const SourceException(
        'The source returned an invalid resume range',
      );
    }
    final newEtag = response.headers.value('etag');
    if (newEtag != null) await metadata.writeAsString(newEtag, flush: true);
    final total =
        int.tryParse(response.headers.value('content-length') ?? '') ?? 0;
    var received = 0;
    final sink = part.openWrite(
      mode: append ? FileMode.append : FileMode.write,
    );
    try {
      await for (final bytes in response.data!.stream) {
        token.throwIfCancellationRequested();
        sink.add(bytes);
        received += bytes.length;
        if (total > 0) onProgress?.call(received / total);
      }
      await sink.flush();
    } finally {
      await sink.close();
    }
    token.throwIfCancellationRequested();
    if (received == 0 || (total > 0 && received != total)) {
      throw const SourceException('Incomplete audio download');
    }
    await part.rename(destination.path);
  }

  Future<void> dispose() async {
    for (final token in _tokens.values.toList()) {
      token.cancel('Closed');
    }
    await _updates.close();
  }
}
