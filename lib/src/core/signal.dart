part of 'reactive.dart';

/// A reactive value that notifies its dependents when it changes.
///
/// Signals are the foundation of the reactive system. Only the widgets,
/// computed values and effects that read a signal react when it changes.
///
/// ```dart
/// final count = Signal(0);
/// count.value++; // Notifies everything that read count
/// ```
class Signal<T> extends ReadonlySignal<T> {
  /// Creates a signal with an initial value.
  ///
  /// Inside [SignalScope.run] the signal is registered with that scope.
  Signal(T value, {String? debugLabel})
    : _value = value,
      super._(debugLabel ?? 'Signal<$T>');

  T _value;

  /// The current value.
  ///
  /// Reading it inside a [Computed] or an [Effect] records a dependency.
  @override
  T get value {
    _trackRead();
    return _value;
  }

  /// Sets the value and notifies dependents when it is different (`!=`).
  set value(T newValue) {
    if (_value == newValue) return;
    _write(newValue);
  }

  /// Sets the value to the result of [updater], which gets the current one.
  ///
  /// Reading the current value here is not tracked.
  void update(T Function(T current) updater) {
    value = updater(peek());
  }

  /// Sets the value and notifies dependents even when it is the same.
  ///
  /// Use it after changing a list or object in place.
  void forceSet(T newValue) {
    _write(newValue);
  }

  /// Sets the value without notifying anyone.
  ///
  /// Dependents keep what they last saw until the next notifying write.
  /// Use with caution: this can leave them out of date.
  void setSilent(T newValue) {
    _rememberForTransaction();
    _value = newValue;
    assert(_debugSignalSet(this, newValue, LogKind.silent));
  }

  void _write(T newValue) {
    _rememberForTransaction();
    _value = newValue;
    assert(_debugSignalSet(this, newValue, LogKind.set));
    _changed();
  }

  /// Inside a [transaction], keeps the value from before its first write so a
  /// failed transaction can put it back.
  void _rememberForTransaction() {
    _transactionFrame?.signals.putIfAbsent(this, () => (_value, _version));
  }

  /// Puts back a value saved by [_rememberForTransaction].
  void _restore(Object? original) {
    _value = original as T;
    _version++;
    assert(_debugSignalSet(this, _value, LogKind.rollback));
  }

  @override
  String toString() => '$_debugLabel($_value)';
}

/// A signal whose value may be null.
typedef NullableSignal<T> = Signal<T?>;

/// Creates a signal with the given initial value.
///
/// Shorthand for `Signal(value)`.
Signal<T> signal<T>(T value, {String? debugLabel}) =>
    Signal(value, debugLabel: debugLabel);
