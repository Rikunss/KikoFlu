import 'dart:io';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:kikoeru_flutter/src/models/audience_mode.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoeru_flutter/src/sources/source_models.dart';
import 'package:kikoeru_flutter/src/sources/source_library.dart';
import 'package:kikoeru_flutter/src/sources/source_download.dart';

class _MediaAdapter implements HttpClientAdapter {
  _MediaAdapter(this.handler);
  final ResponseBody Function(RequestOptions) handler;
  final requests = <RequestOptions>[];
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? body,
    Future<void>? cancelled,
  ) async {
    requests.add(options);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test(
    'published accompanying files survive a source library reload',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'kiko-source-files-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final library = SourceLibrary(directory);
      await library.remember(
        const SourceDetails(
          SourceWork(
            identity: SourceIdentity('japaneseasmr', 'public', '/1/'),
            title: 'Rain',
            pageUrl: 'https://example.org/1',
            age: 'general',
          ),
          [],
          files: [
            SourceFile(
              title: 'Booklet',
              url: 'https://media.example.org/booklet.pdf',
            ),
          ],
        ),
      );
      final reloaded = SourceLibrary(directory);
      await reloaded.load();
      expect(reloaded.entries.single.files.single.title, 'Booklet');
      expect(
        reloaded.entries.single.files.single.url,
        'https://media.example.org/booklet.pdf',
      );
    },
  );

  test(
    'downloaded identical audio exposes confirmed alternatives across sources',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'kiko-cross-source-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final library = SourceLibrary(directory);
      const a = SourceTrack(
        identity: SourceIdentity('a', 'public', '1'),
        title: 'Rain',
        url: 'https://a.example.org/rain.mp3',
      );
      const b = SourceTrack(
        identity: SourceIdentity('b', 'public', '1'),
        title: 'Different title',
        url: 'https://b.example.org/rain.mp3',
      );
      for (final track in [a, b]) {
        await library.remember(
          SourceDetails(
            SourceWork(
              identity: SourceIdentity(track.identity.source, 'public', 'work'),
              title: 'Rain',
              pageUrl: track.url,
            ),
            [track],
          ),
        );
        final folder = library.trackDirectory(track);
        await folder.create(recursive: true);
        final audio = await File(
          '${folder.path}/audio.mp3',
        ).writeAsBytes([1, 2, 3, 4]);
        await library.saveDownload(track, audio.path);
      }
      expect(
        library.withDownloadEvidence(a).contentHash,
        matches(RegExp(r'^[0-9a-f]{64}$')),
      );
      expect(
        await library.localPath(library.withDownloadEvidence(a)),
        isNotNull,
      );
      expect(
        library.verifiedAlternates(a).map((t) => t.identity.source).toSet(),
        {'a', 'b'},
      );
    },
  );
  for (final redirect in [false, true]) {
    test(
      'HLS child credentials and effective manifest base (redirect=$redirect)',
      () async {
        final directory = await Directory.systemTemp.createTemp(
          'kiko-hls-test-',
        );
        addTearDown(() => directory.delete(recursive: true));
        final library = SourceLibrary(directory);
        final adapter = _MediaAdapter((request) {
          if (request.uri.toString() == 'https://server.example.org/a.m3u8') {
            if (redirect) {
              return ResponseBody.fromString(
                '',
                302,
                headers: {
                  'location': ['https://cdn.example.org/recording/index.m3u8'],
                },
              );
            }
            return ResponseBody.fromString(
              '#EXTM3U\n#EXTINF:1,\nhttps://cdn.example.org/recording/segment.ts\n#EXT-X-ENDLIST',
              200,
            );
          }
          if (request.uri.toString() ==
              'https://cdn.example.org/recording/index.m3u8') {
            return ResponseBody.fromString(
              '#EXTM3U\n#EXTINF:1,\nsegment.ts\n#EXT-X-ENDLIST',
              200,
            );
          }
          if (request.uri.toString() ==
              'https://cdn.example.org/recording/segment.ts') {
            return ResponseBody.fromString(
              'abc',
              200,
              headers: {
                'content-length': ['3'],
              },
            );
          }
          return ResponseBody.fromString('wrong relative base', 404);
        });
        final downloader = SourceDownloader(
          library,
          dio: Dio()..httpClientAdapter = adapter,
        );
        addTearDown(downloader.dispose);
        downloader.applyAudience(AudienceMode.general, true);
        const track = SourceTrack(
          identity: SourceIdentity('kikoeru', 'account-a', '1'),
          title: 'Rain',
          url: 'https://server.example.org/a.m3u8',
          age: 'general',
          headers: {'Cookie': 'secret', 'Authorization': 'Bearer secret'},
        );
        await downloader.download(track);
        final children = adapter.requests.where(
          (r) => r.uri.host == 'cdn.example.org',
        );
        expect(children, isNotEmpty);
        for (final request in children) {
          expect(
            request.headers.keys.map((k) => k.toLowerCase()),
            isNot(contains('cookie')),
          );
          expect(
            request.headers.keys.map((k) => k.toLowerCase()),
            isNot(contains('authorization')),
          );
        }
      },
    );
  }
  test(
    'missing downloaded HLS segments invalidate completion and preserve removal',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'kiko-hls-missing-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final library = SourceLibrary(directory);
      const track = SourceTrack(
        identity: SourceIdentity('a', 'public', '1'),
        title: 'Rain',
        url: 'https://example.org/a.m3u8',
      );
      final folder = library.trackDirectory(track);
      await folder.create(recursive: true);
      final playlist = await File(
        '${folder.path}/index.m3u8',
      ).writeAsString('#EXTM3U\n#EXTINF:1,\nsegment.ts\n#EXT-X-ENDLIST');
      final segment = await File('${folder.path}/segment.ts').writeAsBytes([1]);
      await library.saveDownload(track, playlist.path);
      expect(await library.localPath(track), isNotNull);
      await segment.delete();
      expect(await library.localPath(track), isNull);
      await library.removeDownload(track);
      expect(await folder.exists(), isFalse);
    },
  );
  test(
    'manual alternate selection is retained and removal only deletes owned audio',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'kiko-choice-test-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final library = SourceLibrary(directory);
      const low = SourceTrack(
        identity: SourceIdentity('a', 'public', '1'),
        title: 'Rain',
        url: 'https://example.org/low.mp3',
        codec: 'mp3',
        bitrate: 128000,
      );
      const high = SourceTrack(
        identity: SourceIdentity('b', 'public', '1'),
        title: 'Rain',
        url: 'https://example.org/high.mp3',
        codec: 'mp3',
        bitrate: 320000,
      );
      final group = [low, high];
      await library.load();
      expect(library.preferredVariant(group), high);
      await library.chooseVariant(group, low);
      final reload = SourceLibrary(directory);
      await reload.load();
      expect(reload.preferredVariant(group), low);
      final folder = library.trackDirectory(low);
      await folder.create(recursive: true);
      final audio = await File(
        '${folder.path}/audio.mp3',
      ).writeAsBytes([1, 2, 3]);
      final untouched = await File(
        '${directory.path}/unrelated.mp3',
      ).writeAsBytes([4]);
      await library.saveDownload(low, audio.path);
      await library.removeDownload(low);
      expect(await library.localPath(low), isNull);
      expect(await untouched.exists(), isTrue);
    },
  );
  test('source credentials are stripped on cross-origin media redirects', () {
    final original = Uri.parse('https://source.example.org/audio');
    final headers = {
      'Cookie': 'private',
      'Authorization': 'Bearer private',
      'X-Api-Key': 'private',
      'Referer': 'https://source.example.org/',
    };
    expect(sourceHeadersForRedirect(original, original, headers), headers);
    expect(
      sourceHeadersForRedirect(
        original,
        Uri.parse('https://cdn.example.org/audio'),
        headers,
      ),
      {'Referer': 'https://source.example.org/'},
    );
  });
  test(
    'source library round trips colliding IDs and preserves local files',
    () async {
      final dir = await Directory.systemTemp.createTemp('kiko-source-test-');
      addTearDown(() => dir.delete(recursive: true));
      final library = SourceLibrary(dir);
      SourceWork work(String source) => SourceWork(
        identity: SourceIdentity(source, 'public', '1'),
        title: 'Rain',
        pageUrl: 'https://example.org/1',
        age: 'general',
      );
      final audio = await File('${dir.path}/rain.mp3').writeAsBytes([1, 2, 3]);
      const track = SourceTrack(
        identity: SourceIdentity('a', 'public', '1/track'),
        title: 'Rain',
        url: 'https://example.org/rain.mp3',
        version: 'v1',
      );
      await library.remember(SourceDetails(work('a'), [track]));
      await library.remember(SourceDetails(work('b'), const []));
      await library.saveDownload(track, audio.path);
      await library.checkpoint(track.identity.key, 42000);
      final reloaded = SourceLibrary(dir);
      await reloaded.load();
      expect(reloaded.entries.length, 2);
      expect(await reloaded.localPath(track), audio.path);
      expect(reloaded.positionMs(track.identity.key), 42000);
      final changed = SourceTrack(
        identity: track.identity,
        title: 'Rain',
        url: track.url,
        version: 'v2',
      );
      expect(await reloaded.localPath(changed), isNull);
      expect(await audio.exists(), isTrue);
    },
  );
  test('HLS parser selects advertised quality and rewrites local segments', () {
    final base = Uri.parse('https://cdn.example.org/audio/master.m3u8');
    expect(
      HlsManifest.bestVariant('''#EXTM3U
#EXT-X-STREAM-INF:BANDWIDTH=128000,CODECS="mp4a.40.2"
low.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=320000,CODECS="mp4a.40.2"
high.m3u8''', base),
      Uri.parse('https://cdn.example.org/audio/high.m3u8'),
    );
    final manifest = HlsManifest.media('''#EXTM3U
#EXT-X-TARGETDURATION:10
#EXTINF:10,
../seg.ts?key=abc
#EXT-X-ENDLIST''', base);
    expect(
      manifest.segments.single.url,
      Uri.parse('https://cdn.example.org/seg.ts?key=abc'),
    );
    expect(manifest.localText, contains('segment00000.ts'));
    expect(manifest.localText, isNot(contains('../')));
  });
  test('encrypted or live HLS fails explicitly before writing any media', () {
    final base = Uri.parse('https://example.org/audio.m3u8');
    expect(
      () => HlsManifest.media('''#EXTM3U
#EXT-X-KEY:METHOD=AES-128,URI="key.bin"
#EXTINF:1,
a.ts
#EXT-X-ENDLIST''', base),
      throwsA(isA<Exception>()),
    );
    expect(
      () => HlsManifest.media('#EXTM3U\n#EXTINF:1,\na.ts', base),
      throwsA(isA<Exception>()),
    );
  });
}
