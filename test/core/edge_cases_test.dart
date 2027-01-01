import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_signals/just_signals.dart';

/// Runs [body] and returns the errors it reported through [FlutterError].
List<FlutterErrorDetails> reportedErrors(void Function() body) {
  final errors = <FlutterErrorDetails>[];
  final previous = FlutterError.onError;
  FlutterError.onError = errors.add;
  try {
    body();
  } finally {
    FlutterError.onError = previous;
  }
  return errors;
}

void main() {
  group('An effect writing what a computed it read depends on', () {
    test('keeps reacting to later changes', () {
      final s = Signal(0);
      final trigger = Signal(0);
      final c = Computed(() => s.value * 2);
      final seen = <int>[];
      Effect(() {
        seen.add(c.value);
        if (trigger.value == 1) s.value = 5; // written after reading c
        return null;
      });
      trigger.value = 1; // no re-run for its own write
      expect(seen, [0, 0]);
      s.value = 7;
      expect(seen, [0, 0, 14]);
    });

    test('keeps reacting through a chain of computeds', () {
      final s = Signal(0);
      final c1 = Computed(() => s.value + 1);
      final c2 = Computed(() => c1.value * 10);
      final seen = <int>[];
      Effect(() {
        seen.add(c2.value);
        if (s.peek() == 1) s.value = 2;
        return null;
      });
      s.value = 1; // the effect answers with s = 2
      s.value = 5;
      expect(seen, [10, 20, 60]);
    });

    test('works for onChange callbacks that write back (a respawn)', () {
      final hp = Signal(100);
      final dead = Computed(() => hp.value <= 0);
      final states = <bool>[];
      onChange(() => dead.value, (isDead) {
        states.add(isDead);
        if (isDead) hp.value = 100;
      }, fireImmediately: false);
      hp.value = 0;
      expect(states, [true]);
      hp.value = 50;
      hp.value = 0;
      expect(states, [true, false, true]);
    });

    test('an effect trimming the list it sums keeps working', () {
      final items = Signal<List<int>>([1, 2]);
      final total = Computed(() => items.value.fold<int>(0, (a, b) => a + b));
      Effect(() {
        if (total.value > 10) items.value = items.peek().sublist(1);
        return null;
      });
      items.value = [1, 2, 20];
      expect(items.value, [2, 20]);
      items.value = [100, 200, 300];
      expect(items.value, [200, 300]);
    });
  });

  group('A failed transaction that read a computed', () {
    test('does not notify the computed\'s listeners', () {
      final s = Signal(1);
      final doubled = Computed(() => s.value * 2);
      final heard = <int>[];
      doubled.addListener(() => heard.add(doubled.value));
      expect(
        () => transaction(() {
          s.value = 5;
          if (doubled.value > 4) throw Exception('too big');
        }),
        throwsException,
      );
      expect(doubled.value, 2);
      expect(heard, isEmpty);
    });

    test('does not re-run effects that read the computed', () {
      final s = Signal(1);
      final doubled = Computed(() => s.value * 2);
      var runs = 0;
      Effect(() {
        runs++;
        doubled.value;
        return null;
      });
      expect(
        () => transaction(() {
          s.value = 5;
          if (doubled.value > 4) throw Exception('too big');
        }),
        throwsException,
      );
      expect(runs, 1);
      s.value = 2;
      expect(runs, 2);
    });

    test('still announces a change made before the transaction', () {
      final s = Signal(1);
      final doubled = Computed(() => s.value * 2);
      final heard = <int>[];
      doubled.addListener(() => heard.add(doubled.value));
      batch(() {
        s.value = 2; // a real change, outside the transaction
        try {
          transaction(() {
            doubled.value; // recomputes to 4 inside the transaction
            throw Exception('abandon');
          });
        } on Exception {
          // rolled back: nothing of its own to undo but the cache
        }
      });
      expect(heard, [4]);
    });

    test('nested: an inner rollback keeps the outer transaction\'s view', () {
      final s = Signal(1);
      final doubled = Computed(() => s.value * 2);
      final heard = <int>[];
      doubled.addListener(() => heard.add(doubled.value));
      transaction(() {
        s.value = 3;
        expect(doubled.value, 6);
        try {
          transaction(() {
            s.value = 10;
            expect(doubled.value, 20);
            throw Exception('inner');
          });
        } on Exception {
          // inner rolled back to s = 3
        }
        expect(doubled.value, 6);
      });
      expect(heard, [6]);
    });
  });

  group('Effects', () {
    test('one whose first run throws is disposed', () {
      final s = Signal(0);
      var runs = 0;
      expect(
        () => Effect(() {
          runs++;
          if (s.value == 0) throw Exception('first run');
          return null;
        }),
        throwsException,
      );
      s.value = 1; // nothing may still be subscribed
      expect(runs, 1);
    });

    test('cleanup reads are not tracked by the effect that disposes it', () {
      final other = Signal(0);
      final select = Signal(0);
      Effect? child;
      var parentRuns = 0;
      Effect(() {
        parentRuns++;
        select.value;
        child?.dispose();
        child = Effect(
          () =>
              () => other.value,
        );
        return null;
      });
      select.value = 1; // disposes the child, whose cleanup reads other
      expect(parentRuns, 2);
      other.value = 1;
      expect(parentRuns, 2);
    });
  });

  group('Computed', () {
    test('a conditional cycle heals once it is broken', () {
      final cond = Signal(true);
      late final Computed<int> b;
      final a = Computed<int>(() => cond.value ? b.value : 0);
      b = Computed<int>(() => a.value + 1);
      expect(() => a.value, throwsStateError);
      cond.value = false;
      expect(a.value, 0);
      expect(b.value, 1);
    });

    test('a throwing equals is kept as an error until a source changes', () {
      final s = Signal(1);
      var throwIt = false;
      final c = Computed(
        () => s.value,
        equals: (a, b) {
          if (throwIt) throw StateError('equals');
          return a == b;
        },
      );
      expect(c.value, 1);
      throwIt = true;
      s.value = 2;
      expect(() => c.value, throwsStateError);
      throwIt = false;
      expect(() => c.value, throwsStateError, reason: 'never a stale 1');
      s.value = 3;
      expect(c.value, 3);
    });

    test('a disposed computed with a queued listener job does not compute', () {
      final s = Signal(0);
      var computes = 0;
      final c = Computed(() {
        computes++;
        return s.value;
      });
      c.addListener(() {});
      expect(computes, 1);
      batch(() {
        s.value = 1;
        c.dispose();
      });
      expect(computes, 1);
    });

    test('dependents stop hearing about a disposed signal', () {
      final s = Signal(0);
      final c = Computed(() => s.value);
      void listener() {}
      c.addListener(listener);
      expect(c.value, 0);
      s.dispose();
      // Watched again: must not subscribe to the disposed signal.
      c.removeListener(listener);
      var heard = 0;
      c.addListener(() => heard++);
      s.value = 1;
      expect(heard, 0);
      expect(s.hasListeners, false);
    });
  });

  group('Listeners', () {
    test('one added twice stays until removed twice, like ChangeNotifier', () {
      final s = Signal(0);
      var calls = 0;
      void listener() => calls++;
      s.addListener(listener);
      s.addListener(listener);
      expect(s.listenerCount, 1);
      s.removeListener(listener);
      s.value = 1;
      expect(calls, 1, reason: 'still attached, called once per change');
      s.removeListener(listener);
      s.value = 2;
      expect(calls, 1);
      expect(s.hasListeners, false);
    });
  });

  group('Flushes', () {
    test('a long chain of effects is not mistaken for a loop', () {
      final signals = List.generate(151, (_) => Signal(0));
      for (var i = 0; i < 150; i++) {
        final from = signals[i];
        final to = signals[i + 1];
        Effect(() {
          to.value = from.value;
          return null;
        });
      }
      signals.first.value = 1;
      expect(signals.last.value, 1);
    });

    test('after a loop error, a computed\'s listeners still hear changes', () {
      final s = Signal(0);
      final c = Computed(() => s.value);
      final heard = <int>[];
      var loop = true;
      c.addListener(() {
        heard.add(c.value);
        if (loop) s.value = s.peek() + 1; // feeds itself
      });
      expect(() => s.value = 1, throwsStateError);
      loop = false;
      heard.clear();
      s.value = 1000;
      expect(heard, [1000]);
    });

    test('a throwing FlutterError.onError leaves nothing stuck', () {
      final a = Signal(0);
      final b = Signal(0);
      var heardB = 0;
      a.addListener(() => throw StateError('listener'));
      b.addListener(() => heardB++);
      final previous = FlutterError.onError;
      FlutterError.onError = (details) => throw details.exception;
      try {
        // The error comes out once the whole batch has run.
        expect(
          () => batch(() {
            a.value = 1;
            b.value = 1;
          }),
          throwsStateError,
        );
      } finally {
        FlutterError.onError = previous;
      }
      expect(heardB, 1);
      b.value = 2;
      expect(heardB, 2);
    });

    test('an onError error held during a loop does not come out later', () {
      final s = Signal(0);
      var loop = true;
      s.addListener(() {
        if (!loop) return;
        s.value = s.peek() + 1; // a loop
        throw ArgumentError('reported each time');
      });
      final previous = FlutterError.onError;
      FlutterError.onError = (details) => throw details.exception;
      try {
        expect(() => s.value = 1, throwsStateError); // the loop error wins
      } finally {
        FlutterError.onError = previous;
      }
      loop = false;
      expect(() => batch(() => s.value = -1), returnsNormally);
    });
  });
}
