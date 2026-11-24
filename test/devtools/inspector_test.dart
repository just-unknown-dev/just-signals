// The app's side of the DevTools tab: the registry, the service's calls and
// the updates it posts, all through JSON as the tab sees them.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_signals/just_signals.dart';
import 'package:just_signals/src/core/reactive.dart' show InspectorService;
import 'package:just_signals/src/devtools/inspector_wire.dart';

/// Calls [method] as the tab does: arguments and reply through JSON.
Future<Map<String, Object?>> call(
  String method, [
  Map<String, Object?> args = const {},
]) async {
  final reply = await InspectorService.handle(
    method,
    jsonDecode(jsonEncode(args)) as Map<String, Object?>,
  );
  return jsonDecode(jsonEncode(reply)) as Map<String, Object?>;
}

/// Calls [method] and returns the reply, failing on an error reply.
Future<Map<String, Object?>> ok(
  String method, [
  Map<String, Object?> args = const {},
]) async {
  final reply = await call(method, args);
  expect(reply['ok'], isTrue, reason: '$method: ${reply['error']}');
  return reply;
}

int idOf(Object node) => InspectorService.debugIdOf(node);

Future<NodeSummary> summaryOf(Object node) async {
  final nodes = (await ok('list'))['nodes'] as List;
  final id = idOf(node);
  final json = nodes.cast<Map<String, Object?>>().firstWhere(
    (n) => n['id'] == id,
  );
  return NodeSummary.fromJson(json);
}

Future<NodeDetails> detailsOf(Object node) async {
  final reply = await ok('details', {'id': idOf(node)});
  return NodeDetails.fromJson(
    (reply['details'] as Map).cast<String, Object?>(),
  );
}

/// Connects a tab and collects the updates the app posts.
class Tab {
  Tab._(this.session);

  final String session;
  final List<InspectorUpdate> updates = [];

  static Future<Tab> connect() async {
    final reply = await ok('connect');
    expect(reply['protocol'], inspectorProtocol);
    final tab = Tab._(reply['session']! as String);
    final sub = InspectorService.events.listen((event) {
      expect(event.$1, inspectorUpdateEvent);
      tab.updates.add(
        InspectorUpdate.fromJson(
          jsonDecode(jsonEncode(event.$2)) as Map<String, Object?>,
        ),
      );
    });
    addTearDown(sub.cancel);
    return tab;
  }

  /// Sends what the app gathered and returns it.
  InspectorUpdate take() {
    updates.clear();
    InspectorService.flush();
    return updates.isEmpty ? const InspectorUpdate() : updates.single;
  }
}

void main() {
  tearDown(InspectorService.reset);

  group('listing', () {
    test('lists signals, computeds and effects with their values', () async {
      final count = Signal(2, debugLabel: 'count');
      final doubled = Computed(() => count.value * 2, debugLabel: 'doubled');
      final fx = Effect(() {
        doubled.value;
        return null;
      }, debugLabel: 'fx');

      final s = await summaryOf(count);
      expect(s.kind, NodeKind.signal);
      expect(s.label, 'count');
      expect(s.type, 'Signal<int>');
      expect(s.value, '2');
      expect(s.valueType, 'int');
      expect(s.status, NodeStatus.watched);
      expect(s.targets, 1);
      expect(s.editable, isTrue);

      final c = await summaryOf(doubled);
      expect(c.kind, NodeKind.computed);
      expect(c.value, '4');
      expect(c.status, NodeStatus.fresh);
      expect(c.sources, 1);
      expect(c.targets, 1);
      expect(c.editable, isFalse);

      final e = await summaryOf(fx);
      expect(e.kind, NodeKind.effect);
      expect(e.label, 'fx');
      expect(e.status, NodeStatus.active);
      expect(e.sources, 1);
    });

    test('computed states: unread, lazy, error', () async {
      final s = Signal(1);
      final c = Computed(() {
        if (s.value < 0) throw StateError('negative');
        return s.value;
      });
      expect((await summaryOf(c)).status, NodeStatus.unread);
      c.value;
      expect((await summaryOf(c)).status, NodeStatus.lazy);
      s.value = -1;
      expect(() => c.value, throwsStateError);
      final failed = await summaryOf(c);
      expect(failed.status, NodeStatus.error);
      expect(failed.value, contains('negative'));
    });

    test('an unused signal and its scope', () async {
      late Signal<String> name;
      final scope = SignalScope(debugLabel: 'menu');
      scope.run(() => name = Signal('Ada'));
      final s = await summaryOf(name);
      expect(s.status, NodeStatus.unused);
      expect(s.isUnused, isTrue);
      expect(s.scope, 'menu');
      expect(s.value, '"Ada"');
      scope.dispose();
    });

    test('disposed nodes leave the list', () async {
      final s = Signal(0);
      final id = idOf(s);
      s.dispose();
      final nodes = (await ok('list'))['nodes'] as List;
      expect(nodes.any((n) => (n as Map)['id'] == id), isFalse);
      expect((await call('details', {'id': id}))['details'], isNull);
    });

    test('nothing is listed while SignalsDevTools.enabled is false', () async {
      SignalsDevTools.enabled = false;
      addTearDown(() => SignalsDevTools.enabled = true);
      final before = ((await ok('list'))['nodes'] as List).length;
      final hidden = Signal(1);
      final after = ((await ok('list'))['nodes'] as List).length;
      expect(after, before);
      hidden.dispose();
    });
  });

  group('updates', () {
    test('nothing is gathered until a tab connects', () async {
      final s = Signal(0);
      s.value = 1;
      expect(InspectorService.isWatching, isFalse);
      final tab = await Tab.connect();
      expect(tab.take().isEmpty, isTrue);
      s.value = 2;
      expect(tab.take().changed.single.value, '2');
    });

    test('writes, computeds and effects are logged in order', () async {
      final tab = await Tab.connect();
      final hp = Signal(100, debugLabel: 'hp');
      final dead = Computed(() => hp.value <= 0, debugLabel: 'dead');
      final seen = <bool>[];
      Effect(() {
        seen.add(dead.value);
        return null;
      }, debugLabel: 'watcher');
      tab.take();

      hp.value = 0;
      final update = tab.take();
      expect(
        [for (final e in update.log) (e.kind, e.label, e.value)],
        [
          (LogKind.set, 'hp', '0'),
          (LogKind.computed, 'dead', 'true'),
          (LogKind.effect, 'watcher', null),
        ],
      );
      expect(update.log.last.micros, greaterThanOrEqualTo(0));
      final changed = {for (final n in update.changed) n.label: n};
      expect(changed['hp']!.value, '0');
      expect(changed['dead']!.value, 'true');
      expect(changed['watcher']!.runs, 2, reason: 'its first run counts');
    });

    test(
      'a computed recomputing to the same value is counted, not logged',
      () async {
        final tab = await Tab.connect();
        final n = Signal(2);
        final even = Computed(() => n.value.isEven, debugLabel: 'even');
        even.addListener(() {});
        tab.take();
        n.value = 4;
        final update = tab.take();
        expect(update.log.map((e) => e.label), isNot(contains('even')));
        // Once for the listener, once for the change.
        expect(update.changed.firstWhere((s) => s.label == 'even').runs, 2);
      },
    );

    test('silent writes and rollbacks are logged', () async {
      final tab = await Tab.connect();
      final s = Signal(1, debugLabel: 's');
      tab.take();
      s.setSilent(5);
      expect(
        () => transaction(() {
          s.value = 9;
          throw Exception('abandon');
        }),
        throwsException,
      );
      expect(
        [for (final e in tab.take().log) (e.kind, e.value)],
        [(LogKind.silent, '5'), (LogKind.set, '9'), (LogKind.rollback, '5')],
      );
    });

    test('computed errors are logged', () async {
      final tab = await Tab.connect();
      final s = Signal(1);
      final c = Computed(() => s.value > 1 ? throw StateError('boom') : 1);
      c.addListener(() {});
      tab.take();
      s.value = 2;
      final error = tab.take().log.singleWhere((e) => e.kind == LogKind.error);
      expect(error.value, contains('boom'));
    });

    test('created and disposed nodes are announced', () async {
      final tab = await Tab.connect();
      final s = Signal(0, debugLabel: 'new');
      final update = tab.take();
      expect(update.added.single.label, 'new');
      final id = idOf(s);
      s.dispose();
      expect(tab.take().removed, [id]);
    });

    test(
      'a node created and disposed between updates is not announced',
      () async {
        final tab = await Tab.connect();
        Signal(0).dispose();
        final update = tab.take();
        expect(update.added, isEmpty);
        expect(update.removed, isEmpty);
      },
    );

    test('new listeners and dependents update the summary', () async {
      final tab = await Tab.connect();
      final s = Signal(0, debugLabel: 'watched later');
      tab.take();
      final stop = s.watch(() {});
      expect(tab.take().changed.single.listeners, 1);
      stop();
      expect(tab.take().changed.single.listeners, 0);
    });

    test('too many entries at once are counted as dropped', () async {
      final tab = await Tab.connect();
      final s = Signal(0);
      tab.take();
      for (var i = 1; i <= 1000; i++) {
        s.value = i;
      }
      final update = tab.take();
      expect(update.log, hasLength(400));
      expect(update.dropped, 600);
      expect(update.changed.single.value, '1000');
    });

    test('with logging off only summaries are sent', () async {
      final tab = await Tab.connect();
      final s = Signal(0);
      tab.take();
      expect((await ok('logging', {'on': false}))['logging'], isFalse);
      s.value = 1;
      final update = tab.take();
      expect(update.log, isEmpty);
      expect(update.changed.single.value, '1');
    });

    test('updates are sent on their own after a short delay', () async {
      final tab = await Tab.connect();
      final s = Signal(0);
      tab
        ..take()
        ..updates.clear();
      s.value = 7;
      expect(tab.updates, isEmpty);
      await Future<void>.delayed(
        InspectorService.updateDelay + const Duration(milliseconds: 50),
      );
      expect(tab.updates.single.changed.single.value, '7');
    });

    test('the last tab leaving stops the gathering', () async {
      final tab = await Tab.connect();
      await ok('disconnect', {'session': tab.session});
      expect(InspectorService.isWatching, isFalse);
      Signal(0).value = 1;
      expect(tab.take().isEmpty, isTrue);
      final ping = await call('ping', {'session': tab.session});
      expect(ping['ok'], isFalse);
      expect(ping['error'], contains('reload'));
    });
  });

  group('details', () {
    test('sources, targets and custom equals', () async {
      final a = Signal(1, debugLabel: 'a');
      final b = Signal(2, debugLabel: 'b');
      final sum = Computed(
        () => a.value + b.value,
        equals: (x, y) => x == y,
        debugLabel: 'sum',
      );
      final fx = Effect(() {
        sum.value;
        return null;
      }, debugLabel: 'fx');

      final d = await detailsOf(sum);
      expect(d.sources.map((r) => r.label), ['a', 'b']);
      expect(d.sources.first.id, idOf(a));
      expect(d.targets.single.label, 'fx');
      expect(d.targets.single.kind, NodeKind.effect);
      expect(d.customEquals, isTrue);
      expect(d.fullValue, '3');
      fx.dispose();
    });

    test('an error with its stack', () async {
      final c = Computed<int>(() => throw StateError('nope'));
      expect(() => c.value, throwsStateError);
      final d = await detailsOf(c);
      expect(d.error, contains('nope'));
      expect(d.errorStack, isNotEmpty);
    });

    test('listeners name their function', () async {
      final s = Signal(0);
      s.addListener(_onCount);
      s.addListener(_onCount);
      s.addListener(() {});
      final d = await detailsOf(s);
      expect(d.listeners, ['_onCount() (added 2 times)', 'a closure']);
    });

    testWidgets('a widget listener names the widget and its ancestors', (
      tester,
    ) async {
      final s = Signal(0);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: SignalBuilder<int>(
              signal: s,
              builder: (_, v, _) => Text('$v'),
            ),
          ),
        ),
      );
      final d = await tester.runAsync(() => detailsOf(s));
      expect(d!.listeners.single, startsWith('SignalBuilder<int> ← Center'));
    });

    test(
      'long values are cut, strings quoted, collections shortened',
      () async {
        final text = Signal('line\n"two"');
        expect((await summaryOf(text)).value, r'"line\n\"two\""');
        final list = Signal(List.generate(1000, (i) => i));
        final preview = (await summaryOf(list)).value!;
        expect(preview, startsWith('[0, 1, 2, '));
        expect(preview.length, lessThanOrEqualTo(121));
        final full = (await detailsOf(list)).fullValue!;
        expect(full, endsWith('999]'));
        final map = Signal({
          'a': 1,
          'b': [1, 2],
        });
        expect((await summaryOf(map)).value, '{"a": 1, "b": [1, 2]}');
        final deep = Signal([
          [
            [
              [1],
            ],
          ],
        ]);
        expect((await summaryOf(deep)).value, '[[[…]]]');
        final bad = Signal(_ThrowingToString());
        expect((await summaryOf(bad)).value, '<toString threw StateError>');
      },
    );
  });

  group('graph', () {
    test('the slice around a node, with depths and links', () async {
      final a = Signal(1, debugLabel: 'a');
      final b = Computed(() => a.value + 1, debugLabel: 'b');
      final c = Computed(() => b.value + 1, debugLabel: 'c');
      final fx = Effect(() {
        c.value;
        return null;
      }, debugLabel: 'fx');

      final reply = await ok('graph', {'id': idOf(b), 'depth': 1});
      final slice = GraphSlice.fromJson(
        (reply['graph'] as Map).cast<String, Object?>(),
      );
      expect(
        {for (final n in slice.nodes) n.node.label: n.depth},
        {'b': 0, 'a': -1, 'c': 1},
      );
      expect(
        slice.edges,
        containsAll([(idOf(a), idOf(b)), (idOf(b), idOf(c))]),
      );
      expect(slice.truncated, isTrue, reason: 'fx is two links away');

      final wide = GraphSlice.fromJson(
        ((await ok('graph', {'id': idOf(b), 'depth': 3}))['graph'] as Map)
            .cast<String, Object?>(),
      );
      expect(wide.nodes, hasLength(4));
      expect(wide.truncated, isFalse);
      fx.dispose();
    });
  });

  group('actions', () {
    test('set values of each editable type', () async {
      final i = Signal(1);
      final d = Signal(1.5);
      final b = Signal(false);
      final s = Signal('a');
      final n = Signal<int?>(null);
      await ok('set', {'id': idOf(i), 'value': 5, 'type': 'int'});
      // The web sends 3.0 as 3.
      await ok('set', {'id': idOf(d), 'value': 3, 'type': 'double'});
      await ok('set', {'id': idOf(b), 'value': true, 'type': 'bool'});
      await ok('set', {'id': idOf(s), 'value': 'b', 'type': 'String'});
      await ok('set', {'id': idOf(n), 'value': 4, 'type': 'int'});
      expect(
        [i.value, d.value, b.value, s.value, n.value],
        [5, 3.0, true, 'b', 4],
      );
      final reply = await ok('set', {
        'id': idOf(n),
        'value': null,
        'type': 'Null',
      });
      expect(n.value, isNull);
      expect((reply['node'] as Map)['value'], 'null');
    });

    test('a value that does not fit is refused', () async {
      final i = Signal(1);
      final wrong = await call('set', {
        'id': idOf(i),
        'value': 'x',
        'type': 'String',
      });
      expect(wrong['ok'], isFalse);
      expect(wrong['error'], 'Signal<int> cannot hold a String');
      final fraction = await call('set', {
        'id': idOf(i),
        'value': 1.5,
        'type': 'int',
      });
      expect(fraction['error'], '"1.5" is not a int');
      expect(i.value, 1);
      final c = Computed(() => 1);
      final computed = await call('set', {
        'id': idOf(c),
        'value': 2,
        'type': 'int',
      });
      expect(computed['ok'], isFalse);
    });

    test('a writable computed is set through its write', () async {
      final celsius = Signal(0.0);
      final fahrenheit = WritableComputed(
        read: () => celsius.value * 9 / 5 + 32,
        write: (f) => celsius.value = (f - 32) * 5 / 9,
      );
      fahrenheit.value;
      expect((await summaryOf(fahrenheit)).editable, isTrue);
      await ok('set', {'id': idOf(fahrenheit), 'value': 212, 'type': 'double'});
      expect(celsius.value, 100);
    });

    test('notify force-sets a signal and recomputes a computed', () async {
      final s = Signal([1]);
      var heard = 0;
      s.addListener(() => heard++);
      await ok('notify', {'id': idOf(s)});
      expect(heard, 1);
      var computes = 0;
      final c = Computed(() => ++computes);
      await ok('notify', {'id': idOf(c)});
      expect(computes, 1, reason: 'an unread one is read');
      await ok('notify', {'id': idOf(c)});
      expect(computes, 2);
    });

    test('effects run, pause and resume', () async {
      final s = Signal(0);
      var runs = 0;
      final fx = Effect(() {
        s.value;
        runs++;
        return null;
      });
      await ok('run', {'id': idOf(fx)});
      expect(runs, 2);
      final paused = await ok('pause', {'id': idOf(fx)});
      expect((paused['node'] as Map)['status'], 'paused');
      s.value = 1;
      expect(runs, 2);
      await ok('resume', {'id': idOf(fx)});
      expect(runs, 3);
      expect(fx.isPaused, isFalse);
    });

    test('counters can be reset', () async {
      final tab = await Tab.connect();
      final s = Signal(0);
      final fx = Effect(() {
        s.value;
        return null;
      });
      s.value = 1;
      tab.take();
      expect((await summaryOf(fx)).runs, 2);
      await ok('resetCounters');
      expect((await summaryOf(fx)).runs, 0);
    });

    test('unknown calls and gone nodes are errors', () async {
      expect((await call('nope'))['error'], 'unknown inspector call "nope"');
      final s = Signal(0);
      final id = idOf(s);
      s.dispose();
      expect((await call('notify', {'id': id}))['error'], contains('gone'));
      expect((await call('notify'))['error'], 'the call needs "id"');
    });
  });

  group('wire', () {
    test('the version matches pubspec.yaml', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      final version = RegExp(
        r'^version:\s*(\S+)',
        multiLine: true,
      ).firstMatch(pubspec)!.group(1);
      expect(inspectorPackageVersion, version);
    });

    test('the banner frames the link', () {
      final lines = InspectorService.banner('http://x/devtools').split('\n');
      expect(lines.first, startsWith('╔'));
      expect(lines.last, startsWith('╚'));
      expect(lines.map((l) => l.length).toSet(), hasLength(1));
      expect(lines.any((l) => l.contains('http://x/devtools')), isTrue);
    });

    test('summaries leave defaults out of the JSON', () {
      const s = NodeSummary(
        id: 1,
        kind: NodeKind.effect,
        type: 'Effect',
        label: 'Effect',
        status: NodeStatus.active,
      );
      expect(s.toJson().keys, ['id', 'kind', 'type', 'label', 'status']);
      expect(s.hasDefaultLabel, isTrue);
      final back = NodeSummary.fromJson(s.toJson());
      expect(back.lastMicros, -1);
      expect(back.isUnused, isFalse);
    });
  });
}

void _onCount() {}

class _ThrowingToString {
  @override
  String toString() => throw StateError('no');
}
