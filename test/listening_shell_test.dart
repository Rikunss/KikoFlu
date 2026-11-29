import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoeru_flutter/l10n/app_localizations.dart';
import 'package:kikoeru_flutter/src/models/audience_mode.dart';
import 'package:kikoeru_flutter/src/theme/listening_theme.dart';
import 'package:kikoeru_flutter/src/widgets/listening_shell.dart';

void main() {
  for (final size in [
    const Size(390, 844),
    const Size(900, 700),
    const Size(1440, 900),
  ]) {
    testWidgets('navigation and player stay reachable at $size', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      ListeningDestination? selected;
      var settingsOpened = false;
      String? query, submitted;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          theme: buildListeningTheme(AudienceMode.r18, const Locale('en')),
          home: ListeningShell(
            destination: ListeningDestination.home,
            onDestinationChanged: (value) => selected = value,
            onOpenSettings: () => settingsOpened = true,
            onSearchChanged: (value) => query = value,
            onSearchSubmitted: (value) => submitted = value,
            body: const Text('Catalog'),
            audienceControl: const Text('R18'),
            player: const SizedBox(height: 64, child: Text('Current track')),
            rightPanel: const Text('Timed subtitles'),
          ),
        ),
      );
      if (size.width >= 840) {
        expect(find.byType(TextField), findsOneWidget);
        await tester.enterText(find.byType(TextField), 'quiet rain');
        expect(query, 'quiet rain');
        await tester.testTextInput.receiveAction(TextInputAction.search);
        expect(submitted, 'quiet rain');
      }
      await tester.tap(find.text('Your Library').first);
      expect(selected, ListeningDestination.library);
      await tester.tap(find.byTooltip('Settings').first);
      expect(settingsOpened, isTrue);
      expect(find.text('Current track'), findsOneWidget);
      expect(
        find.text('Timed subtitles'),
        size.width >= 1200 ? findsOneWidget : findsNothing,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('phone layout handles 200 percent text without overflow', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        theme: buildListeningTheme(AudienceMode.general, const Locale('ja')),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: ListeningShell(
          destination: ListeningDestination.home,
          onDestinationChanged: (_) {},
          onOpenSettings: () {},
          audienceControl: const Text('General'),
          body: const SingleChildScrollView(child: Text('雨の音と静かな夜をゆっくり楽しむ')),
        ),
      ),
    );
    expect(find.text('Your Library'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
