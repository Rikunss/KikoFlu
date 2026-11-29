import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kikoeru_flutter/src/providers/search_history_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'General history is isolated without deleting the legacy R18 history',
    () async {
      SharedPreferences.setMockInitialValues({});
      final adult = SearchHistoryNotifier();
      final general = SearchHistoryNotifier(
        preferenceKey: 'search_history_general_v1',
      );
      addTearDown(adult.dispose);
      addTearDown(general.dispose);
      await Future<void>.delayed(Duration.zero);
      await adult.addHistory(
        keyword: 'restricted fixture',
        displayText: 'restricted fixture',
      );
      await general.addHistory(keyword: 'rain', displayText: 'rain');
      final restoredAdult = SearchHistoryNotifier();
      final restoredGeneral = SearchHistoryNotifier(
        preferenceKey: 'search_history_general_v1',
      );
      addTearDown(restoredAdult.dispose);
      addTearDown(restoredGeneral.dispose);
      await Future<void>.delayed(Duration.zero);
      expect(restoredAdult.state.items.single.keyword, 'restricted fixture');
      expect(restoredGeneral.state.items.single.keyword, 'rain');
    },
  );
}
