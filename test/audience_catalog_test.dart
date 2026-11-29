import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoeru_flutter/l10n/app_localizations.dart';
import 'package:kikoeru_flutter/src/models/audience_mode.dart';
import 'package:kikoeru_flutter/src/providers/audience_provider.dart';
import 'package:kikoeru_flutter/src/widgets/content_access_gate.dart';

void main() {
  testWidgets('General filters before restricted cover widgets are built', (
    tester,
  ) async {
    var built = false;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        home: AudienceScope(
          state: const AudienceState(ready: true),
          child: ContentAccessGate(
            age: 'adult',
            builder: (_) {
              built = true;
              return const Text('Restricted cover');
            },
          ),
        ),
      ),
    );
    expect(built, isFalse);
    expect(find.text('Restricted cover'), findsNothing);
  });

  testWidgets('mode updates remove previously visible restricted metadata', (
    tester,
  ) async {
    var state = const AudienceState(mode: AudienceMode.r18, ready: true);
    late StateSetter change;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            change = setState;
            return AudienceScope(
              state: state,
              child: ContentAccessGate(
                age: 'R15',
                builder: (_) => const Text('Restricted title'),
              ),
            );
          },
        ),
      ),
    );
    expect(find.text('Restricted title'), findsOneWidget);
    change(() => state = const AudienceState(ready: true, revision: 1));
    await tester.pump();
    expect(find.text('Restricted title'), findsNothing);
  });

  testWidgets('pending enforcement does not expose even classified content', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: AudienceScope(
          state: AudienceState(switching: true),
          child: ContentAccessGate(age: 'general', builder: allowedBuilder),
        ),
      ),
    );
    expect(find.text('Allowed'), findsNothing);
  });
}

Widget allowedBuilder(BuildContext context) => const Text('Allowed');
