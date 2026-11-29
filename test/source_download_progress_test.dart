import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kikoeru_flutter/src/models/audience_mode.dart';
import 'package:kikoeru_flutter/src/sources/source_download.dart';
import 'package:kikoeru_flutter/src/sources/source_library.dart';
import 'package:kikoeru_flutter/src/sources/source_models.dart';

class _StreamingAdapter implements HttpClientAdapter {
  _StreamingAdapter(this.chunks);
  final List<int> chunks;
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? body,
    Future<void>? cancelled,
  ) async {
    final controller = StreamController<Uint8List>();
    for (final value in chunks) {
      controller.add(Uint8List.fromList([value]));
    }
    unawaited(controller.close());
    return ResponseBody(controller.stream, 200, headers: {
      'content-length': ['${chunks.length}'],
    });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test(
    'download progress notifications are bounded instead of rebuilding once '
    'per network chunk',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'kikoflu-download-progress-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final library = SourceLibrary(directory);
      final downloader = SourceDownloader(
        library,
        dio: Dio()..httpClientAdapter = _StreamingAdapter(List.filled(1000, 1)),
      );
      addTearDown(downloader.dispose);
      downloader.applyAudience(AudienceMode.general, true);
      var updates = 0;
      final subscription = downloader.updates.listen((_) => updates++);
      addTearDown(subscription.cancel);
      const track = SourceTrack(
        identity: SourceIdentity('japaneseasmr', 'public', '/chunks/'),
        title: 'Chunked recording',
        url: 'https://media.example.org/recording.mp3',
        age: 'general',
      );

      await downloader.download(track);
      await Future<void>.delayed(const Duration(milliseconds: 300));

      expect(downloader.states[track.identity.key]!.progress, 1);
      expect(
        updates,
        lessThan(200),
        reason: 'A 1000-chunk response must not emit 1000 full-screen updates.',
      );
    },
  );
}
