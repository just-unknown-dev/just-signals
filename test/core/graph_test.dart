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
  group('Computed graph', () {
    test('is lazy: computes on first read, not on creation', () {
      var runs = 0;
      final a = Signal(1);
      final c = Computed(() {
        runs++;
        return a.value * 2;
      });
      expect(runs, 0);
      a.value = 2;
      expect(runs, 0);
      expect(c.value, 4);
      expect(runs, 1);
    });

    test('stops at a computed whose value did not change', () {
      final a = Signal(2);
      final isEven = Computed(() => a.value.isEven);
      var labelRuns = 0;
      final label = Computed(() {
        labelRuns++;
        return isEven.value ? 'even' : 'odd';
      });
      var notified = 0;
      label.addListener(() => notified++);
      expect(label.value, 'even');
      final runsBefore = labelRuns;

      a.value = 4; // still even
      expect(label.value, 'even');
      expect(labelRuns, runsBefore);
      expect(notified, 0);

      a.value = 5;
      expect(label.value, 'odd');
      expect(notified, 1);
    });

    test(
      'diamond: an effect runs once per change and sees consistent values',
      () {
        final a = Signal(1);
        final b = Computed(() => a.value * 2);
        final c = Computed(() => a.value * 3);
        final seen = <(int, int)>[];
        Effect(() {
          seen.add((b.value, c.value));
          return null;
        });

        a.value = 2;
        a.value = 3;
        expect(seen, [(2, 3), (4, 6), (6, 9)]);
      },
    );

    test('an effect follows a computed whose dependencies switch', () {
      final flag = Signal(true);
      final a = Signal('a');
      final b = Signal('b');
      final c = Computed(() => flag.value ? a.value : b.value);
      final seen = <String>[];
      Effect(() {
        seen.add(c.value);
        return null;
      });

      flag.value = false;
      b.value = 'b2';
      a.value = 'a2'; // no longer read: must not re-run
      expect(seen, ['a', 'b', 'b2']);
    });

    test('a computed read inside a batch is already up to date', () {
      final a = Signal(1);
      final c = Computed(() => a.value * 10);
      int? inside;
      batch(() {
        a.value = 2;
        inside = c.value;
      });
      expect(inside, 20);
    });

    test(
      'invalidate() recomputes, notifies, and later changes still notify',
      () {
        var external = 1;
        final a = Signal(0);
        final c = Computed(() => a.value + external);
        final heard = <int>[];
        c.addListener(() => heard.add(c.value));

        external = 5;
        c.invalidate();
        expect(heard, [5]);

        a.value = 1;
        expect(heard, [5, 6]);
      },
    );

    test('invalidate() with an unchanged result tells nobody', () {
      final c = Computed(() => 1);
      var notified = 0;
      c.addListener(() => notified++);
      c.invalidate();
      expect(notified, 0);
    });

    test('a computed that threw recovers when its source changes', () {
      final a = Signal(0);
      final c = Computed(() {
        if (a.value == 1) throw StateError('bad');
        return a.value;
      });
      final heard = <String>[];
      c.addListener(() {
        try {
          heard.add('${c.value}');
        } on StateError {
          heard.add('error');
        }
      });

      a.value = 1;
      expect(() => c.value, throwsStateError);
      a.value = 2;
      expect(c.value, 2);
      expect(heard, ['error', '2']);
    });

    test(
      'an effect depending on a throwing computed re-runs when it recovers',
      () {
        final a = Signal(1);
        final c = Computed(() {
          if (a.value == 1) throw StateError('bad');
          return a.value;
        });
        final seen = <Object>[];
        final errors = reportedErrors(() {
          Effect(() {
            try {
              seen.add(c.value);
            } on StateError {
              seen.add('error');
            }
            return null;
          });
          a.value = 2;
        });
        expect(errors, isEmpty);
        expect(seen, ['error', 2]);
      },
    );

    test('a computed that reads itself reports a circular dependency', () {
      late final Computed<int> c;
      c = Computed(() => c.value + 1);
      expect(() => c.value, throwsA(isA<StateError>()));
    });

    test('custom equals decides what counts as a change', () {
      final a = Signal(1.0);
      final rounded = Computed(
        () => a.value,
        equals: (x, y) => x.round() == y.round(),
      );
      var notified = 0;
      rounded.addListener(() => notified++);
      a.value = 1.2;
      expect(notified, 0);
      a.value = 1.8;
      expect(notified, 1);
    });

    test('peek() reads without tracking', () {
      final a = Signal(1);
      final b = Signal(1);
      var runs = 0;
      Effect(() {
        runs++;
        a.value;
        b.peek();
        return null;
      });
      b.value = 2;
      expect(runs, 1);
      a.value = 2;
      expect(runs, 2);
    });

    test('untracked() hides reads from the running effect', () {
      final a = Signal(1);
      final b = Signal(1);
      var runs = 0;
      Effect(() {
        runs++;
        a.value;
        untracked(() => b.value);
        return null;
      });
      b.value = 2;
      expect(runs, 1);
    });

    test(
      'listeners called because of an effect do not become its dependencies',
      () {
        final a = Signal(1);
        final b = Signal(0);
        b.addListener(() => b.value); // like a SignalBuilder reading on notify
        final e = Effect(() {
          b.value = a.value * 2;
          return null;
        });
        expect(e.dependencies, [a]);
      },
    );
  });

  group('select and list helpers', () {
    test('select() only notifies when the selected part changes', () {
      final user = Signal((name: 'a', age: 1));
      final name = user.select((u) => u.name);
      var runs = 0;
      watch(() {
        name.value;
        runs++;
      });
      user.value = (name: 'a', age: 2);
      expect(runs, 1);
      user.value = (name: 'b', age: 2);
      expect(runs, 2);
    });

    test('select() works on a computed too', () {
      final a = Signal(3);
      final doubled = Computed(() => a.value * 2);
      final isBig = doubled.select((v) => v > 10);
      expect(isBig.value, false);
      a.value = 6;
      expect(isBig.value, true);
    });

    test('whereItems and mapItems only notify when the result changes', () {
      final items = Signal([1, 2, 3, 4]);
      final evens = items.whereItems((i) => i.isEven);
      final labels = items.mapItems((i) => 'n$i');
      var evensNotified = 0;
      evens.addListener(() => evensNotified++);
      expect(evens.value, [2, 4]);
      expect(labels.value, ['n1', 'n2', 'n3', 'n4']);

      items.value = [1, 2, 3, 4, 5]; // same evens
      expect(evensNotified, 0);
      items.value = [2, 4, 6];
      expect(evensNotified, 1);
      expect(evens.value, [2, 4, 6]);
    });

    test('combineAll only notifies when a value changes', () {
      final a = Signal(1);
      final b = Signal(2);
      final all = combineAll([a, b]);
      var notified = 0;
      all.addListener(() => notified++);
      a.forceSet(1);
      expect(notified, 0);
      a.value = 5;
      expect(notified, 1);
      expect(all.value, [5, 2]);
    });
  });

  group('Effect', () {
    test('does not re-run for its own writes', () {
      final count = Signal(0);
      var runs = 0;
      Effect(() {
        runs++;
        count.value = count.value + 1;
        return null;
      });
      expect(runs, 1);
      expect(count.value, 1);
    });

    test('pause holds changes and resume catches up once', () {
      final a = Signal(0);
      final seen = <int>[];
      final e = Effect(() {
        seen.add(a.value);
        return null;
      });
      e.pause();
      a.value = 1;
      a.value = 2;
      expect(seen, [0]);
      e.resume();
      expect(seen, [0, 2]);
      a.value = 3;
      expect(seen, [0, 2, 3]);
    });

    test('trigger() while paused runs once and stays paused', () {
      final a = Signal(0);
      var runs = 0;
      final e = Effect(() {
        runs++;
        a.value;
        return null;
      });
      e.pause();
      e.trigger();
      expect(runs, 2);
      expect(e.isPaused, true);
      a.value = 1;
      expect(runs, 2);
    });

    test('an effect that disposes itself while running stops for good', () {
      final a = Signal(0);
      var runs = 0;
      var cleanups = 0;
      late final Effect e;
      e = Effect(() {
        runs++;
        a.value;
        if (runs == 2) e.dispose();
        return () => cleanups++;
      }, immediate: false);
      e.trigger();
      a.value = 1; // second run disposes
      a.value = 2;
      expect(runs, 2);
      expect(cleanups, 2);
      expect(e.isDisposed, true);
      expect(e.dependencies, isEmpty);
    });

    test('effects run after the batch, once', () {
      final a = Signal(0);
      final b = Signal(0);
      final seen = <int>[];
      Effect(() {
        seen.add(a.value + b.value);
        return null;
      });
      batch(() {
        a.value = 1;
        b.value = 2;
        expect(seen, [0]);
      });
      expect(seen, [0, 3]);
    });

    test('onChange compares with equals and runs the callback untracked', () {
      final a = Signal('x');
      final other = Signal(0);
      final heard = <String>[];
      onChange(() => a.value, (v) {
        heard.add('$v${other.value}');
      }, equals: (p, n) => p.toLowerCase() == n.toLowerCase());
      a.value = 'X'; // equal ignoring case
      other.value = 1; // read by the callback only: not tracked
      a.value = 'y';
      expect(heard, ['x0', 'y1']);
    });
  });

  group('Errors', () {
    test('a throwing listener is reported and does not stop the others', () {
      final s = Signal(0);
      var second = 0;
      s.addListener(() => throw StateError('x'));
      s.addListener(() => second++);
      final errors = reportedErrors(() => s.value = 1);
      expect(second, 1);
      expect(errors, hasLength(1));
      expect(errors.single.library, 'just_signals');
    });

    test('a throwing listener in a batch does not drop other signals', () {
      final s = Signal(0);
      final t = Signal(0);
      var tCalls = 0;
      s.addListener(() => throw StateError('x'));
      t.addListener(() => tCalls++);
      final errors = reportedErrors(() {
        batch(() {
          s.value = 1;
          t.value = 1;
        });
      });
      expect(tCalls, 1);
      expect(errors, hasLength(1));
    });

    test(
      'an effect that throws on a later run is reported and keeps tracking',
      () {
        final a = Signal(0);
        final seen = <int>[];
        final errors = reportedErrors(() {
          Effect(() {
            final v = a.value;
            if (v == 1) throw StateError('bad');
            seen.add(v);
            return null;
          });
          a.value = 1;
          a.value = 2;
        });
        expect(errors, hasLength(1));
        expect(seen, [0, 2]);
      },
    );

    test('cleanup errors are reported', () {
      final e = Effect(
        () =>
            () => throw StateError('cleanup'),
      );
      final errors = reportedErrors(e.dispose);
      expect(errors, hasLength(1));
    });

    test('effects that keep changing each other raise a cycle error', () {
      final a = Signal(0);
      final b = Signal(0);
      final first = Effect(() {
        b.value = a.value + 1;
        return null;
      });
      Effect? second;
      expect(
        () => second = Effect(() {
          a.value = b.value + 1;
          return null;
        }),
        throwsStateError,
      );
      first.dispose();
      second?.dispose();

      // The graph still works afterwards.
      final c = Signal(0);
      var heard = 0;
      c.addListener(() => heard++);
      c.value = 1;
      expect(heard, 1);
    });
  });

  group('transaction', () {
    test('a failed transaction restores values and tells nobody', () {
      final s = Signal(10);
      final doubled = Computed(() => s.value * 2);
      var notified = 0;
      var computedNotified = 0;
      s.addListener(() => notified++);
      doubled.addListener(() => computedNotified++);
      expect(doubled.value, 20);

      expect(
        () => transaction(() {
          s.value = 99;
          throw Exception('boom');
        }),
        throwsException,
      );
      expect(s.value, 10);
      expect(doubled.value, 20);
      expect(notified, 0);
      expect(computedNotified, 0);

      s.value = 11; // the graph still reacts afterwards
      expect(notified, 1);
      expect(doubled.value, 22);
    });

    test('a successful transaction notifies once', () {
      final s = Signal(0);
      var notified = 0;
      s.addListener(() => notified++);
      transaction(() {
        s.value = 1;
        s.value = 2;
      });
      expect(s.value, 2);
      expect(notified, 1);
    });

    test('effects do not run for a rolled back transaction', () {
      final s = Signal(0);
      var runs = 0;
      Effect(() {
        runs++;
        s.value;
        return null;
      });
      try {
        transaction(() {
          s.value = 5;
          throw Exception();
        });
      } on Exception {
        // expected
      }
      expect(runs, 1);
    });

    test('a computed read inside a failed transaction recovers', () {
      final s = Signal(1);
      final doubled = Computed(() => s.value * 2);
      final heard = <int>[];
      doubled.addListener(() => heard.add(doubled.value));
      try {
        transaction(() {
          s.value = 5;
          expect(doubled.value, 10);
          throw Exception();
        });
      } on Exception {
        // expected
      }
      expect(doubled.value, 2);
      // A later write after the rollback must still show up.
      s.value = 6;
      expect(doubled.value, 12);
      expect(heard.last, 12);
    });

    test('an unwatched computed read inside a failed transaction recovers', () {
      final s = Signal(1);
      final doubled = Computed(() => s.value * 2);
      try {
        transaction(() {
          s.value = 5;
          expect(doubled.value, 10);
          throw Exception();
        });
      } on Exception {
        // expected
      }
      s.value = 7;
      expect(doubled.value, 14);
    });

    test('an inner failed transaction undoes only its own writes', () {
      final a = Signal(0);
      final b = Signal(0);
      transaction(() {
        a.value = 1;
        try {
          transaction(() {
            b.value = 1;
            throw Exception();
          });
        } on Exception {
          // expected
        }
      });
      expect(a.value, 1);
      expect(b.value, 0);
    });

    test('a failing outer transaction undoes committed inner writes', () {
      final a = Signal(0);
      expect(
        () => transaction(() {
          transaction(() => a.value = 1);
          throw Exception();
        }),
        throwsException,
      );
      expect(a.value, 0);
    });
  });
}
