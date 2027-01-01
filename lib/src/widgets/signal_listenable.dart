library;

import 'package:flutter/foundation.dart';

import '../core/reactive.dart';

/// Adapts a [Signal] to Flutter's [ChangeNotifier] interface.
///
/// Useful for integrating signals with existing Flutter code that
/// expects a ChangeNotifier. Dispose it when done.
///
/// ```dart
/// final count = Signal(0);
/// final notifier = SignalChangeNotifier(count);
///
/// AnimatedBuilder(
///   animation: notifier,
///   builder: (_, _) => Text('${count.value}'),
/// );
/// ```
class SignalChangeNotifier<T> extends ChangeNotifier
    implements ValueListenable<T> {
  /// Creates a notifier that notifies whenever [_signal] does.
  SignalChangeNotifier(this._signal) {
    _signal.addListener(notifyListeners);
  }

  final Signal<T> _signal;

  @override
  T get value => _signal.value;

  /// Writes through to the signal.
  set value(T newValue) => _signal.value = newValue;

  @override
  void dispose() {
    _signal.removeListener(notifyListeners);
    super.dispose();
  }
}

/// A signal that follows a [ChangeNotifier], reading the value through a
/// getter function each time it notifies.
///
/// ```dart
/// final notifier = ValueNotifier(0);
/// final signal = ChangeNotifierSignal(notifier, () => notifier.value);
/// ```
class ChangeNotifierSignal<T> extends Signal<T> {
  /// Creates a signal holding `getValue()`, read again whenever [_notifier]
  /// notifies.
  ChangeNotifierSignal(this._notifier, this._getValue, {super.debugLabel})
    : super(_getValue()) {
    _notifier.addListener(_onNotifierChanged);
  }

  final ChangeNotifier _notifier;
  final T Function() _getValue;

  void _onNotifierChanged() {
    value = _getValue();
  }

  @override
  void dispose() {
    _notifier.removeListener(_onNotifierChanged);
    super.dispose();
  }
}

/// A signal kept in step with a [ValueNotifier], both ways.
///
/// ```dart
/// final valueNotifier = ValueNotifier(0);
/// final signal = ValueNotifierSignal(valueNotifier);
///
/// signal.value = 10; // Updates the ValueNotifier too
/// ```
///
/// [setSilent] and a rolled back [transaction] change only the signal.
class ValueNotifierSignal<T> extends Signal<T> {
  /// Creates a signal mirroring [_valueNotifier].
  ValueNotifierSignal(this._valueNotifier, {super.debugLabel})
    : super(_valueNotifier.value) {
    _valueNotifier.addListener(_onNotifierChanged);
  }

  final ValueNotifier<T> _valueNotifier;
  bool _isUpdating = false;

  void _onNotifierChanged() {
    if (_isUpdating) return;
    super.forceSet(_valueNotifier.value);
  }

  // The signal is written first, inside a batch: the notifier's listeners
  // (called at once) see the new signal value, and the signal's (called when
  // the batch ends) see the new notifier value.
  @override
  set value(T newValue) {
    _isUpdating = true;
    try {
      batch(() {
        super.value = newValue;
        _valueNotifier.value = newValue;
      });
    } finally {
      _isUpdating = false;
    }
  }

  @override
  void forceSet(T newValue) {
    _isUpdating = true;
    try {
      batch(() {
        super.forceSet(newValue);
        _valueNotifier.value = newValue;
      });
    } finally {
      _isUpdating = false;
    }
  }

  @override
  void dispose() {
    _valueNotifier.removeListener(_onNotifierChanged);
    super.dispose();
  }
}

/// Turns any [ValueListenable] into a [Signal].
extension ValueListenableToSignal<T> on ValueListenable<T> {
  /// A signal that mirrors this listenable.
  ///
  /// A [Signal] is returned as it is. A [ValueNotifier] gets a two-way
  /// [ValueNotifierSignal]; anything else a one-way [ListenableSignal].
  /// Dispose the result (unless it is this signal) to stop listening.
  Signal<T> toSignal({String? debugLabel}) {
    final self = this;
    if (self is Signal<T>) return self;
    if (self is ValueNotifier<T>) {
      return ValueNotifierSignal(self, debugLabel: debugLabel);
    }
    return ListenableSignal(self, () => self.value, debugLabel: debugLabel);
  }
}

/// Turns a signal or computed into Flutter notifiers.
extension SignalToValueNotifier<T> on ReadonlySignal<T> {
  /// A [ValueNotifier] that follows this signal.
  ///
  /// Disposing the notifier stops it listening. Writing to it does not
  /// change the signal.
  ValueNotifier<T> toValueNotifier() => _FollowingValueNotifier(this);
}

/// Turns a signal into a [ChangeNotifier].
extension SignalToChangeNotifier<T> on Signal<T> {
  /// Creates a [SignalChangeNotifier] adapter. Dispose it when done.
  SignalChangeNotifier<T> toChangeNotifier() => SignalChangeNotifier(this);
}

/// The notifier behind [SignalToValueNotifier.toValueNotifier].
class _FollowingValueNotifier<T> extends ValueNotifier<T> {
  _FollowingValueNotifier(this._signal) : super(_signal.peek()) {
    _signal.addListener(_follow);
  }

  final ReadonlySignal<T> _signal;

  void _follow() {
    value = _signal.peek();
  }

  @override
  void dispose() {
    _signal.removeListener(_follow);
    super.dispose();
  }
}

/// A signal backed by a [Listenable] (like an `Animation`).
///
/// Useful for integrating with Flutter animations.
class ListenableSignal<T> extends Signal<T> {
  /// Creates a signal holding `getValue()`, read again whenever
  /// [_listenable] notifies.
  ListenableSignal(this._listenable, this._getValue, {super.debugLabel})
    : super(_getValue()) {
    _listenable.addListener(_onChanged);
  }

  final Listenable _listenable;
  final T Function() _getValue;

  void _onChanged() {
    value = _getValue();
  }

  @override
  void dispose() {
    _listenable.removeListener(_onChanged);
    super.dispose();
  }
}
