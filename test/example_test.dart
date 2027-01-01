import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../example/example.dart';

void main() {
  testWidgets('the example app works', (tester) async {
    await tester.pumpWidget(const ExampleApp());
    expect(find.text('Count: 0'), findsOneWidget);
    expect(find.text('0 x 2 = 0'), findsOneWidget);
    expect(find.text('Even'), findsOneWidget);
    expect(find.text('Player: Ada'), findsOneWidget);
    expect(find.text('Greeting: not loaded'), findsOneWidget);

    await tester.tap(find.text('+1'));
    await tester.pump();
    expect(find.text('Count: 1'), findsOneWidget);
    expect(find.text('1 x 2 = 2'), findsOneWidget);
    expect(find.text('Odd'), findsOneWidget);

    await tester.tap(find.text('+1 and +10 score'));
    await tester.pump();
    expect(find.text('Count: 2'), findsOneWidget);
    expect(find.text('Score: 10'), findsOneWidget);

    await tester.tap(find.text('Rename'));
    await tester.pump();
    expect(find.text('Player: Grace'), findsOneWidget);

    await tester.tap(find.text('Load greeting'));
    await tester.pump();
    expect(find.text('Greeting: ...'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Greeting: Hello, Grace!'), findsOneWidget);

    // Unmounting disposes the store.
    await tester.pumpWidget(const SizedBox());
  });
}
