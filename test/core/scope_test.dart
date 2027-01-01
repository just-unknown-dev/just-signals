import 'package:flutter_test/flutter_test.dart';
import 'package:just_signals/just_signals.dart';

void main() {
  group('SignalScope', () {
    test('registers signals, computed values and effects made in run()', () {
      final scope = SignalScope();
      late Signal<int> count;
      scope.run(() {
        count = Signal(0);
        Computed(() => count.value * 2);
        Effect(() {
          count.value;
          return null;
        });
      });
      expect(scope.itemCount, 3);

      count.addListener(() {});
      scope.dispose();
      expect(scope.itemCount, 0);
      expect(count.hasListeners, false);
    });

    test('disposing a scope disposes its child scopes', () {
      final parent = SignalScope();
      final child = parent.createChild();
      final grandchild = child.createChild();
      var cleanups = 0;
      child.run(
        () => Effect(
          () =>
              () => cleanups++,
        ),
      );

      parent.dispose();
      expect(child.isDisposed, true);
      expect(grandchild.isDisposed, true);
      expect(cleanups, 1);
    });

    test('a scope made with parent: is a child of it', () {
      final parent = SignalScope();
      final child = SignalScope(parent: parent);
      parent.dispose();
      expect(child.isDisposed, true);
    });

    test('a disposed child leaves its parent', () {
      final parent = SignalScope();
      final child = parent.createChild();
      child.dispose();
      parent.dispose(); // must not touch the child again
      expect(parent.isDisposed, true);
    });

    test('items disposed outside run() leave their own scope', () {
      final scope = SignalScope();
      final s = scope.run(() => Signal(0));
      final e = scope.run(() => Effect(() => null));
      expect(scope.itemCount, 2);
      s.dispose();
      e.dispose();
      expect(scope.itemCount, 0);
    });

    test('register() moves an item from its old scope', () {
      final a = SignalScope();
      final b = SignalScope();
      final s = a.run(() => Signal(0));
      b.register(s);
      expect(a.itemCount, 0);
      expect(b.itemCount, 1);
    });

    test('register() rejects other objects', () {
      expect(() => SignalScope().register('nope'), throwsArgumentError);
    });

    test('nothing can be registered after dispose', () {
      final scope = SignalScope()..dispose();
      expect(() => scope.register(Signal(0)), throwsStateError);
      expect(() => scope.run(() {}), throwsStateError);
    });

    test('scoped() returns a scope holding what fn made', () {
      final scope = scoped(() => Signal(0));
      expect(scope.itemCount, 1);
      scope.dispose();
    });
  });
}
