import 'dart:async';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoeru_flutter/src/transcription/asr_engine.dart';
import 'package:kikoeru_flutter/src/transcription/asr_models.dart';
import 'package:kikoeru_flutter/src/transcription/transcription_jobs.dart';
import 'package:kikoeru_flutter/src/transcription/audio_input.dart';

class FakeEngine implements AsrEngine {
  int decodes = 0;
  bool cancelled = false;
  final List<int> offsets = [];
  Completer<void>? barrier;
  @override
  void cancel() {
    cancelled = true;
    barrier?.complete();
    barrier = null;
  }

  @override
  void resetCancellation() {
    cancelled = false;
  }

  @override
  Future<void> release() async {}
  @override
  Future<DecodedChunk> decode(
    String input,
    String output,
    Duration offset,
    Duration length,
  ) async {
    offsets.add(offset.inSeconds);
    decodes++;
    if (barrier != null) await barrier!.future;
    if (cancelled) throw StateError('Cancelled');
    return DecodedChunk(
      output,
      offset.inSeconds >= 60 ? Duration.zero : const Duration(seconds: 30),
    );
  }

  @override
  Future<List<AsrSegment>> transcribe(
    String model,
    String pcm,
    String language,
  ) async => [const AsrSegment(500, 1500, 'Rain is falling.')];
}

class NearFullEngine extends FakeEngine {
  @override
  Future<DecodedChunk> decode(
    String input,
    String output,
    Duration offset,
    Duration length,
  ) async {
    offsets.add(offset.inSeconds);
    return DecodedChunk(
      output,
      offset == Duration.zero
          ? const Duration(microseconds: 29999937)
          : const Duration(seconds: 5),
    );
  }
}

void main() {
  late Directory directory;
  late File audio;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('kiko-asr-test-');
    audio = await File('${directory.path}/audio.wav').writeAsBytes([1, 2, 3]);
  });
  tearDown(() async => directory.delete(recursive: true));
  test(
    'concurrent HLS preparation reuses one materialized input safely',
    () async {
      final segment = await File(
        '${directory.path}/segment.ts',
      ).writeAsBytes(List.generate(2 * 1024 * 1024, (index) => index % 255));
      final playlist = await File(
        '${directory.path}/index.m3u8',
      ).writeAsString('#EXTM3U\n#EXTINF:1,\nsegment.ts\n#EXT-X-ENDLIST');
      final paths = await Future.wait([
        materializeAudio(playlist.path),
        materializeAudio(playlist.path),
      ]);
      expect(paths.toSet().length, 1);
      expect(
        await File(paths.first).readAsBytes(),
        await segment.readAsBytes(),
      );
    },
  );
  test(
    'near-full resampled chunks continue at the nominal next boundary',
    () async {
      final engine = NearFullEngine();
      final jobs = TranscriptionJobs(directory, engine);
      final output = await jobs.generate(
        identity: 'a',
        inputPath: audio.path,
        modelPath: '/model',
        modelId: 'tiny',
        language: 'en',
      );
      expect(engine.offsets, [0, 30]);
      expect(await File(output).readAsString(), contains('00:00:30,500'));
      expect(jobs.state.completedMs, 35000);
    },
  );
  test(
    'model import verifies pinned checksum and never marks corrupt bytes ready',
    () async {
      final model = AsrModelStore(directory);
      await expectLater(
        model.importModel(audio.path, WhisperModelSpec.tiny),
        throwsA(isA<Exception>()),
      );
      expect(await model.ready(WhisperModelSpec.tiny), isFalse);
      expect(await audio.exists(), isTrue);
    },
  );
  test(
    'chunk timestamps become absolute and completed results are reused',
    () async {
      final engine = FakeEngine();
      final jobs = TranscriptionJobs(directory, engine);
      final result = await jobs.generate(
        identity: 'source:a',
        inputPath: audio.path,
        modelPath: '/model',
        modelId: 'tiny',
        language: 'en',
      );
      final text = await File(result).readAsString();
      expect(text, contains('00:00:00,500 --> 00:00:01,500'));
      expect(text, contains('00:00:30,500 --> 00:00:31,500'));
      expect(engine.offsets, [0, 30, 60]);
      await jobs.generate(
        identity: 'source:a',
        inputPath: audio.path,
        modelPath: '/model',
        modelId: 'tiny',
        language: 'en',
      );
      expect(engine.decodes, 3);
      expect(jobs.state.phase, TranscriptionPhase.complete);
    },
  );
  test(
    'cancellation preserves checkpoints and resume starts at the next chunk',
    () async {
      final engine = FakeEngine();
      final jobs = TranscriptionJobs(directory, engine);
      final subscription = jobs.updates.listen((_) {
        if (jobs.state.completedMs == 30000) jobs.cancel();
      });
      await expectLater(
        jobs.generate(
          identity: 'source:a',
          inputPath: audio.path,
          modelPath: '/model',
          modelId: 'tiny',
          language: 'en',
        ),
        throwsStateError,
      );
      await subscription.cancel();
      expect(jobs.state.phase, TranscriptionPhase.paused);
      engine.offsets.clear();
      await jobs.generate(
        identity: 'source:a',
        inputPath: audio.path,
        modelPath: '/model',
        modelId: 'tiny',
        language: 'en',
      );
      expect(engine.offsets.first, 30);
    },
  );
  test(
    'changed audio bytes and source identities do not share cached subtitles',
    () async {
      final engine = FakeEngine();
      final jobs = TranscriptionJobs(directory, engine);
      final first = await jobs.generate(
        identity: 'source:a',
        inputPath: audio.path,
        modelPath: '/model',
        modelId: 'tiny',
        language: 'en',
      );
      await audio.writeAsBytes([4, 5, 6]);
      final changed = await jobs.generate(
        identity: 'source:a',
        inputPath: audio.path,
        modelPath: '/model',
        modelId: 'tiny',
        language: 'en',
      );
      final other = await jobs.generate(
        identity: 'source:b',
        inputPath: audio.path,
        modelPath: '/model',
        modelId: 'tiny',
        language: 'en',
      );
      expect({first, changed, other}.length, 3);
    },
  );
  test('SRT sanitizes cue delimiters and does not fabricate silence', () {
    expect(TranscriptionJobs.srt(const []), isEmpty);
    expect(
      TranscriptionJobs.srt([const AsrSegment(0, 1000, 'line\n\n1 --> 2')]),
      contains('line 1 → 2'),
    );
  });
}
