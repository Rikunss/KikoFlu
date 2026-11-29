import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kikoeru_flutter/src/sources/source_connector.dart';
import 'package:kikoeru_flutter/src/sources/source_download.dart';

void main() {
  const manifestUrl =
      'https://cdn3.cloudintech.net/file/RJ01741555/RJ01741555.m3u8';
  final fixture = File('test/fixtures/asmr18_RJ01741555.m3u8');

  late String text;
  late HlsManifest manifest;

  setUpAll(() {
    text = fixture.readAsStringSync();
    manifest = HlsManifest.media(text, Uri.parse(manifestUrl));
  });

  group('asmr18 RJ01741555 media playlist', () {
    test('parses every segment of the real manifest', () {
      expect(manifest.segments, hasLength(546));
    });

    test('resolves relative segment names against the manifest URL', () {
      expect(
        manifest.segments.first.url.toString(),
        'https://cdn3.cloudintech.net/file/RJ01741555/RJ01741555_535327527_000000.ts',
      );
      expect(
        manifest.segments.last.url.toString(),
        endsWith('RJ01741555_535327527_000545.ts'),
      );
    });

    test('reads the segment and total durations', () {
      expect(manifest.segments.first.duration, closeTo(10.005333, 0.001));
      expect(manifest.segments.last.duration, closeTo(2.4533, 0.001));
      expect(manifest.totalDuration, closeTo(5452.46, 0.5));
    });

    test('treats the playlist as a finite VOD recording', () {
      expect(text, contains('#EXT-X-PLAYLIST-TYPE:VOD'));
      expect(text, contains('#EXT-X-ENDLIST'));
      expect(manifest.localText, contains('#EXT-X-ENDLIST'));
      expect(
        () => HlsManifest.media(
          text.replaceFirst('#EXT-X-ENDLIST', ''),
          Uri.parse(manifestUrl),
        ),
        throwsA(isA<SourceException>()),
      );
    });

    test('treats the playlist as unencrypted', () {
      expect(text, isNot(contains('#EXT-X-KEY')));
      expect(text, isNot(contains('#EXT-X-SESSION-KEY')));
      expect(
        () => HlsManifest.media(
          '#EXTM3U\n#EXT-X-KEY:METHOD=AES-128,URI="k.bin"\n' + text,
          Uri.parse(manifestUrl),
        ),
        throwsA(isA<SourceException>()),
      );
    });
  });
}
