// The service is internal to just_signals, which ships this app.
// ignore_for_file: invalid_use_of_internal_member

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_signals/just_signals.dart';
import 'package:just_signals_devtools_extension/src/graph_view.dart';
import 'package:just_signals_devtools_extension/src/inspector_controller.dart';
import 'package:just_signals_devtools_extension/src/inspector_screen.dart';

import 'support.dart';

/// Shows the inspector in a [size] window, connected to this isolate.
Future<InspectorController> pumpInspector(
  WidgetTester tester, {
  Size size = const Size(1400, 900),
  InspectorTransport? transport,
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final controller = InspectorController(transport ?? LoopbackTransport());
  await tester.pumpWidget(
    MaterialApp(home: InspectorScreen(controller: controller)),
  );
  final started = controller.start();
  await tester.pump();
  await started;
  await tester.pump();
  return controller;
}

/// Ends a test: stops the tab's and the app's timers.
Future<void> finish(WidgetTester tester, InspectorController c) async {
  await tester.pumpWidget(const SizedBox());
  c.dispose();
  InspectorService.reset();
  await tester.pump();
}

/// Lets an update reach the tab and its follow-up calls finish.
Future<void> update(WidgetTester tester) async {
  await tester.pump(
    InspectorService.updateDelay + const Duration(milliseconds: 10),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('wide: list, details, editing, graph and log', (tester) async {
    final hp = Signal(100, debugLabel: 'wide hp');
    final dead = Computed(() => hp.value <= 0, debugLabel: 'wide dead');
    final fx = Effect(() {
      dead.value;
      return null;
    }, debugLabel: 'wide watcher');
    final c = await pumpInspector(tester);
    c.query = 'wide ';
    await tester.pump();

    expect(find.text('Just Signals'), findsOneWidget);
    expect(find.text('wide hp'), findsOneWidget);
    expect(find.text('wide dead'), findsOneWidget);
    expect(find.text('100'), findsOneWidget);
    expect(find.textContaining('Select a signal'), findsOneWidget);

    await tester.tap(find.text('wide hp'));
    await tester.pump();
    await tester.pump();
    expect(c.selectedId, idOf(hp));
    expect(find.text('Value'), findsNWidgets(2), reason: 'column and section');
    expect(find.text('Read by (1)'), findsOneWidget);
    expect(find.widgetWithText(ActionChip, 'wide dead'), findsOneWidget);

    // Edit the value.
    await tester.enterText(find.byType(TextField).last, '0');
    await tester.tap(find.widgetWithText(FilledButton, 'Set'));
    await tester.pump();
    await tester.pump();
    expect(hp.value, 0);
    await update(tester);
    expect(find.text('set'), findsOneWidget, reason: 'logged');
    expect(find.text('computed'), findsOneWidget);
    expect(find.text('ran'), findsOneWidget);

    // A link moves the selection.
    await tester.tap(find.widgetWithText(ActionChip, 'wide dead'));
    await tester.pump();
    await tester.pump();
    expect(c.selectedId, idOf(dead));
    expect(find.text('Recompute'), findsOneWidget);

    // The graph tab.
    await tester.tap(find.text('Graph'));
    await tester.pumpAndSettle();
    expect(find.byType(GraphView), findsOneWidget);
    final graph = find.byType(GraphView);
    expect(
      find.descendant(of: graph, matching: find.text('wide watcher')),
      findsOneWidget,
    );
    await tester.tap(
      find.descendant(of: graph, matching: find.text('wide hp')),
    );
    await tester.pump();
    await tester.pump();
    expect(c.selectedId, idOf(hp));

    fx.dispose();
    await finish(tester, c);
  });

  testWidgets('an effect can be paused and run from its details', (
    tester,
  ) async {
    final s = Signal(0, debugLabel: 'fx source');
    var runs = 0;
    final fx = Effect(() {
      s.value;
      runs++;
      return null;
    }, debugLabel: 'fx under test');
    final c = await pumpInspector(tester);
    c.select(idOf(fx));
    await tester.pump();
    await tester.pump();
    await tester.tap(find.text('Pause'));
    await tester.pump();
    await tester.pump();
    expect(fx.isPaused, isTrue);
    expect(find.text('Resume'), findsOneWidget);
    await tester.tap(find.text('Run now'));
    await tester.pump();
    expect(runs, 2);
    fx.dispose();
    await finish(tester, c);
  });

  testWidgets('a bool is edited with a switch', (tester) async {
    final on = Signal(false, debugLabel: 'sound on');
    final c = await pumpInspector(tester);
    c.select(idOf(on));
    await tester.pump();
    await tester.pump();
    await tester.tap(find.byType(Switch));
    await tester.pump();
    await tester.pump();
    expect(on.value, isTrue);
    await finish(tester, c);
  });

  testWidgets('a refused value is explained', (tester) async {
    final n = Signal(3, debugLabel: 'lives');
    final c = await pumpInspector(tester);
    c.select(idOf(n));
    await tester.pump();
    await tester.pump();
    await tester.enterText(find.byType(TextField).last, '2.5');
    await tester.tap(find.widgetWithText(FilledButton, 'Set'));
    await tester.pump();
    expect(find.text('Not a whole number'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'null'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Signal<int> cannot hold null'), findsOneWidget);
    expect(n.value, 3);
    await finish(tester, c);
  });

  testWidgets('narrow: tabs, and choosing a row shows its details', (
    tester,
  ) async {
    final s = Signal('hi', debugLabel: 'narrow greeting');
    final c = await pumpInspector(tester, size: const Size(600, 800));
    c.query = 'narrow';
    await tester.pump();
    expect(find.widgetWithText(Tab, 'Signals'), findsOneWidget);
    expect(find.widgetWithText(Tab, 'Log'), findsOneWidget);
    await tester.tap(find.text('narrow greeting'));
    await tester.pumpAndSettle();
    expect(find.text('Value'), findsOneWidget);
    expect(find.text('"hi"'), findsWidgets);
    s.value = 'bye';
    await update(tester);
    await tester.tap(find.widgetWithText(Tab, 'Log'));
    await tester.pumpAndSettle();
    expect(find.text('"bye"'), findsOneWidget);
    await finish(tester, c);
  });

  testWidgets('filters, sort menu and theme switch', (tester) async {
    Signal(1, debugLabel: 'filter a');
    final c = await pumpInspector(tester);
    await tester.enterText(find.byType(TextField).first, 'filter a');
    await tester.pump();
    expect(c.query, 'filter a');
    expect(find.text('filter a'), findsWidgets);
    await tester.tap(find.widgetWithText(FilterChip, 'Signals'));
    await tester.pump();
    expect(find.text('Nothing matches the filters.'), findsOneWidget);
    await tester.tap(find.text('Creation order'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Name').last);
    await tester.pumpAndSettle();
    expect(c.sort, NodeSort.name);
    final dark = Theme.of(tester.element(find.text('Just Signals')));
    expect(dark.brightness, Brightness.dark);
    await tester.tap(find.byTooltip('Light theme'));
    await tester.pump();
    final light = Theme.of(tester.element(find.text('Just Signals')));
    expect(light.brightness, Brightness.light);
    await finish(tester, c);
  });

  testWidgets('an app speaking another protocol gets a message', (
    tester,
  ) async {
    final c = await pumpInspector(
      tester,
      transport: FixedTransport({'ok': true, 'protocol': 99}),
    );
    expect(find.text('Not connected'), findsOneWidget);
    expect(find.textContaining('protocol 99'), findsOneWidget);
    await finish(tester, c);
  });

  test('the graph layout puts reads left and readers right', () {
    NodeSummary n(int id) => NodeSummary(
      id: id,
      kind: NodeKind.computed,
      type: 'Computed<int>',
      label: 'n$id',
      status: NodeStatus.fresh,
    );
    final layout = GraphLayout.of(
      GraphSlice(
        focus: 2,
        nodes: [
          (node: n(2), depth: 0),
          (node: n(1), depth: -1),
          (node: n(3), depth: 1),
          (node: n(4), depth: 1),
        ],
        edges: const [(1, 2), (2, 3), (2, 4)],
      ),
    );
    final r = layout.rects;
    expect(r[1]!.left, lessThan(r[2]!.left));
    expect(r[2]!.left, lessThan(r[3]!.left));
    expect(r[3]!.left, r[4]!.left);
    expect(r[3]!.top, lessThan(r[4]!.top));
    // The single nodes sit level with the middle of the column of two.
    expect(
      r[2]!.center.dy,
      closeTo((r[3]!.center.dy + r[4]!.center.dy) / 2, 0.01),
    );
    expect(layout.size.width, greaterThan(r[4]!.right));
  });
}
