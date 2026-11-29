import 'dart:convert';
import '../models/audio_track.dart';
import '../models/work.dart';
import '../models/audience_mode.dart';

class SourceIdentity {
  const SourceIdentity(this.source, this.scope, this.id);
  final String source;
  final String scope;
  final String id;
  String get key =>
      'source:v1:${base64Url.encode(utf8.encode(jsonEncode([source, scope, id])))}';
  factory SourceIdentity.fromKey(String key) {
    if (!key.startsWith('source:v1:')) {
      throw const FormatException('Unknown source identity');
    }
    final values =
        jsonDecode(utf8.decode(base64Url.decode(key.substring(10)))) as List;
    if (values.length != 3 || values.any((v) => v is! String)) {
      throw const FormatException('Invalid source identity');
    }
    return SourceIdentity(
      values[0] as String,
      values[1] as String,
      values[2] as String,
    );
  }
  @override
  bool operator ==(Object other) => other is SourceIdentity && key == other.key;
  @override
  int get hashCode => key.hashCode;
}

class SourceWork {
  const SourceWork({
    required this.identity,
    required this.title,
    required this.pageUrl,
    this.creator,
    this.artworkUrl,
    this.age,
    this.language,
    this.release,
    this.catalogCode,
    this.tags = const [],
    this.credits = const {},
    this.streamUrl,
    this.chapters = const [],
    this.legacyWork,
  });
  final SourceIdentity identity;
  final String title;
  final String pageUrl;
  final String? creator, artworkUrl, age, language, release, catalogCode;
  final List<String> tags;
  final Map<String, List<String>> credits;
  final String? streamUrl;
  final List<SourceChapter> chapters;
  final Work? legacyWork;
  Map<String, dynamic> toJson() => {
    'key': identity.key,
    'title': title,
    'pageUrl': pageUrl,
    'creator': creator,
    'artworkUrl': artworkUrl,
    'age': age,
    'language': language,
    'release': release,
    'catalogCode': catalogCode,
    'tags': tags,
    'credits': credits,
    'streamUrl': streamUrl,
    'chapters': chapters.map((c) => c.toJson()).toList(),
  };
  factory SourceWork.fromJson(Map<String, dynamic> json) => SourceWork(
    identity: SourceIdentity.fromKey(json['key'] as String),
    title: json['title'] as String,
    pageUrl: json['pageUrl'] as String,
    creator: json['creator'] as String?,
    artworkUrl: json['artworkUrl'] as String?,
    age: json['age'] as String?,
    language: json['language'] as String?,
    release: json['release'] as String?,
    catalogCode: json['catalogCode'] as String?,
    tags: (json['tags'] as List?)?.whereType<String>().toList() ?? const [],
    credits:
        (json['credits'] as Map?)?.map(
          (key, value) => MapEntry(
            key.toString(),
            (value as List?)?.whereType<String>().toList() ?? const <String>[],
          ),
        ) ??
        const {},
    streamUrl: json['streamUrl'] as String?,
    chapters:
        (json['chapters'] as List?)
            ?.whereType<Map>()
            .map((c) => SourceChapter.fromJson(Map<String, dynamic>.from(c)))
            .toList() ??
        const [],
  );
}

class SourceChapter {
  const SourceChapter({required this.title, required this.startSeconds});
  final String title;
  final int startSeconds;
  Map<String, dynamic> toJson() => {
    'title': title,
    'startSeconds': startSeconds,
  };
  factory SourceChapter.fromJson(Map<String, dynamic> json) => SourceChapter(
    title: json['title'] as String,
    startSeconds: (json['startSeconds'] as num).toInt(),
  );
}

class SourceTrack {
  const SourceTrack({
    required this.identity,
    required this.title,
    required this.url,
    this.age,
    this.language,
    this.version,
    this.contentHash,
    this.codec,
    this.bitrate,
    this.duration,
    this.headers = const {},
    this.artworkUrl,
    this.album,
    this.artist,
    this.downloadable = true,
  });
  final SourceIdentity identity;
  final String title, url;
  final String? age,
      language,
      version,
      contentHash,
      codec,
      artworkUrl,
      album,
      artist;
  final int? bitrate;
  final Duration? duration;
  final Map<String, String> headers;
  final bool downloadable;
  bool get isLocal => Uri.tryParse(url)?.scheme == 'file';
  bool get isHls =>
      Uri.tryParse(url)?.path.toLowerCase().endsWith('.m3u8') ?? false;
  // A version must describe the audio, not an expiring signed query string.
  String get audioVersion =>
      version ??
      contentHash ??
      Uri.parse(url).replace(query: '', fragment: '').toString();
  AudioTrack toAudioTrack() => AudioTrack(
    id: identity.key,
    title: title,
    url: url,
    artist: artist,
    album: album,
    artworkUrl: artworkUrl,
    duration: duration,
    age: age,
    sourceKey: identity.key,
    audioVersion: audioVersion,
    language: language,
    requestHeaders: headers,
  );
  Map<String, dynamic> toJson() => {
    'key': identity.key,
    'title': title,
    'url': url,
    'age': age,
    'language': language,
    'version': version,
    'contentHash': contentHash,
    'codec': codec,
    'bitrate': bitrate,
    'durationMs': duration?.inMilliseconds,
    'headers': headers,
    'artworkUrl': artworkUrl,
    'album': album,
    'artist': artist,
    'downloadable': downloadable,
  };
  factory SourceTrack.fromJson(Map<String, dynamic> j) => SourceTrack(
    identity: SourceIdentity.fromKey(j['key'] as String),
    title: j['title'] as String,
    url: j['url'] as String,
    age: j['age'] as String?,
    language: j['language'] as String?,
    version: j['version'] as String?,
    contentHash: j['contentHash'] as String?,
    codec: j['codec'] as String?,
    bitrate: (j['bitrate'] as num?)?.toInt(),
    duration: j['durationMs'] == null
        ? null
        : Duration(milliseconds: (j['durationMs'] as num).toInt()),
    headers: Map<String, String>.from(j['headers'] as Map? ?? {}),
    artworkUrl: j['artworkUrl'] as String?,
    album: j['album'] as String?,
    artist: j['artist'] as String?,
    downloadable: j['downloadable'] as bool? ?? true,
  );
}

class SourceDetails {
  const SourceDetails(this.work, this.tracks, {this.files = const []});
  final SourceWork work;
  final List<SourceTrack> tracks;
  final List<SourceFile> files;
}

class SourceFile {
  const SourceFile({required this.title, required this.url});
  final String title, url;
  Map<String, dynamic> toJson() => {'title': title, 'url': url};
  factory SourceFile.fromJson(Map<String, dynamic> json) =>
      SourceFile(title: json['title'] as String, url: json['url'] as String);
}

class SourceQuery {
  const SourceQuery({required this.mode, this.text = '', this.language});
  final AudienceMode mode;
  final String text;
  final String? language;
}

class SourcePage {
  const SourcePage(this.works, {this.nextCursor});
  final List<SourceWork> works;
  final String? nextCursor;
}

class DuplicateSelector {
  // Cryptographic audio digests prove identical bytes. Work codes/titles do not
  // prove identical recording editions, so they never hide an alternative.
  static List<List<SourceTrack>> group(List<SourceTrack> tracks) {
    final result = <String, List<SourceTrack>>{};
    for (final track in tracks) {
      final key = track.contentHash == null
          ? track.identity.key
          : '${track.contentHash}:${track.language ?? "unknown"}';
      result.putIfAbsent(key, () => []).add(track);
    }
    return result.values.toList();
  }

  static SourceTrack preferred(
    List<SourceTrack> tracks, {
    bool offline = false,
  }) {
    if (tracks.isEmpty) throw ArgumentError('Empty duplicate group');
    var best = tracks.first;
    for (final track in tracks.skip(1)) {
      if (offline && track.isLocal != best.isLocal) {
        if (track.isLocal) best = track;
      } else if (track.codec != null &&
          track.codec == best.codec &&
          track.bitrate != null &&
          best.bitrate != null &&
          track.bitrate! > best.bitrate!) {
        best = track;
      }
    }
    return best;
  }
}
