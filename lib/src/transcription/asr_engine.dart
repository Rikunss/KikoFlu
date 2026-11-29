import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'package:ffi/ffi.dart';
import '../models/lyric.dart';

class AsrSegment {
  const AsrSegment(this.startMs, this.endMs, this.text);
  final int startMs, endMs;
  final String text;
  Map<String, dynamic> toJson() => {
    'start': startMs,
    'end': endMs,
    'text': text,
  };
  factory AsrSegment.fromJson(Map<String, dynamic> j) =>
      AsrSegment(j['start'] as int, j['end'] as int, j['text'] as String);
}

class DecodedChunk {
  const DecodedChunk(this.path, this.duration);
  final String path;
  final Duration duration;
}

abstract class AsrEngine {
  Future<DecodedChunk> decode(
    String input,
    String output,
    Duration offset,
    Duration length,
  );
  Future<List<AsrSegment>> transcribe(
    String model,
    String pcm,
    String language,
  );
  void cancel();
  void resetCancellation();
  Future<void> release();
}

DynamicLibrary _nativeLibrary() {
  if (Platform.isWindows) return DynamicLibrary.open('kikoflu_asr.dll');
  if (Platform.isAndroid) return DynamicLibrary.open('libkikoflu_asr.so');
  throw UnsupportedError('Local ASR supports Android and Windows');
}

typedef _DecodeNative =
    Pointer<Utf8> Function(Pointer<Utf8>, Pointer<Utf8>, Int64, Int64);
typedef _DecodeDart =
    Pointer<Utf8> Function(Pointer<Utf8>, Pointer<Utf8>, int, int);
typedef _TranscribeNative =
    Pointer<Utf8> Function(Pointer<Utf8>, Pointer<Utf8>, Pointer<Utf8>, Int32);
typedef _TranscribeDart =
    Pointer<Utf8> Function(Pointer<Utf8>, Pointer<Utf8>, Pointer<Utf8>, int);

String _readResult(DynamicLibrary library, Pointer<Utf8> result) {
  if (result == nullptr) {
    throw StateError('The local speech engine returned no result');
  }
  try {
    final text = result.toDartString();
    if (text.startsWith('ERROR:')) throw StateError(text.substring(6));
    return text;
  } finally {
    library.lookupFunction<
      Void Function(Pointer<Utf8>),
      void Function(Pointer<Utf8>)
    >('kiko_asr_free')(result);
  }
}

class NativeAsrEngine implements AsrEngine {
  @override
  Future<DecodedChunk> decode(
    String input,
    String output,
    Duration offset,
    Duration length,
  ) async {
    final samples = await Isolate.run(() {
      final library = _nativeLibrary();
      final inputPointer = input.toNativeUtf8();
      final outputPointer = output.toNativeUtf8();
      try {
        final decode = library.lookupFunction<_DecodeNative, _DecodeDart>(
          'kiko_asr_decode',
        );
        return int.parse(
          _readResult(
            library,
            decode(
              inputPointer,
              outputPointer,
              offset.inMilliseconds,
              length.inMilliseconds,
            ),
          ),
        );
      } finally {
        calloc.free(inputPointer);
        calloc.free(outputPointer);
      }
    });
    return DecodedChunk(
      output,
      Duration(microseconds: samples * 1000000 ~/ 16000),
    );
  }

  @override
  Future<List<AsrSegment>> transcribe(
    String model,
    String pcm,
    String language,
  ) async {
    final result = await Isolate.run(() {
      final library = _nativeLibrary();
      final modelPointer = model.toNativeUtf8(),
          pcmPointer = pcm.toNativeUtf8(),
          languagePointer = language.toNativeUtf8();
      try {
        final transcribe = library
            .lookupFunction<_TranscribeNative, _TranscribeDart>(
              'kiko_asr_transcribe',
            );
        return _readResult(
          library,
          transcribe(
            modelPointer,
            pcmPointer,
            languagePointer,
            Platform.numberOfProcessors.clamp(1, 4),
          ),
        );
      } finally {
        calloc.free(modelPointer);
        calloc.free(pcmPointer);
        calloc.free(languagePointer);
      }
    });
    if (result.trim().isEmpty) return const [];
    return LyricParser.parse(result)
        .map(
          (line) => AsrSegment(
            line.startTime.inMilliseconds,
            line.endTime.inMilliseconds,
            line.text,
          ),
        )
        .toList();
  }

  @override
  void cancel() {
    try {
      _nativeLibrary().lookupFunction<Void Function(), void Function()>(
        'kiko_asr_cancel',
      )();
    } catch (_) {
      /* A missing engine is reported by decode/transcribe, not cancellation. */
    }
  }

  @override
  void resetCancellation() =>
      _nativeLibrary().lookupFunction<Void Function(), void Function()>(
        'kiko_asr_reset_cancel',
      )();
  @override
  Future<void> release() => Isolate.run(() {
    _nativeLibrary().lookupFunction<Void Function(), void Function()>(
      'kiko_asr_release',
    )();
  });
}
