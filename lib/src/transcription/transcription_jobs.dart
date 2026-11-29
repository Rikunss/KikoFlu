import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'asr_engine.dart';

enum TranscriptionPhase {
  idle,
  preparing,
  running,
  paused,
  failed,
  complete,
  noSpeech,
}

class TranscriptionState {
  const TranscriptionState({
    this.identity,
    this.title,
    this.phase = TranscriptionPhase.idle,
    this.completedMs = 0,
    this.totalMs,
    this.output,
    this.error,
    this.live = false,
  });
  final String? identity, title, output, error;
  final TranscriptionPhase phase;
  final int completedMs;
  final int? totalMs;
  final bool live;
  bool get active =>
      phase == TranscriptionPhase.preparing ||
      phase == TranscriptionPhase.running;
}

class TranscriptionJobs {
  TranscriptionJobs(this.directory, this.engine);
  final Directory directory;
  final AsrEngine engine;
  final _updates = StreamController<void>.broadcast(sync: true);
  Stream<void> get updates => _updates.stream;
  TranscriptionState state = const TranscriptionState();
  Future<void> _tail = Future.value();
  int _revision = 0;
  void _publish(TranscriptionState next) {
    state = next;
    if (!_updates.isClosed) _updates.add(null);
  }

  void cancel() {
    _revision++;
    engine.cancel();
  }

  void _check(int revision) {
    if (revision != _revision) throw StateError('Generation paused');
  }

  static String srt(List<AsrSegment> lines) {
    String timestamp(int milliseconds) {
      final time = Duration(milliseconds: milliseconds.clamp(0, 0x7fffffff));
      String pad(int n, int width) => n.toString().padLeft(width, '0');
      return '${pad(time.inHours, 2)}:${pad(time.inMinutes % 60, 2)}:${pad(time.inSeconds % 60, 2)},${pad(time.inMilliseconds % 1000, 3)}';
    }

    return [
      for (var index = 0; index < lines.length; index++)
        '${index + 1}\n${timestamp(lines[index].startMs)} --> ${timestamp(lines[index].endMs)}\n${lines[index].text.replaceAll(RegExp(r"\s+"), " ").replaceAll("-->", "→").trim()}\n',
    ].join('\n');
  }

  Future<String> generate({
    required String identity,
    required String inputPath,
    required String modelPath,
    required String modelId,
    required String language,
    String? title,
    int? totalMs,
    bool live = false,
    Future<void> Function(String path)? onPartial,
  }) {
    final revision = ++_revision;
    engine.cancel();
    final result = _tail
        .catchError((Object _) {})
        .then(
          (_) => _run(
            revision,
            identity: identity,
            inputPath: inputPath,
            modelPath: modelPath,
            modelId: modelId,
            language: language,
            title: title,
            totalMs: totalMs,
            live: live,
            onPartial: onPartial,
          ),
        );
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return result;
  }

  Future<String> _run(
    int revision, {
    required String identity,
    required String inputPath,
    required String modelPath,
    required String modelId,
    required String language,
    String? title,
    int? totalMs,
    required bool live,
    Future<void> Function(String path)? onPartial,
  }) async {
    _check(revision);
    _publish(
      TranscriptionState(
        identity: identity,
        title: title,
        phase: TranscriptionPhase.preparing,
        live: live,
        totalMs: totalMs,
      ),
    );
    var offset = 0;
    String? outputPath;
    try {
      final digest = (await sha256.bind(File(inputPath).openRead()).first)
          .toString();
      _check(revision);
      final key = sha256
          .convert(
            utf8.encode(
              jsonEncode([
                identity,
                digest,
                modelId,
                language,
                'whisper-1.8.3-v1',
              ]),
            ),
          )
          .toString();
      final jobDir = Directory(p.join(directory.path, 'jobs', key));
      await jobDir.create(recursive: true);
      final checkpoint = File(p.join(jobDir.path, 'checkpoint.json'));
      final output = File(p.join(jobDir.path, 'subtitles.srt'));
      outputPath = output.path;
      final lines = <AsrSegment>[];
      if (await checkpoint.exists()) {
        final saved =
            jsonDecode(await checkpoint.readAsString()) as Map<String, dynamic>;
        if (saved['identity'] != identity || saved['digest'] != digest) {
          throw const FormatException('Subtitle checkpoint identity mismatch');
        }
        offset = saved['offset'] as int;
        lines.addAll(
          (saved['lines'] as List).map(
            (line) =>
                AsrSegment.fromJson(Map<String, dynamic>.from(line as Map)),
          ),
        );
        if (saved['complete'] == true && await output.exists()) {
          _publish(
            TranscriptionState(
              identity: identity,
              title: title,
              phase: lines.isEmpty
                  ? TranscriptionPhase.noSpeech
                  : TranscriptionPhase.complete,
              completedMs: offset,
              totalMs: totalMs,
              output: output.path,
              live: live,
            ),
          );
          return output.path;
        }
      }
      engine.resetCancellation();
      var complete = false;
      while (!complete) {
        _check(revision);
        final decoded = await engine.decode(
          inputPath,
          p.join(jobDir.path, 'chunk.pcm'),
          Duration(milliseconds: offset),
          const Duration(seconds: 30),
        );
        _check(revision);
        // Resampling may floor one or two PCM samples. Treat intervals within
        // 2 ms of the requested 30 seconds as full, and keep nominal boundaries.
        final fullChunk = decoded.duration.inMicroseconds >= 29998000;
        if (decoded.duration > Duration.zero) {
          final partial = await engine.transcribe(
            modelPath,
            decoded.path,
            language,
          );
          _check(revision);
          for (final line in partial) {
            final end = line.endMs.clamp(0, decoded.duration.inMilliseconds);
            final start = line.startMs.clamp(0, end);
            if (end > start && line.text.trim().isNotEmpty) {
              lines.add(AsrSegment(offset + start, offset + end, line.text));
            }
          }
          offset += fullChunk ? 30000 : decoded.duration.inMilliseconds;
        }
        complete = !fullChunk;
        final outputTemp = File('${output.path}.tmp');
        await outputTemp.writeAsString(srt(lines), flush: true);
        await outputTemp.rename(output.path);
        final temp = File('${checkpoint.path}.tmp');
        await temp.writeAsString(
          jsonEncode({
            'identity': identity,
            'digest': digest,
            'offset': offset,
            'complete': complete,
            'lines': lines.map((l) => l.toJson()).toList(),
          }),
          flush: true,
        );
        await temp.rename(checkpoint.path);
        _check(revision);
        _publish(
          TranscriptionState(
            identity: identity,
            title: title,
            phase: TranscriptionPhase.running,
            completedMs: offset,
            totalMs: totalMs,
            output: output.path,
            live: live,
          ),
        );
        _check(revision);
        if (onPartial != null) await onPartial(output.path);
      }
      _check(revision);
      _publish(
        TranscriptionState(
          identity: identity,
          title: title,
          phase: lines.isEmpty
              ? TranscriptionPhase.noSpeech
              : TranscriptionPhase.complete,
          completedMs: offset,
          totalMs: totalMs,
          output: output.path,
          live: live,
        ),
      );
      return output.path;
    } catch (error) {
      if (revision == _revision || state.identity == identity) {
        _publish(
          TranscriptionState(
            identity: identity,
            title: title,
            completedMs: offset,
            phase: revision == _revision
                ? TranscriptionPhase.failed
                : TranscriptionPhase.paused,
            totalMs: totalMs,
            output: outputPath,
            error: revision == _revision ? '$error' : null,
            live: live,
          ),
        );
      }
      rethrow;
    } finally {
      try {
        await engine.release();
      } catch (_) {
        /* Preserve the original error if the engine was unavailable. */
      }
    }
  }

  Future<void> dispose() async {
    cancel();
    await _tail;
    await _updates.close();
  }
}
