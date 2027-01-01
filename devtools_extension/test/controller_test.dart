// The service is internal to just_signals, which ships this app.
// ignore_for_file: invalid_use_of_internal_member

import 'package:flutter_test/flutter_test.dart';
import 'package:just_signals/just_signals.dart';
import 'package:just_signals_devtools_extension/src/inspector_controller.dart';

import 'support.dart';

/// Lets the loopback calls and their replies finish.
Future<void> settle() => pumpEventQueue(times: 50);

Future<InspectorController> started() async {
  final controller = InspectorController(LoopbackTransport());
  addTearDown(controller.dispose);
  await controller.start();
  expect(controller.failure, isNull);
  expect(controller.isReady, isTrue);
  return controller;
}

void main() {
  tearDown(InspectorService.reset);

  test('lists what the app has', () async {
    final hp = Signal(100, debugLabel: 'hp');
    final dead = Computed(() => hp.value <= 0, debugLabel: 'dead');
    dead.value;
    final c = await started();
    expect(c.node(idOf(hp))!.value, '100');
    expect(c.node(idOf(dead))!.status, NodeStatus.lazy);
    expect(c.appVersion, inspectorPackageVersion);
    expect(c.count(NodeKind.signal), greaterThanOrEqualTo(1));
  });

  test('follows changes, and highlights what changed', () async {
    final c = await started();
    final score = Signal(0, debugLabel: 'score');
    InspectorService.flush();
    expect(c.node(idOf(score)), isNotNull, reason: 'added');
    score.value = 10;
    InspectorService.flush();
    expect(c.node(idOf(score))!.value, '10');
    expect(c.pulseOf(idOf(score)), isNotNull);
    expect(c.log.last.label, 'score');
    expect(c.log.last.value, '10');
    final id = idOf(score);
    score.dispose();
    InspectorService.flush();
    expect(c.node(id), isNull);
  });

  test('the highlight fades', () async {
    final c = await started();
    var now = 1000;
    c.now = () => now;
    final s = Signal(0);
    InspectorService.flush();
    s.value = 1;
    InspectorService.flush();
    expect(c.pulseOf(idOf(s)), 0);
    now += 750;
    expect(c.pulseOf(idOf(s)), 0.5);
    now += 750;
    expect(c.pulseOf(idOf(s)), isNull);
  });

  test('filters and sorts', () async {
    final c = await started();
    final apple = Signal(1, debugLabel: 'zz apple');
    final pear = Signal(2, debugLabel: 'zz pear');
    final fx = Effect(() {
      pear.value;
      return null;
    }, debugLabel: 'zz eat');
    pear.value = 3;
    pear.value = 4;
    InspectorService.flush();

    c.query = 'zz ';
    expect(c.visible.map((n) => n.label), ['zz apple', 'zz pear', 'zz eat']);
    c.sort = NodeSort.name;
    expect(c.visible.map((n) => n.label), ['zz apple', 'zz eat', 'zz pear']);
    c.sort = NodeSort.changes;
    expect(c.visible.first.label, 'zz eat', reason: '3 runs beat 2 changes');
    c.toggleKind(NodeKind.effect);
    expect(c.visible.map((n) => n.label), ['zz pear', 'zz apple']);
    c.hideUnused = true;
    expect(c.visible.map((n) => n.label), ['zz pear']);
    c.query = '#${idOf(apple)}';
    c.hideUnused = false;
    expect(c.visible.single.label, 'zz apple');
    c.query = '"4"';
    expect(c.visible, isEmpty, reason: 'values are matched as shown: 4');
    fx.dispose();
  });

  test('selecting loads details and the graph, and follows changes', () async {
    final c = await started();
    final a = Signal(1, debugLabel: 'a');
    final b = Computed(() => a.value * 2, debugLabel: 'b');
    final fx = Effect(() {
      b.value;
      return null;
    }, debugLabel: 'fx');
    InspectorService.flush();

    c.select(idOf(b));
    await settle();
    expect(c.details!.summary.label, 'b');
    expect(c.details!.sources.single.label, 'a');
    expect(c.details!.targets.single.label, 'fx');
    expect(c.graph!.nodes, hasLength(3));

    a.value = 5;
    InspectorService.flush();
    await settle();
    expect(c.details!.fullValue, '10');

    c.graphDepth = 1;
    await settle();
    expect(c.graph!.nodes, hasLength(3));

    fx.dispose();
    b.dispose();
    InspectorService.flush();
    await settle();
    expect(c.selectedGone, isTrue);
  });

  test('sets values and runs actions', () async {
    final c = await started();
    final speed = Signal(1.5, debugLabel: 'speed');
    var runs = 0;
    final fx = Effect(() {
      speed.value;
      runs++;
      return null;
    });
    InspectorService.flush();

    await c.setValue(idOf(speed), EditType.doubleValue, 4);
    expect(speed.value, 4.0);
    expect(c.node(idOf(speed))!.value, '4.0');

    await c.setValue(idOf(speed), EditType.stringValue, 'fast');
    expect(c.notice, 'Signal<double> cannot hold a String');
    c.clearNotice();
    expect(c.notice, isNull);

    await c.notifyNode(idOf(speed));
    expect(runs, 3, reason: 'the set and the notify');
    await c.runEffect(idOf(fx));
    expect(runs, 4);
    await c.setPaused(idOf(fx), true);
    expect(c.node(idOf(fx))!.status, NodeStatus.paused);
    speed.value = 9;
    expect(runs, 4);
    await c.setPaused(idOf(fx), false);
    expect(runs, 5);
  });

  test('logging can be paused, and the log cleared', () async {
    final c = await started();
    final s = Signal(0);
    await c.setLogging(false);
    expect(c.logging, isFalse);
    s.value = 1;
    InspectorService.flush();
    expect(c.log, isEmpty);
    await c.setLogging(true);
    s.value = 2;
    InspectorService.flush();
    expect(c.log, isNotEmpty);
    c.clearLog();
    expect(c.log, isEmpty);
  });

  test('the log keeps the latest entries and counts dropped ones', () async {
    final c = await started();
    c.apply(
      InspectorUpdate(
        log: [
          for (var i = 0; i < InspectorController.logLimit + 10; i++)
            LogEntry(time: i, id: 1, label: 'x', kind: LogKind.set),
        ],
        dropped: 7,
      ),
    );
    expect(c.log, hasLength(InspectorController.logLimit));
    expect(c.log.first.time, 10);
    expect(c.visibleLog.first.time, InspectorController.logLimit + 9);
    expect(c.dropped, 7);
  });

  test('the log can show only the selected node', () async {
    final c = await started();
    final a = Signal(0, debugLabel: 'a');
    final b = Signal(0, debugLabel: 'b');
    InspectorService.flush();
    a.value = 1;
    b.value = 1;
    InspectorService.flush();
    c.select(idOf(a));
    c.logSelectedOnly = true;
    expect(c.visibleLog.map((e) => e.label), ['a']);
  });

  test('an app speaking another protocol is refused', () async {
    final c = InspectorController(
      FixedTransport({'ok': true, 'protocol': 99, 'version': '9.0.0'}),
    );
    addTearDown(c.dispose);
    await c.start();
    expect(c.failure, contains('protocol 99'));
    expect(c.isReady, isFalse);
  });

  test('closing the tab disconnects it', () async {
    final c = InspectorController(LoopbackTransport());
    await c.start();
    expect(InspectorService.isWatching, isTrue);
    c.dispose();
    await settle();
    expect(InspectorService.isWatching, isFalse);
  });
}
