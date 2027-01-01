import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_signals/just_signals.dart';

Widget _wrap(Widget child) =>
    Directionality(textDirection: TextDirection.ltr, child: child);

String _shown(WidgetTester tester, String prefix) =>
    (find.textContaining(prefix).evaluate().single.widget as Text).data!;

void main() {
  testWidgets('SignalBuilder rebuilds on forceSet with the same object', (
    tester,
  ) async {
    final list = <int>[1];
    final s = Signal(list);
    await tester.pumpWidget(
      _wrap(
        SignalBuilder<List<int>>(
          signal: s,
          builder: (_, v, _) => Text('len:${v.length}'),
        ),
      ),
    );
    list.add(2);
    s.forceSet(list);
    await tester.pump();
    expect(find.text('len:2'), findsOneWidget);
  });

  testWidgets('a signal written during build updates its builder safely', (
    tester,
  ) async {
    final s = Signal('A');
    final trigger = Signal(0);
    await tester.pumpWidget(
      _wrap(
        Column(
          children: [
            SignalBuilder<String>(
              signal: s,
              builder: (_, v, _) => Text('shown:$v'),
            ),
            SignalBuilder<int>(
              signal: trigger,
              builder: (_, t, _) {
                if (t == 1) s.value = 'B';
                return const SizedBox();
              },
            ),
          ],
        ),
      ),
    );
    trigger.value = 1;
    await tester.pump(); // the write happens mid-build
    expect(tester.takeException(), isNull);
    await tester.pump(); // the deferred rebuild
    expect(_shown(tester, 'shown:'), 'shown:B');
  });

  testWidgets('a value changed and changed back mid-frame shows correctly', (
    tester,
  ) async {
    final s = Signal('A');
    final trigger = Signal(0);
    await tester.pumpWidget(
      _wrap(
        Column(
          children: [
            SignalBuilder<String>(
              signal: s,
              builder: (_, v, _) => Text('shown:$v'),
            ),
            SignalBuilder<int>(
              signal: trigger,
              builder: (_, t, _) {
                if (t == 1) {
                  s.value = 'B';
                  s.value = 'A';
                }
                return const SizedBox();
              },
            ),
          ],
        ),
      ),
    );
    trigger.value = 1;
    await tester.pump();
    await tester.pump();
    expect(s.value, 'A');
    expect(_shown(tester, 'shown:'), 'shown:A');
  });

  testWidgets('SignalBuilder on a computed rebuilds only when it changes', (
    tester,
  ) async {
    final n = Signal(2);
    final isEven = Computed(() => n.value.isEven);
    var builds = 0;
    await tester.pumpWidget(
      _wrap(
        SignalBuilder<bool>(
          signal: isEven,
          builder: (_, even, _) {
            builds++;
            return Text(even ? 'even' : 'odd');
          },
        ),
      ),
    );
    n.value = 4;
    await tester.pump();
    expect(builds, 1);
    n.value = 5;
    await tester.pump();
    expect(builds, 2);
    expect(find.text('odd'), findsOneWidget);
  });

  testWidgets('SignalSelector uses the selector of the latest build', (
    tester,
  ) async {
    final list = Signal(['x', 'y']);
    final index = Signal(0);
    await tester.pumpWidget(
      _wrap(
        SignalBuilder<int>(
          signal: index,
          builder: (_, i, _) => SignalSelector<List<String>, String>(
            signal: list,
            selector: (l) => l[i],
            builder: (_, v, _) => Text('item:$v'),
          ),
        ),
      ),
    );
    expect(find.text('item:x'), findsOneWidget);
    index.value = 1;
    await tester.pump();
    expect(find.text('item:y'), findsOneWidget);
    list.value = ['x', 'z'];
    await tester.pump();
    expect(find.text('item:z'), findsOneWidget);
  });

  testWidgets('SignalSelector honours a custom equals', (tester) async {
    final s = Signal('abc');
    var builds = 0;
    await tester.pumpWidget(
      _wrap(
        SignalSelector<String, String>(
          signal: s,
          selector: (v) => v,
          equals: (a, b) => a.toLowerCase() == b.toLowerCase(),
          builder: (_, v, _) {
            builds++;
            return Text(v);
          },
        ),
      ),
    );
    s.value = 'ABC';
    await tester.pump();
    expect(builds, 1);
  });

  testWidgets('SignalBuilder3 builds from three signals', (tester) async {
    final a = Signal(1);
    final b = Signal('b');
    final c = Signal(true);
    await tester.pumpWidget(
      _wrap(
        SignalBuilder3<int, String, bool>(
          signal1: a,
          signal2: b,
          signal3: c,
          builder: (_, x, y, z, _) => Text('$x$y$z'),
        ),
      ),
    );
    expect(find.text('1btrue'), findsOneWidget);
    c.value = false;
    await tester.pump();
    expect(find.text('1bfalse'), findsOneWidget);
  });

  testWidgets('SignalConsumer follows a changed signal list', (tester) async {
    final a = Signal(1);
    final b = Signal(2);
    final useB = Signal(false);
    var builds = 0;
    await tester.pumpWidget(
      _wrap(
        SignalBuilder<bool>(
          signal: useB,
          builder: (_, withB, _) => SignalConsumer(
            signals: [if (withB) b else a],
            builder: (_, _) {
              builds++;
              return Text(withB ? '${b.value}' : '${a.value}');
            },
          ),
        ),
      ),
    );
    useB.value = true;
    await tester.pump();
    final afterSwitch = builds;
    a.value = 10; // no longer listened to
    await tester.pump();
    expect(builds, afterSwitch);
    b.value = 20;
    await tester.pump();
    expect(find.text('20'), findsOneWidget);
    expect(a.hasListeners, false);
  });

  testWidgets('SignalBuilder2 keeps listening when its signals swap places', (
    tester,
  ) async {
    final x = Signal(1);
    final y = Signal(2);
    Widget builder(Signal<int> first, Signal<int> second) => _wrap(
      SignalBuilder2<int, int>(
        signal1: first,
        signal2: second,
        builder: (_, a, b, _) => Text('pair $a $b'),
      ),
    );
    await tester.pumpWidget(builder(x, y));
    await tester.pumpWidget(builder(y, x));
    expect(_shown(tester, 'pair'), 'pair 2 1');
    y.value = 5;
    await tester.pump();
    expect(_shown(tester, 'pair'), 'pair 5 1');
    x.value = 7;
    await tester.pump();
    expect(_shown(tester, 'pair'), 'pair 5 7');
  });

  testWidgets('SignalConsumer listens once to a notifier listed twice', (
    tester,
  ) async {
    final notifier = _Notifier();
    Widget consumer(List<ValueListenable<Object?>> signals) =>
        SignalConsumer(signals: signals, builder: (_, _) => const SizedBox());
    await tester.pumpWidget(consumer([notifier, notifier]));
    expect(notifier.listening, true);
    await tester.pumpWidget(consumer([notifier]));
    await tester.pumpWidget(const SizedBox());
    expect(notifier.listening, false);
  });

  testWidgets('context.createSignal works from initState and is disposed '
      'with the scope', (tester) async {
    late Signal<int> made;
    await tester.pumpWidget(
      _wrap(SignalScopeWidget(child: _MakesSignal(onMade: (s) => made = s))),
    );
    made.addListener(() {});
    expect(made.hasListeners, true);
    await tester.pumpWidget(_wrap(const SizedBox()));
    expect(made.hasListeners, false);
  });

  testWidgets('EffectWidget runs while mounted and cleans up', (tester) async {
    final s = Signal(0);
    final seen = <int>[];
    var cleanups = 0;
    await tester.pumpWidget(
      _wrap(
        EffectWidget(
          effect: () {
            seen.add(s.value);
            return () => cleanups++;
          },
          child: const SizedBox(),
        ),
      ),
    );
    s.value = 1;
    expect(seen, [0, 1]);
    await tester.pumpWidget(_wrap(const SizedBox()));
    expect(cleanups, 2);
    s.value = 2;
    expect(seen, [0, 1]);
  });
}

/// A [ValueNotifier] that says whether anything listens to it.
class _Notifier extends ValueNotifier<int> {
  _Notifier() : super(0);

  bool get listening => hasListeners;
}

class _MakesSignal extends StatefulWidget {
  const _MakesSignal({required this.onMade});

  final void Function(Signal<int>) onMade;

  @override
  State<_MakesSignal> createState() => _MakesSignalState();
}

class _MakesSignalState extends State<_MakesSignal> {
  @override
  void initState() {
    super.initState();
    widget.onMade(context.createSignal(0));
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}
