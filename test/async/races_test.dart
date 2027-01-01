import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_signals/just_signals.dart';

Future<String> _after(int ms, String value) async {
  await Future<void>.delayed(Duration(milliseconds: ms));
  return value;
}

void main() {
  group('AsyncSignal', () {
    test('the latest load wins, even if an older one finishes later', () async {
      final s = AsyncSignal<String>();
      final slow = s.load(() => _after(60, 'old'));
      final fast = s.load(() => _after(5, 'new'));
      expect(await slow, isNull);
      expect(await fast, 'new');
      expect(s.data, 'new');
    });

    test('cancel() then load() does not revive the cancelled load', () async {
      final s = AsyncSignal<String>();
      final first = s.load(() => _after(40, 'first'));
      s.cancel();
      final second = s.load(() => _after(5, 'second'));
      await Future.wait([first, second]);
      expect(s.data, 'second');
    });

    test('reset() ignores the load in progress', () async {
      final s = AsyncSignal<String>();
      final pending = s.load(() => _after(10, 'late'));
      s.reset();
      await pending;
      expect(s.state, AsyncState.idle);
    });

    test('setData overrides a load in progress', () async {
      final s = AsyncSignal<String>();
      final pending = s.load(() => _after(10, 'late'));
      s.setData('direct');
      await pending;
      expect(s.data, 'direct');
    });

    test('null data still counts as data', () async {
      final s = AsyncSignal<String?>();
      await s.load(() async => null);
      expect(s.hasData, true);
      expect(s.value.requireData, isNull);
    });
  });

  group('SignalSnapshot', () {
    test('equal snapshots do not notify again', () {
      final s = AsyncSignal<int>();
      var notified = 0;
      s.addListener(() => notified++);
      s.setData(1);
      s.setData(1);
      expect(notified, 1);
    });

    test('copyWithState keeps data and drops the error unless erroring', () {
      const data = SignalSnapshot<int>.withData(3);
      final refreshing = data.copyWithState(AsyncState.refreshing);
      expect(refreshing.isLoading, true);
      expect(refreshing.requireData, 3);
      final failed = SignalSnapshot<int>.withError('x');
      expect(failed.copyWithState(AsyncState.loading).hasError, false);
    });

    test('map keeps the state and transforms data', () {
      const data = SignalSnapshot<int>.withData(3);
      final mapped = data.map((v) => '$v!');
      expect(mapped.requireData, '3!');
      expect(mapped.state, AsyncState.data);
    });
  });

  group('FutureSignal', () {
    test('reset() ignores the future in progress', () async {
      final s = FutureSignal<String>.lazy();
      final pending = s.execute(() => _after(10, 'late'));
      s.reset();
      await pending;
      expect(s.value.isIdle, true);
    });
  });

  group('FutureListSignal', () {
    test('waits for all futures and reports the first error', () async {
      final ok = FutureListSignal([Future.value(1), Future.value(2)]);
      await Future<void>.delayed(Duration.zero);
      expect(ok.data, [1, 2]);

      final failing = FutureListSignal<int>([
        Future<int>.delayed(
          const Duration(milliseconds: 5),
          () => throw StateError('first'),
        ),
        Future<int>.delayed(
          const Duration(milliseconds: 10),
          () => throw StateError('second'),
        ),
      ]);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(failing.value.hasError, true);
    });
  });

  group('DebouncedFutureSignal', () {
    test('a slower earlier search cannot overwrite a later one', () async {
      final s = DebouncedFutureSignal<String>(duration: Duration.zero);
      s.executeNow(() => _after(60, 'old'));
      s.executeNow(() => _after(5, 'new'));
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(s.data, 'new');
    });

    test('cancel() also ignores an operation already running', () async {
      final s = DebouncedFutureSignal<String>(duration: Duration.zero);
      s.executeNow(() => _after(10, 'late'));
      s.cancel();
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(s.hasData, false);
    });
  });

  group('StreamSignal', () {
    test('isActive turns false when the stream ends', () async {
      final controller = StreamController<int>();
      final s = StreamSignal(controller.stream);
      expect(s.isActive, true);
      controller.add(1);
      await controller.close();
      await Future<void>.delayed(Duration.zero);
      expect(s.isActive, false);
      expect(s.data, 1);
    });

    test('dispose cancels the subscription', () async {
      final controller = StreamController<int>.broadcast();
      final s = StreamSignal(controller.stream);
      s.dispose();
      expect(controller.hasListener, false);
      await controller.close();
    });
  });
}
