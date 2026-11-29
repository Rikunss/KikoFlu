import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kikoeru_flutter/l10n/app_localizations.dart';
import 'package:kikoeru_flutter/src/sources/source_models.dart';
import 'package:kikoeru_flutter/src/sources/source_connector.dart';
import 'package:kikoeru_flutter/src/sources/source_providers.dart';
import 'package:kikoeru_flutter/src/sources/source_catalog_screen.dart';
import 'source_catalog_test.dart' show FakeSource, work;

void main() {
  testWidgets(
    'combined source view shows safe works, independent errors and source filters',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final sources = <SourceConnector>[
        FakeSource(
          'japaneseasmr',
          (_) async => SourcePage([
            work('japaneseasmr', 'safe'),
            work('japaneseasmr', 'adult', age: 'r18'),
          ]),
        ),
        FakeSource(
          'asmr18',
          (_) async => throw StateError('Temporarily offline'),
        ),
      ];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [sourceConnectorsProvider.overrideWithValue(sources)],
          child: const MaterialApp(
            localizationsDelegates: S.localizationsDelegates,
            supportedLocales: S.supportedLocales,
            home: Scaffold(body: SourceCatalogScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Quiet rain'), findsOneWidget);
      expect(find.textContaining('Temporarily offline'), findsOneWidget);
      expect(find.byType(FilterChip), findsNWidgets(3));
      expect(find.text('ASMRchive'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilterChip, 'JapaneseASMR'));
      await tester.pumpAndSettle();
      expect(find.text('Quiet rain'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
