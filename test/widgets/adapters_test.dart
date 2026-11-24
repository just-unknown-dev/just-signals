import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_signals/just_signals.dart';

void main() {
  test('toValueNotifier follows the signal and lets go when disposed', () {
    final s = Signal(0);
    final notifier = s.toValueNotifier();
    s.value = 1;
    expect(notifier.value, 1);

    notifier.dispose();
    expect(s.hasListeners, false);
    s.value = 2; // must not touch the disposed notifier
    expect(s.value, 2);
  });

  test('toValueNotifier works on a computed', () {
    final s = Signal(2);
    final doubled = Computed(() => s.value * 2);
    final notifier = doubled.toValueNotifier();
    expect(notifier.value, 4);
    s.value = 3;
    expect(notifier.value, 6);
    notifier.dispose();
  });

  test('toSignal on a ValueNotifier is two-way', () {
    final notifier = ValueNotifier(0);
    final s = notifier.toSignal();
    expect(s, isA<ValueNotifierSignal<int>>());
    s.value = 5;
    expect(notifier.value, 5);
    notifier.value = 7;
    expect(s.value, 7);
    s.dispose();
    notifier.value = 9; // no longer followed
    expect(s.value, 7);
  });

  test('toSignal on another ValueListenable follows it and detaches', () {
    final source = _Counter();
    final s = source.toSignal();
    final heard = <int>[];
    s.addListener(() => heard.add(s.value));
    source.increment();
    expect(heard, [1]);
    s.dispose();
    expect(source.listeners, 0);
  });

  test('toSignal on a Signal returns it', () {
    final s = Signal(0);
    expect(s.toSignal(), same(s));
  });

  test('ValueNotifierSignal: each side\'s listeners see both new values', () {
    final notifier = ValueNotifier(0);
    final s = ValueNotifierSignal(notifier);
    final seen = <String>[];
    notifier.addListener(() => seen.add('notifier: signal is ${s.peek()}'));
    s.addListener(() => seen.add('signal: notifier is ${notifier.value}'));
    s.value = 1;
    expect(seen, ['notifier: signal is 1', 'signal: notifier is 1']);
    seen.clear();
    s.forceSet(1);
    expect(seen, ['signal: notifier is 1']); // the notifier saw no change
    s.dispose();
  });

  test('ValueNotifierSignal.forceSet updates the notifier too', () {
    final notifier = ValueNotifier(<int>[]);
    final s = ValueNotifierSignal(notifier);
    final list = [1];
    s.forceSet(list);
    expect(notifier.value, same(list));
  });

  test('SignalChangeNotifier relays notifications', () {
    final s = Signal(0);
    final notifier = s.toChangeNotifier();
    var heard = 0;
    notifier.addListener(() => heard++);
    s.value = 1;
    notifier.value = 2;
    expect(heard, 2);
    expect(s.value, 2);
    notifier.dispose();
    expect(s.hasListeners, false);
  });
}

/// A ValueListenable that is neither a Signal nor a ValueNotifier.
class _Counter implements ValueListenable<int> {
  final List<VoidCallback> _listeners = [];
  int _value = 0;

  int get listeners => _listeners.length;

  void increment() {
    _value++;
    for (final l in List.of(_listeners)) {
      l();
    }
  }

  @override
  int get value => _value;

  @override
  void addListener(VoidCallback listener) => _listeners.add(listener);

  @override
  void removeListener(VoidCallback listener) => _listeners.remove(listener);
}
