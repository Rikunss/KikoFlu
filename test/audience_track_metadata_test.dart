import 'package:flutter_test/flutter_test.dart';
import 'package:kikoeru_flutter/src/models/audio_track.dart';
import 'package:kikoeru_flutter/src/models/work.dart';
import 'package:kikoeru_flutter/src/services/audio_playback_plan_builder.dart';

void main() {
  test('playback plans carry the work rating into every queue entry', () async {
    final files = [
      {'type': 'audio', 'title': 'one.mp3', 'hash': 'one'},
      {'type': 'audio', 'title': 'two.mp3', 'hash': 'two'},
    ];
    final plan = await const AudioPlaybackPlanBuilder().build(
      fileTree: files,
      parentPath: '',
      selectedFile: files.first,
      resolveUrl: (file) async => 'https://example.test/${file['hash']}',
      work: const Work(id: 42, title: 'Work', age: 'general'),
      unknownTitle: 'Unknown',
    );
    expect(plan.queue!.tracks.map((track) => track.age), [
      'general',
      'general',
    ]);
  });

  test(
    'track persistence preserves rating and legacy records stay unknown',
    () {
      const track = AudioTrack(
        id: 'one',
        title: 'One',
        url: 'file:///one.mp3',
        age: 'adult',
      );
      expect(AudioTrack.fromJson(track.toJson()).age, 'adult');
      expect(track.copyWith(url: 'file:///two.mp3').age, 'adult');
      expect(
        AudioTrack.fromJson(const {
          'id': 'old',
          'title': 'Old',
          'url': 'file:///old.mp3',
        }).age,
        isNull,
      );
    },
  );
}
