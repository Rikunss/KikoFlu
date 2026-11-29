import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;

class WhisperModelSpec {
  const WhisperModelSpec(this.id, this.checksum);
  final String id, checksum;
  // SHA-1 checksums published by whisper.cpp v1.8.3 models/README.md.
  static const tiny = WhisperModelSpec(
    'tiny',
    'bd577a113a864445d4c299885e0cb97d4ba92b5f',
  );
  static const base = WhisperModelSpec(
    'base',
    '465707469ff3a37a2b9b8d8f89f2f99de7299dac',
  );
  String get url =>
      'https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-$id.bin';
}

class AsrModelStore {
  AsrModelStore(this.directory);
  final Directory directory;
  File file(WhisperModelSpec model) =>
      File(p.join(directory.path, 'models', 'ggml-${model.id}.bin'));
  Future<bool> _valid(File file, WhisperModelSpec model) async =>
      await file.exists() &&
      (await sha1.bind(file.openRead()).first).toString() == model.checksum;
  Future<bool> ready(WhisperModelSpec model) => _valid(file(model), model);
  Future<void> importModel(String source, WhisperModelSpec model) async {
    final input = File(source);
    if (!await _valid(input, model)) {
      throw const FormatException(
        'Model checksum does not match the official multilingual model',
      );
    }
    final target = file(model);
    await target.parent.create(recursive: true);
    final temporary = await input.copy('${target.path}.part');
    if (!await _valid(temporary, model)) {
      throw const FormatException('Copied model failed checksum verification');
    }
    await temporary.rename(target.path);
  }

  Future<void> download(
    WhisperModelSpec model,
    CancelToken token,
    void Function(double) onProgress,
  ) async {
    final target = file(model);
    await target.parent.create(recursive: true);
    final temporary = File('${target.path}.part');
    await Dio().download(
      model.url,
      temporary.path,
      cancelToken: token,
      deleteOnError: false,
      onReceiveProgress: (received, total) =>
          onProgress(total > 0 ? received / total : 0),
    );
    if (!await _valid(temporary, model)) {
      throw const FormatException(
        'Downloaded model failed checksum verification',
      );
    }
    if (token.isCancelled) throw token.cancelError!;
    await temporary.rename(target.path);
  }

  Future<void> delete(WhisperModelSpec model) async {
    final target = file(model);
    if (await target.exists()) await target.delete();
    final partial = File('${target.path}.part');
    if (await partial.exists()) await partial.delete();
  }
}
