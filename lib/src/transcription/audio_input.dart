import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

/// Turns our own downloaded finite HLS bundle into a local container that native
/// decoders can seek. Only files inside the download directory are accepted.
Future<String> materializeAudio(String inputPath) async {
  if (!inputPath.toLowerCase().endsWith('.m3u8')) return inputPath;
  final playlist = File(inputPath);
  final text = await playlist.readAsString();
  if (!text.contains('#EXT-X-ENDLIST') || text.contains('#EXT-X-KEY:')) {
    throw const FormatException(
      'Only downloaded unencrypted finite HLS can be transcribed',
    );
  }
  final names = <String>[];
  for (final line in const LineSplitter().convert(text)) {
    final value = line.trim();
    if (value.startsWith('#EXT-X-MAP:')) {
      final name = RegExp(r'URI="([^"]+)"').firstMatch(value)?.group(1);
      if (name != null) names.add(name);
    } else if (value.isNotEmpty && !value.startsWith('#')) {
      names.add(value);
    }
  }
  if (names.isEmpty) throw const FormatException('Empty downloaded HLS bundle');
  final paths = <String>[];
  final signature = <Object>[text];
  for (final name in names) {
    final path = p.normalize(p.join(playlist.parent.path, name));
    if (!p.isWithin(p.absolute(playlist.parent.path), p.absolute(path)) ||
        Uri.tryParse(name)?.hasScheme == true) {
      throw const FormatException(
        'HLS segment is outside its download directory',
      );
    }
    final file = File(path), stat = await File(path).stat();
    if (!await file.exists() || stat.size == 0) {
      throw const FileSystemException('Downloaded HLS segment is missing');
    }
    paths.add(path);
    signature.add([name, stat.size, stat.modified.millisecondsSinceEpoch]);
  }
  final digest = sha256.convert(utf8.encode(jsonEncode(signature))).toString();
  final extension = names.first.endsWith('.mp4') || names.first.endsWith('.m4s')
      ? 'mp4'
      : names.first.endsWith('.aac')
      ? 'aac'
      : 'ts';
  final target = File(
    p.join(playlist.parent.path, 'decoded-input-$digest.$extension'),
  );
  if (await target.exists()) return target.path;
  final temporary = File('${target.path}.part');
  final sink = temporary.openWrite();
  try {
    for (final path in paths) {
      await sink.addStream(File(path).openRead());
    }
    await sink.flush();
  } finally {
    await sink.close();
  }
  await temporary.rename(target.path);
  return target.path;
}
