import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kikoeru_flutter/l10n/app_localizations.dart';
import 'package:kikoeru_flutter/src/providers/audience_provider.dart';
import 'package:kikoeru_flutter/src/providers/audio_provider.dart';
import 'package:kikoeru_flutter/src/providers/lyric_provider.dart';
import 'package:kikoeru_flutter/src/services/audience_mode_store.dart';
import 'package:kikoeru_flutter/src/sources/source_connector.dart';
import 'package:kikoeru_flutter/src/sources/source_detail_screen.dart';
import 'package:kikoeru_flutter/src/sources/source_library.dart';
import 'package:kikoeru_flutter/src/sources/source_models.dart';
import 'package:kikoeru_flutter/src/sources/source_providers.dart';
import 'package:kikoeru_flutter/src/widgets/content_access_gate.dart';

class _Source implements SourceConnector {
  _Source(this.id, this.result);
  @override
  final String id;
  final Future<SourceDetails> result;
  @override
  String get name => id;
  @override
  Future<SourceDetails> details(SourceWork work) => result;
  @override
  Future<SourcePage> browse(SourceQuery query, {String? cursor}) async =>
      const SourcePage([]);
}

class _Audience extends AudienceNotifier {
  _Audience()
    : super(store: AudienceModeStore(), applyRuntimeMode: (_) async {}) {
    state = const AudienceState(ready: true);
  }
}

class _Library extends SourceLibrary {
  _Library(super.directory);
  @override
  Future<void> remember(SourceDetails details) async {}
  @override
  Future<String?> localPath(SourceTrack track) async => null;
}

void main() {
  testWidgets(
    'a stale restricted detail can be refreshed and left in General',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      const stale = SourceWork(
        identity: SourceIdentity(
          'asmr18',
          'https://asmr18.fans',
          '/allages/one/',
        ),
        title: 'Rain',
        pageUrl: 'https://asmr18.fans/allages/one/',
        age: 'r18',
      );
      const fresh = SourceWork(
        identity: SourceIdentity(
          'asmr18',
          'https://asmr18.fans',
          '/allages/one/',
        ),
        title: 'Rain',
        pageUrl: 'https://asmr18.fans/allages/one/',
        age: 'general',
      );
      const track = SourceTrack(
        identity: SourceIdentity('asmr18', 'https://asmr18.fans', 'track'),
        title: '01 Rain.mp3',
        url: 'https://example.org/rain.mp3',
        age: 'general',
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            audienceProvider.overrideWith((_) => _Audience()),
            sourceConnectorsProvider.overrideWithValue([
              _Source(
                'asmr18',
                Future.value(const SourceDetails(fresh, [track])),
              ),
            ]),
            sourceLibraryProvider.overrideWith(
              (_) async => _Library(Directory.systemTemp),
            ),
            currentTrackProvider.overrideWith((_) => Stream.value(null)),
            lyricAutoLoaderProvider.overrideWith((_) {}),
          ],
          child: MaterialApp(
            localizationsDelegates: S.localizationsDelegates,
            supportedLocales: S.supportedLocales,
            builder: (_, child) => AudienceScope(
              state: const AudienceState(ready: true),
              child: child!,
            ),
            home: const SourceDetailScreen(
              work: stale,
              saved: SourceDetails(stale, []),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Retry'), findsOneWidget);
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('01 Rain.mp3'), findsOneWidget);
      expect(find.text('Resource Files'), findsOneWidget);
      expect(find.byType(ContentUnavailableScreen), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  for (final source in ['japaneseasmr', 'asmr18']) {
    testWidgets(
      '$source detail response after leaving does not use disposed ref',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final directory = Directory.systemTemp.createTempSync('kiko-detail-');
        addTearDown(() => directory.deleteSync(recursive: true));
        final result = Completer<SourceDetails>();
        final work = SourceWork(
          identity: SourceIdentity(source, 'https://example.org', 'one'),
          title: 'Rain',
          pageUrl: 'https://example.org/one',
          age: 'general',
        );
        final container = ProviderContainer(
          overrides: [
            audienceProvider.overrideWith((_) => _Audience()),
            sourceConnectorsProvider.overrideWithValue([
              _Source(source, result.future),
            ]),
            sourceLibraryProvider.overrideWith(
              (_) async => SourceLibrary(directory),
            ),
            currentTrackProvider.overrideWith((_) => Stream.value(null)),
            lyricAutoLoaderProvider.overrideWith((_) {}),
          ],
        );
        addTearDown(container.dispose);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              localizationsDelegates: S.localizationsDelegates,
              supportedLocales: S.supportedLocales,
              builder: (_, child) => AudienceScope(
                state: const AudienceState(ready: true),
                child: child!,
              ),
              home: Builder(
                builder: (context) => Scaffold(
                  body: TextButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => SourceDetailScreen(work: work),
                      ),
                    ),
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pageBack();
        await tester.pumpAndSettle();
        result.complete(SourceDetails(work, const []));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(container.read(sourceLibraryRevisionProvider), 0);
      },
    );
  }
}
