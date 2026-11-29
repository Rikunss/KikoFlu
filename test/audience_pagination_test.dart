import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoeru_flutter/src/widgets/virtualized_sliver_collection.dart';

void main() {
  testWidgets('filtered pages can advance repeatedly without visible items', (
    tester,
  ) async {
    var sourcePage = 1;
    var requests = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => VirtualizedSliverCollection<int>(
              items: const [],
              itemId: (item) => item,
              itemBuilder: (_, item, __) => Text('$item'),
              loadMoreKey: sourcePage,
              hasMore: sourcePage < 4,
              onLoadMore: () async {
                requests++;
                setState(() => sourcePage++);
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(requests, 3);
    await tester.pump();
    expect(requests, 3);
  });
}
