import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kikoeru_flutter/l10n/app_localizations.dart';
import 'package:kikoeru_flutter/src/models/audio_track.dart';
import 'package:kikoeru_flutter/src/models/audience_mode.dart';
import 'package:kikoeru_flutter/src/models/history_record.dart';
import 'package:kikoeru_flutter/src/models/work.dart';
import 'package:kikoeru_flutter/src/providers/audio_provider.dart';
import 'package:kikoeru_flutter/src/providers/audience_provider.dart';
import 'package:kikoeru_flutter/src/providers/auth_provider.dart';
import 'package:kikoeru_flutter/src/providers/history_provider.dart';
import 'package:kikoeru_flutter/src/providers/lyric_provider.dart';
import 'package:kikoeru_flutter/src/providers/works_provider.dart';
import 'package:kikoeru_flutter/src/screens/listening_home_screen.dart';
import 'package:kikoeru_flutter/src/theme/listening_theme.dart';
import 'package:kikoeru_flutter/src/widgets/content_access_gate.dart';
import 'package:kikoeru_flutter/src/widgets/listening_player.dart';
import 'package:kikoeru_flutter/src/widgets/listening_shell.dart';

const _work = Work(
  id: 1,
  title: '雨の音と静かな夜をゆっくり楽しむ',
  name: 'Example creator',
  age: 'general',
);
const _adult = Work(id: 2, title: 'Restricted fixture', age: 'adult');
const _track = AudioTrack(
  id: 'track',
  title: '雨の音と静かな夜をゆっくり楽しむ',
  artist: 'Example creator',
  url: 'file:///fixture.mp3',
  age: 'general',
);

class _Auth extends StateNotifier<AuthState> implements AuthNotifier {
  _Auth(bool online) : super(AuthState(isLoggedIn: online));
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Works extends StateNotifier<WorksState> implements WorksNotifier {
  _Works()
    : super(
        WorksState(
          modeStates: const {
            DisplayMode.all: WorksModeSnapshot(works: [_work, _adult]),
          },
        ),
      );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _History extends StateNotifier<HistoryState> implements HistoryNotifier {
  _History()
    : super(
        HistoryState(
          records: [HistoryRecord(work: _work, lastPlayedTime: DateTime(2026))],
        ),
      );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Audio extends StateNotifier<AudioPlayerState>
    implements AudioPlayerController {
  _Audio() : super(const AudioPlayerState());
  int pauses = 0;
  @override
  Future<void> pause() async {
    pauses++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    if (const bool.fromEnvironment('KIKOFLU_CAPTURE')) {
      for (final font in {
        'Microsoft YaHei': 'C:/Windows/Fonts/msyh.ttc',
        'MaterialIcons':
            '../flutter/bin/cache/dart-sdk/bin/resources/devtools/assets/fonts/MaterialIcons-Regular.otf',
      }.entries) {
        final loader = FontLoader(font.key)
          ..addFont(File(font.value).readAsBytes().then(ByteData.sublistView));
        await loader.load();
      }
    }
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets('offline library entry is available without an account', (tester) async {
    var opened = false;
    await tester.pumpWidget(ProviderScope(overrides: [
      authProvider.overrideWith((_) => _Auth(false)),
      worksProvider.overrideWith((_) => _Works()),
      historyProvider.overrideWith((_) => _History()),
    ], child: MaterialApp(
      locale: const Locale('en'), supportedLocales: S.supportedLocales,
      localizationsDelegates: S.localizationsDelegates,
      theme: buildListeningTheme(AudienceMode.general, const Locale('en')),
      home: AudienceScope(state: const AudienceState(ready: true),
        child: Scaffold(body: ListeningHomeScreen(onOpenLibrary: () => opened = true))),
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open offline library'));
    expect(opened, isTrue);
    expect(find.text('Login'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  for (final size in [
    const Size(390, 844),
    const Size(900, 700),
    const Size(1440, 900),
  ]) {
    for (final mode in AudienceMode.values) {
      testWidgets(
        'real home and player remain usable at $size in $mode with large text',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final audio = _Audio();
          var libraryOpened = false;
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                authProvider.overrideWith((_) => _Auth(true)),
                worksProvider.overrideWith((_) => _Works()),
                historyProvider.overrideWith((_) => _History()),
                audioPlayerControllerProvider.overrideWith((_) => audio),
                currentTrackProvider.overrideWith((_) => Stream.value(_track)),
                positionProvider.overrideWith(
                  (_) => Stream.value(const Duration(minutes: 4)),
                ),
                durationProvider.overrideWith(
                  (_) => Stream.value(const Duration(minutes: 28)),
                ),
                queueProvider.overrideWith((_) => Stream.value([_track])),
                isTrackLoadingProvider.overrideWith((_) => Stream.value(false)),
                isPlayingProvider.overrideWithValue(true),
                canSkipNextProvider.overrideWithValue(false),
                lyricAutoLoaderProvider.overrideWith((_) {}),
              ],
              child: MaterialApp(
                locale: const Locale('en'),
                supportedLocales: S.supportedLocales,
                localizationsDelegates: S.localizationsDelegates,
                theme: buildListeningTheme(mode, const Locale('en')),
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    textScaler: TextScaler.linear(
                      double.parse(
                        const String.fromEnvironment(
                          'KIKOFLU_TEXT_SCALE',
                          defaultValue: '2',
                        ),
                      ),
                    ),
                  ),
                  child: child!,
                ),
                home: AudienceScope(
                  state: AudienceState(mode: mode, ready: true),
                  child: RepaintBoundary(
                    key: const ValueKey('preview'),
                    child: ListeningShell(
                      destination: ListeningDestination.home,
                      onDestinationChanged: (_) {},
                      onOpenSettings: () {},
                      audienceControl: OutlinedButton(
                        onPressed: () {},
                        child: Text(
                          mode == AudienceMode.general ? 'General' : 'R18',
                        ),
                      ),
                      body: ListeningHomeScreen(
                        onOpenLibrary: () => libraryOpened = true,
                      ),
                      player: const ListeningPlayer(),
                      rightPanel: const ListeningNowPlayingPanel(),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          if (mode == AudienceMode.general) {
            expect(find.text('Restricted fixture'), findsNothing);
          }
          await tester.tap(find.byTooltip('Pause').first);
          expect(audio.pauses, 1);
          await tester.tap(find.text('Open offline library'));
          expect(libraryOpened, isTrue);
          await tester.pumpAndSettle();
          if (const bool.fromEnvironment('KIKOFLU_CAPTURE')) {
            await tester.runAsync(() async {
              final boundary = tester.renderObject<RenderRepaintBoundary>(
                find.byKey(const ValueKey('preview')),
              );
              final picture = await boundary.toImage();
              final bytes = await picture.toByteData(
                format: ui.ImageByteFormat.png,
              );
              final directory = Directory('docs/implementation/previews');
              await directory.create(recursive: true);
              await File(
                '${directory.path}/${mode.name}-${size.width.toInt()}.png',
              ).writeAsBytes(bytes!.buffer.asUint8List());
              picture.dispose();
            });
          }
        },
      );
    }
  }
}
