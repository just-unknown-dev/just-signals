part of 'reactive.dart';

/// A value derived from other signals, recomputed only when needed.
///
/// A computed is lazy: it runs the first time its [value] is read, and again
/// only when a signal it read has changed since. When the new result equals
/// the old one (`==`, or [equals] when given), nothing that depends on the
/// computed is told, so widgets and effects downstream stay put.
///
/// If the computation throws, the error is kept and thrown again on every
/// read until one of its sources changes.
///
/// While nothing listens to it, a computed holds no subscriptions, so it can
/// be garbage collected like any other object. Disposing it is still the
/// tidy thing to do.
///
/// ```dart
/// final firstName = Signal('John');
/// final lastName = Signal('Doe');
/// final fullName = Computed(() => '${firstName.value} ${lastName.value}');
///
/// print(fullName.value); // 'John Doe'
/// firstName.value = 'Jane';
/// print(fullName.value); // 'Jane Doe'
/// ```
class Computed<T> extends ReadonlySignal<T> with _Target {
  /// Creates a computed signal from [compute].
  ///
  /// [equals] decides whether a new result counts as a change; it defaults
  /// to `==`.
  Computed(
    this._compute, {
    bool Function(T previous, T next)? equals,
    String? debugLabel,
  }) : _equals = equals,
       super._(debugLabel ?? 'Computed<$T>');

  final T Function() _compute;
  final bool Function(T previous, T next)? _equals;

  T? _cached;
  bool _hasValue = false;
  Object? _error;
  StackTrace? _errorStack;

  int _flags = _dirty;

  /// The [_globalVersion] at the last check.
  int _checkedAt = -1;

  /// A source may have changed since the last check.
  static const int _stale = 1;

  /// Dependents were already told about this round's change.
  static const int _notified = 2;

  /// The computation is running.
  static const int _computing = 4;

  /// Must recompute: never ran, or [invalidate] was called.
  static const int _dirty = 8;

  /// The computed value, brought up to date first.
  ///
  /// Reading it inside another [Computed] or an [Effect] records a
  /// dependency on this computed.
  @override
  T get value {
    try {
      _refresh();
    } finally {
      // Even when a dependency cycle throws, so the reader sees this
      // computed change once the cycle is broken.
      _trackRead();
    }
    final error = _error;
    if (error != null) Error.throwWithStackTrace(error, _errorStack!);
    return _cached as T;
  }

  /// Makes sure the cached value is current, recomputing only if a source
  /// really changed. Errors from the computation are cached, not thrown.
  void _refresh() {
    _flags &= ~_notified;
    if (_flags & _computing != 0) {
      throw StateError('Circular dependency detected in $_debugLabel');
    }
    if (_flags & _dirty == 0) {
      if (_isObserved) {
        // Subscribed: a source would have marked this stale.
        if (_flags & _stale == 0) return;
      } else if (_checkedAt == _globalVersion) {
        // Not subscribed, but no signal anywhere has changed since.
        return;
      }
      if (!_sourcesChanged()) {
        _flags &= ~_stale;
        _checkedAt = _globalVersion;
        return;
      }
    }
    _recompute();
  }

  void _recompute() {
    // Inside a transaction, keep what to put back if it fails.
    _transactionFrame?.computeds.putIfAbsent(
      this,
      () => (_cached, _hasValue, _error, _errorStack, _version),
    );
    Stopwatch? watch;
    assert(() {
      watch = _debugStopwatch();
      return true;
    }());
    _flags |= _computing;
    final previous = _startTracking();
    T? next;
    Object? error;
    StackTrace? stack;
    try {
      next = _compute();
    } catch (e, s) {
      error = e;
      stack = s;
    } finally {
      _flags &= ~(_computing | _stale | _dirty);
      _checkedAt = _globalVersion;
      _endTracking(previous, subscribe: _isObserved);
    }
    if (error == null) {
      final result = next as T;
      try {
        if (_hasValue && _isEqual(_cached as T, result)) {
          assert(_debugComputed(this, watch));
          return;
        }
      } catch (e, s) {
        // A throwing equals counts as a failed computation.
        error = e;
        stack = s;
      }
      if (error == null) {
        _cached = result;
        _hasValue = true;
        _error = null;
        _errorStack = null;
        _version++;
        assert(_debugComputed(this, watch, change: LogKind.computed));
        return;
      }
    }
    _error = error;
    _errorStack = stack;
    _cached = null;
    _hasValue = false;
    _version++;
    assert(_debugComputed(this, watch, change: LogKind.error));
  }

  /// Whether [equals] was given (read without a covariance check).
  bool get _hasCustomEquals => _equals != null;

  bool _isEqual(T previous, T next) {
    final equals = _equals;
    if (equals == null) return previous == next;
    return untracked(() => equals(previous, next));
  }

  /// Puts back the state saved by [_recompute] before a [transaction] that
  /// failed.
  ///
  /// The restored value is only a baseline: the next read computes again
  /// and compares with it, so dependents hear about a change only if the
  /// result really differs from before the transaction.
  void _restoreFromTransaction(_ComputedState saved) {
    final (cached, hasValue, error, errorStack, savedVersion) = saved;
    _cached = cached as T?;
    _hasValue = hasValue;
    _error = error;
    _errorStack = errorStack;
    _version++;
    // Dependents that last saw the saved state have nothing new to see.
    for (final target in _targets) {
      final sources = target._sources;
      if (sources[this] == savedVersion) sources[this] = _version;
    }
    if (_listenerVersion == savedVersion) _listenerVersion = _version;
    _flags = (_flags | _dirty) & ~_notified;
    _notify();
    assert(_debugTouched(this));
  }

  /// Clears the mark that dependents were told, here and upstream.
  void _resetNotified() {
    if (_flags & _notified == 0) return;
    _flags &= ~_notified;
    _resetNotifiedSources();
  }

  @override
  void _notify() {
    if (_flags & _notified != 0) return;
    _flags |= _stale | _notified;
    assert(_debugTouched(this));
    _notifyTargets();
    _queueListeners();
  }

  @override
  void _dropJob() {
    super._dropJob();
    // Its listeners will not read it now; let its next change through.
    _resetNotified();
  }

  @override
  void _onFirstObserver() {
    // Changes made while unwatched were never announced.
    _flags = (_flags | _stale) & ~_notified;
    _subscribeAll();
  }

  @override
  void _onLastObserverGone() {
    _unsubscribeAll();
  }

  @override
  void _prepareForListeners() {
    _refresh();
  }

  /// Forces a recomputation, and tells dependents if the result differs.
  ///
  /// Use it when the computation reads something that is not a signal.
  void invalidate() {
    _flags = (_flags | _dirty) & ~_notified;
    _globalVersion++;
    _startBatch();
    try {
      _notify();
    } finally {
      _endBatch();
    }
  }

  /// The signals and computed values read by the last computation.
  Iterable<ReadonlySignal<Object?>> get dependencies => _sources.keys;

  /// Drops listeners, dependents and subscriptions.
  ///
  /// A later read computes again, as if newly created.
  @override
  void dispose() {
    // Unsubscribes too, through _onLastObserverGone, if anything watched.
    super.dispose();
    _sources = const <ReadonlySignal<Object?>, int>{};
    _flags = _dirty;
    _cached = null;
    _hasValue = false;
    _error = null;
    _errorStack = null;
  }

  @override
  String toString() {
    if (_error != null) return '$_debugLabel(error: $_error)';
    return _hasValue
        ? '$_debugLabel($_cached)'
        : '$_debugLabel(<not computed>)';
  }
}

/// Creates a computed signal with the given computation.
///
/// Shorthand for `Computed(compute)`.
Computed<T> computed<T>(
  T Function() compute, {
  bool Function(T previous, T next)? equals,
  String? debugLabel,
}) => Computed(compute, equals: equals, debugLabel: debugLabel);

/// A computed that can be written to, updating its source signals.
///
/// ```dart
/// final celsius = Signal(0.0);
/// final fahrenheit = WritableComputed(
///   read: () => celsius.value * 9 / 5 + 32,
///   write: (f) => celsius.value = (f - 32) * 5 / 9,
/// );
///
/// fahrenheit.value = 212; // Sets celsius to 100
/// ```
class WritableComputed<T> extends Computed<T> {
  /// Creates a computed that reads with [read] and writes with [write].
  WritableComputed({
    required T Function() read,
    required this.write,
    super.equals,
    super.debugLabel,
  }) : super(read);

  /// The function to call when setting the value.
  final void Function(T value) write;

  /// Sets the computed value by calling the write function.
  set value(T newValue) {
    write(newValue);
  }
}

/// Creates a writable computed signal.
WritableComputed<T> writableComputed<T>({
  required T Function() read,
  required void Function(T value) write,
  String? debugLabel,
}) => WritableComputed(read: read, write: write, debugLabel: debugLabel);
