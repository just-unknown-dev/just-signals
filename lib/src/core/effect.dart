part of 'reactive.dart';

/// A side effect that re-runs when the signals it read change.
///
/// An effect records which signals and computed values it reads, and runs
/// again after any of them changes. Inside a [batch] it runs once, when the
/// batch ends. Its function can return a cleanup, called before the next run
/// and on [dispose].
///
/// Signals the effect writes while it runs do not make it run again.
///
/// ```dart
/// final count = Signal(0);
///
/// final effect = Effect(() {
///   print('Count is: ${count.value}');
///   return () => print('Cleaning up');
/// });
///
/// count.value = 1; // Prints 'Cleaning up' then 'Count is: 1'
/// effect.dispose(); // Prints 'Cleaning up'
/// ```
class Effect with _Target implements _Job {
  /// Creates an effect from [fn].
  ///
  /// With [immediate] (the default) it runs at once and starts tracking.
  /// If that first run throws, the effect is disposed and the error is
  /// rethrown. Without [immediate], nothing is tracked until the first
  /// [trigger].
  ///
  /// Inside [SignalScope.run] the effect is registered with that scope.
  Effect(this._fn, {String? debugLabel, bool immediate = true})
    : _debugLabel = debugLabel ?? 'Effect' {
    SignalScope._current?.register(this);
    assert(_debugCreated(this));
    if (immediate) {
      try {
        _run();
      } catch (_) {
        // Nobody has a handle to dispose it with.
        dispose();
        rethrow;
      }
    }
  }

  final void Function()? Function() _fn;
  final String _debugLabel;

  void Function()? _cleanup;
  bool _isDisposed = false;
  bool _isRunning = false;
  bool _isQueued = false;
  bool _isPaused = false;
  bool _missedWhilePaused = false;

  /// A notification came in while running (from the effect's own writes)
  /// and was let go.
  bool _ignoredWhileRunning = false;

  /// The scope this belongs to, if any.
  SignalScope? _owner;

  @override
  void _notify() {
    if (_isRunning) {
      _ignoredWhileRunning = true;
      return;
    }
    if (_isDisposed || _isQueued) return;
    if (_isPaused) {
      _missedWhilePaused = true;
      return;
    }
    _isQueued = true;
    _pending.add(this);
  }

  @override
  void _runJob() {
    _isQueued = false;
    if (_isDisposed) return;
    if (_isPaused) {
      _missedWhilePaused = true;
      return;
    }
    if (_sourcesChanged()) _run();
  }

  @override
  void _dropJob() {
    _isQueued = false;
    _resetNotifiedSources();
  }

  /// Runs the effect, tracking what it reads. Writes it makes are announced
  /// after it has finished.
  void _run() {
    if (_isDisposed || _isRunning) return;
    _isRunning = true;
    Stopwatch? watch;
    assert(() {
      watch = _debugStopwatch();
      return true;
    }());
    _startBatch();
    try {
      _runCleanup();
      final previous = _startTracking();
      void Function()? cleanup;
      try {
        cleanup = _fn();
      } finally {
        _isRunning = false;
        // Disposed by its own function: dispose() already unsubscribed.
        _endTracking(previous, subscribe: !_isDisposed);
        if (_isDisposed) _sources = const <ReadonlySignal<Object?>, int>{};
        if (_ignoredWhileRunning) {
          // The effect's own writes reached computeds it read; they would
          // otherwise wait for a read that never comes.
          _ignoredWhileRunning = false;
          _resetNotifiedSources();
        }
        assert(_debugEffectRan(this, watch));
      }
      if (_isDisposed) {
        _cleanup = cleanup;
        _runCleanup();
      } else {
        _cleanup = cleanup;
      }
    } finally {
      _endBatch();
    }
  }

  void _runCleanup() {
    final cleanup = _cleanup;
    if (cleanup == null) return;
    _cleanup = null;
    // Untracked: it may run inside another effect or computed (one that
    // disposes this effect), which must not depend on what it reads.
    final previous = _activeTarget;
    _activeTarget = null;
    try {
      cleanup();
    } catch (error, stack) {
      _reportError(error, stack, 'while running the cleanup of $_debugLabel');
    } finally {
      _activeTarget = previous;
    }
  }

  /// Runs the effect now, whether or not anything changed (even if paused).
  void trigger() {
    _run();
  }

  /// Stops reacting to changes until [resume].
  void pause() {
    _isPaused = true;
    assert(_debugTouched(this));
  }

  /// Starts reacting again, running once if something changed while paused.
  void resume() {
    if (!_isPaused) return;
    _isPaused = false;
    assert(_debugTouched(this));
    if (!_missedWhilePaused || _isDisposed) return;
    _missedWhilePaused = false;
    _startBatch();
    try {
      _notify();
    } finally {
      _endBatch();
    }
  }

  /// Whether [pause] is in force.
  bool get isPaused => _isPaused;

  /// Stops the effect for good and runs its cleanup.
  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    _runCleanup();
    _unsubscribeAll();
    if (!_isRunning) _sources = const <ReadonlySignal<Object?>, int>{};
    _owner?._forget(this);
    _owner = null;
    assert(_debugDisposed(this));
  }

  /// Whether this effect has been disposed.
  bool get isDisposed => _isDisposed;

  /// The signals and computed values read by the last run.
  Iterable<ReadonlySignal<Object?>> get dependencies => _sources.keys;

  @override
  String toString() => '$_debugLabel(deps: ${_sources.length})';
}

/// Creates an effect that runs the given function.
///
/// Shorthand for `Effect(fn)`.
Effect effect(
  void Function()? Function() fn, {
  String? debugLabel,
  bool immediate = true,
}) => Effect(fn, debugLabel: debugLabel, immediate: immediate);

/// Creates an effect from a function that needs no cleanup.
///
/// ```dart
/// watch(() => print('Count: ${count.value}'));
/// ```
Effect watch(void Function() fn, {String? debugLabel}) => Effect(() {
  fn();
  return null;
}, debugLabel: debugLabel);

/// Creates an effect that calls [callback] when the result of [selector]
/// changes.
///
/// Only the signals read by [selector] are tracked; [callback] runs
/// untracked. [equals] decides what counts as a change (default `==`).
///
/// ```dart
/// onChange(
///   () => user.value.name,
///   (name) => print('Name changed to: $name'),
/// );
/// ```
Effect onChange<T>(
  T Function() selector,
  void Function(T value) callback, {
  bool Function(T previous, T next)? equals,
  bool fireImmediately = true,
  String? debugLabel,
}) {
  late T previous;
  var first = true;
  return Effect(() {
    final current = selector();
    if (first) {
      first = false;
      previous = current;
      if (fireImmediately) untracked(() => callback(current));
      return null;
    }
    final same = equals == null
        ? previous == current
        : equals(previous, current);
    if (!same) {
      previous = current;
      untracked(() => callback(current));
    }
    return null;
  }, debugLabel: debugLabel ?? 'onChange');
}
