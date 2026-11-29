import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'source_models.dart';

class SourceLibrary {
  SourceLibrary(this.directory);
  final Directory directory;
  Map<String, dynamic> _data = {
    'schema': 1,
    'works': <String, dynamic>{},
    'downloads': <String, dynamic>{},
    'positions': <String, dynamic>{},
  };
  Future<void>? _loading;
  Future<void> _writes = Future.value();
  File get _file => File(p.join(directory.path, 'source-library-v1.json'));
  Future<void> load() => _loading ??= () async {
    await directory.create(recursive: true);
    if (await _file.exists()) {
      final parsed =
          jsonDecode(await _file.readAsString()) as Map<String, dynamic>;
      if (parsed['schema'] != 1 ||
          parsed['works'] is! Map ||
          parsed['downloads'] is! Map ||
          parsed['positions'] is! Map) {
        throw const FormatException(
          'Source library format is invalid; existing files were preserved',
        );
      }
      _data = parsed;
    }
  }();
  List<SourceDetails> get entries => (_data['works'] as Map).values
      .map((value) {
        final record = Map<String, dynamic>.from(value as Map);
        return SourceDetails(
          SourceWork.fromJson(Map<String, dynamic>.from(record['work'] as Map)),
          (record['tracks'] as List)
              .map(
                (t) => withDownloadEvidence(
                  SourceTrack.fromJson(Map<String, dynamic>.from(t as Map)),
                ),
              )
              .toList(),
          files: (record['files'] as List? ?? [])
              .map(
                (f) => SourceFile.fromJson(Map<String, dynamic>.from(f as Map)),
              )
              .toList(),
        );
      })
      .toList()
      .reversed
      .toList();
  Future<void> _change(void Function() mutate) {
    final operation = _writes.catchError((Object _) {}).then((_) async {
      await load();
      mutate();
      final temp = File('${_file.path}.tmp');
      await temp.writeAsString(jsonEncode(_data), flush: true);
      await temp.rename(_file.path);
    });
    _writes = operation;
    return operation;
  }

  Future<void> remember(SourceDetails details) => _change(() {
    final works = _data['works'] as Map;
    works.remove(details.work.identity.key);
    works[details.work.identity.key] = {
      'work': details.work.toJson(),
      'tracks': details.tracks.map((t) => t.toJson()).toList(),
      'files': details.files.map((f) => f.toJson()).toList(),
    };
  });
  Directory trackDirectory(SourceTrack track) => Directory(
    p.join(
      directory.path,
      'audio',
      sha256
          .convert(utf8.encode('${track.identity.key}:${track.audioVersion}'))
          .toString(),
    ),
  );
  Future<void> saveDownload(SourceTrack track, String filePath) async {
    if (!p.isWithin(p.absolute(directory.path), p.absolute(filePath)) ||
        !await File(filePath).exists()) {
      throw const FileSystemException(
        'Downloaded file is missing or outside the source library',
      );
    }
    Stream<List<int>> audioBytes() async* {
      if (!filePath.toLowerCase().endsWith('.m3u8')) {
        yield* File(filePath).openRead();
        return;
      }
      final folder = p.dirname(filePath);
      for (final line in const LineSplitter().convert(
        await File(filePath).readAsString(),
      )) {
        final value = line.trim();
        final name = value.startsWith('#EXT-X-MAP:')
            ? RegExp(r'URI="([^"]+)"').firstMatch(value)?.group(1)
            : value.isNotEmpty && !value.startsWith('#')
            ? value
            : null;
        if (name == null) continue;
        final segment = p.normalize(p.join(folder, name));
        if (!p.isWithin(p.absolute(folder), p.absolute(segment)) ||
            Uri.tryParse(name)?.hasScheme == true) {
          throw const FormatException('Invalid downloaded HLS path');
        }
        yield* File(segment).openRead();
      }
    }

    final digest = (await sha256.bind(audioBytes()).first).toString();
    await _change(() {
      (_data['downloads'] as Map)[track.identity.key] = {
        'path': filePath,
        'version': track.audioVersion,
        'digest': digest,
      };
    });
  }

  Future<String?> localPath(SourceTrack track) async {
    await load();
    final record = (_data['downloads'] as Map)[track.identity.key] as Map?;
    if (record == null || record['version'] != track.audioVersion) return null;
    final path = record['path'] as String;
    if (!p.isWithin(p.absolute(directory.path), p.absolute(path))) return null;
    if (!await File(path).exists()) return null;
    if (path.toLowerCase().endsWith('.m3u8')) {
      final folder = p.dirname(path);
      for (final line in const LineSplitter().convert(
        await File(path).readAsString(),
      )) {
        final value = line.trim();
        final name = value.startsWith('#EXT-X-MAP:')
            ? RegExp(r'URI="([^"]+)"').firstMatch(value)?.group(1)
            : value.isNotEmpty && !value.startsWith('#')
            ? value
            : null;
        if (name == null) continue;
        final segmentPath = p.normalize(p.join(folder, name));
        if (!p.isWithin(p.absolute(folder), p.absolute(segmentPath)) ||
            Uri.tryParse(name)?.hasScheme == true) {
          return null;
        }
        final segment = File(segmentPath);
        if (!await segment.exists() || await segment.length() == 0) return null;
      }
    }
    return path;
  }

  String _variantKey(List<SourceTrack> tracks) {
    if (tracks.first.contentHash != null) {
      return '${tracks.first.contentHash}:${tracks.first.language ?? "unknown"}';
    }
    final ids = tracks.map((track) => track.identity.key).toList()..sort();
    return sha256.convert(utf8.encode(jsonEncode(ids))).toString();
  }

  SourceTrack withDownloadEvidence(SourceTrack track) {
    final record = (_data['downloads'] as Map)[track.identity.key] as Map?;
    if (record?['version'] != track.audioVersion ||
        record?['digest'] is! String) {
      return track;
    }
    return SourceTrack.fromJson({
      ...track.toJson(),
      'version': track.audioVersion,
      'contentHash': record!['digest'],
    });
  }

  List<SourceTrack> verifiedAlternates(SourceTrack track) {
    final verified = withDownloadEvidence(track);
    if (verified.contentHash == null) return [verified];
    final matches = <SourceTrack>[verified];
    for (final entry in entries) {
      for (final candidate in entry.tracks) {
        final record =
            (_data['downloads'] as Map)[candidate.identity.key] as Map?;
        if (record?['digest'] == verified.contentHash &&
            candidate.language == verified.language &&
            !matches.any(
              (existing) => existing.identity == candidate.identity,
            )) {
          matches.add(candidate);
        }
      }
    }
    return matches;
  }

  SourceTrack preferredVariant(List<SourceTrack> group) {
    final choices = _data['choices'] as Map?;
    final chosen = choices?[_variantKey(group)];
    return group.where((track) => track.identity.key == chosen).firstOrNull ??
        DuplicateSelector.preferred(group);
  }

  Future<void> chooseVariant(List<SourceTrack> group, SourceTrack chosen) =>
      _change(() {
        if (!group.any((track) => track.identity == chosen.identity)) {
          throw ArgumentError('Recording is not in this duplicate group');
        }
        final choices =
            _data.putIfAbsent('choices', () => <String, dynamic>{}) as Map;
        choices[_variantKey(group)] = chosen.identity.key;
      });

  Future<void> removeDownload(SourceTrack track) async {
    await load();
    final record = (_data['downloads'] as Map)[track.identity.key] as Map?;
    if (record == null || record['version'] != track.audioVersion) return;
    final local = record['path'] as String;
    final folder = trackDirectory(track);
    if (!await folder.exists()) {
      await _change(() {
        (_data['downloads'] as Map).remove(track.identity.key);
      });
      return;
    }
    final canonicalRoot = await directory.resolveSymbolicLinks();
    final expectedFolder = p.join(
      canonicalRoot,
      p.relative(folder.path, from: directory.path),
    );
    // Only remove this track/version's generated directory. A library record
    // pointing elsewhere must never broaden this deletion.
    if (!p.isWithin(p.absolute(folder.path), p.absolute(local)) ||
        !p.equals(
          p.normalize(await folder.resolveSymbolicLinks()),
          p.normalize(expectedFolder),
        )) {
      throw const FileSystemException(
        'Download directory is not owned by this track',
      );
    }
    await folder.delete(recursive: true);
    await _change(() {
      (_data['downloads'] as Map).remove(track.identity.key);
    });
  }

  int positionMs(String trackKey) =>
      ((_data['positions'] as Map)[trackKey] as num?)?.toInt() ?? 0;
  Future<void> checkpoint(String trackKey, int positionMs) => _change(() {
    (_data['positions'] as Map)[trackKey] = positionMs < 0 ? 0 : positionMs;
  });
}
