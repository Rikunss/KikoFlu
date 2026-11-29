import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kikoeru_flutter/l10n/app_localizations.dart';
import 'package:kikoeru_flutter/src/providers/audio_provider.dart';
import 'package:kikoeru_flutter/src/transcription/transcription_provider.dart';
import 'package:kikoeru_flutter/src/transcription/transcription_screen.dart';
import 'package:kikoeru_flutter/src/transcription/transcription_coordinator.dart';
import 'package:kikoeru_flutter/src/models/audio_track.dart';
import 'package:kikoeru_flutter/src/providers/audience_provider.dart';
import 'package:kikoeru_flutter/src/widgets/content_access_gate.dart';

class _BannerCoordinator extends TranscriptionPlaybackCoordinator {
  _BannerCoordinator(super.ref);
  @override
  Future<void> skip() async {}
}

void main() {
  testWidgets(
    'subtitle skip controls stay visible above a pushed detail route',
    (tester) async {
      final navigator = GlobalKey<NavigatorState>();
      var opened = false;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            transcriptionPlaybackProvider.overrideWith(
              (ref) => _BannerCoordinator(ref),
            ),
            transcriptionPreparationStatusProvider.overrideWith(
              (_) => const TranscriptionPreparationStatus(
                track: AudioTrack(
                  id: 'rain',
                  title: 'Rain',
                  url: 'file:///rain.wav',
                  age: 'general',
                ),
                waiting: true,
              ),
            ),
          ],
          child: MaterialApp(
            navigatorKey: navigator,
            localizationsDelegates: S.localizationsDelegates,
            supportedLocales: S.supportedLocales,
            builder: (context, child) => AudienceScope(
              state: const AudienceState(ready: true),
              child: TranscriptionOverlay(
                onOpen: () => opened = true,
                child: child!,
              ),
            ),
            home: const Scaffold(body: Text('Home')),
          ),
        ),
      );
      navigator.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('Details')),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Details'), findsOneWidget);
      expect(find.text('Play without subtitles'), findsOneWidget);
      await tester.tap(find.text('Local subtitles'));
      expect(opened, isTrue);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('subtitle settings fit a phone at 200 percent text scale', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'asr_mode_v1': 'before'});
    final directory = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('kiko-asr-ui-'),
    ))!;
    addTearDown(() => directory.delete(recursive: true));
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          transcriptionDirectoryProvider.overrideWith((_) async => directory),
          currentTrackProvider.overrideWith((_) => Stream.value(null)),
        ],
        child: MaterialApp(
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: const TranscriptionScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Generate before listening'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
