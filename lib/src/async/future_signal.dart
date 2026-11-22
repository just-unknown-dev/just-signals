library;

import 'dart:async';

import '../core/reactive.dart';
import 'async_signal.dart';

/// A signal that wraps a Future for one-shot async operations.
///
/// Unlike AsyncSignal, FutureSignal is initialized with a future immediately
/// and is intended for operations that complete once.
///
/// ```dart
/// final config = FutureSignal(() => loadConfig());
///
/// SignalBuilder(
///   signal: config,
///   builder: (_, snapshot, __) {
///     if (snapshot.isLoading) return CircularProgressIndicator();
///     if (snapshot.hasError) return Text('Error');
///     return Text('Loaded: ${snapshot.data}');
///   },
/// );
/// ```
class FutureSignal<T> extends Signal<SignalSnapshot<T>> {
  /// Creates a future signal that immediately starts the operation.
  FutureSignal(Future<T> Function() futureBuilder, {String? debugLabel})
    : super(
        SignalSnapshot<T>.loading(),
        debugLabel: debugLabel ?? 'FutureSignal<$T>',
      ) {
    _execute(futureBuilder);
  }

  /// Creates a future signal from an existing future.
  FutureSignal.from(Future<T> future, {String? debugLabel})
    : super(
        SignalSnapshot<T>.loading(),
        debugLabel: debugLabel ?? 'FutureSignal<$T>',
      ) {
    _execute(() => future);
  }

  /// Creates a future signal that waits for [execute].
  FutureSignal.lazy({String? debugLabel})
    : super(
        SignalSnapshot<T>.idle(),
        debugLabel: debugLabel ?? 'FutureSignal<$T>',
      );

  /// Counts operations, so only the latest one may write its outcome.
  int _generation = 0;
  bool _isCompleted = false;
  bool _isCancelled = false;

  /// Whether the future has completed.
  bool get isCompleted => _isCompleted;

  /// Whether the operation was cancelled.
  bool get isCancelled => _isCancelled;

  /// The current data.
  T? get data => value.data;

  /// Whether has data.
  bool get hasData => value.hasData;

  /// Whether has error.
  bool get hasError => value.hasError;

  /// Whether is loading.
  bool get isLoading => value.isLoading;

  Future<void> _execute(Future<T> Function() futureBuilder) async {
    final generation = ++_generation;
    value = SignalSnapshot<T>.loading();

    try {
      final result = await futureBuilder();
      if (generation != _generation) return;
      _isCompleted = true;
      value = SignalSnapshot<T>.withData(result);
    } catch (e, st) {
      if (generation != _generation) return;
      _isCompleted = true;
      value = SignalSnapshot<T>.withError(e, st);
    }
  }

  /// Runs [futureBuilder] (for lazy signals). An operation already in
  /// progress is overtaken: its outcome is ignored.
  Future<void> execute(Future<T> Function() futureBuilder) {
    if (_isCompleted) {
      throw StateError('FutureSignal has already completed');
    }
    _isCancelled = false;
    return _execute(futureBuilder);
  }

  /// Ignores the outcome of the operation in progress.
  void cancel() {
    _isCancelled = true;
    _generation++;
  }

  /// Goes back to idle, ignoring any operation in progress, so [execute]
  /// can run again.
  void reset() {
    _generation++;
    _isCompleted = false;
    _isCancelled = false;
    value = SignalSnapshot<T>.idle();
  }

  @override
  void dispose() {
    _generation++;
    super.dispose();
  }
}

/// A signal that waits for a list of futures.
///
/// The futures are already running when they are passed in; the signal
/// holds their results, in order, once all have finished, or the first
/// error.
class FutureListSignal<T> extends Signal<SignalSnapshot<List<T>>> {
  /// Creates a signal that waits for all of [futures].
  FutureListSignal(List<Future<T>> futures, {String? debugLabel})
    : super(
        SignalSnapshot<List<T>>.loading(),
        debugLabel: debugLabel ?? 'FutureListSignal<$T>',
      ) {
    _wait(futures);
  }

  bool _isDisposed = false;

  Future<void> _wait(List<Future<T>> futures) async {
    try {
      final results = await Future.wait(futures);
      if (_isDisposed) return;
      value = SignalSnapshot<List<T>>.withData(results);
    } catch (e, st) {
      if (_isDisposed) return;
      value = SignalSnapshot<List<T>>.withError(e, st);
    }
  }

  /// The results, once all futures have finished.
  List<T>? get data => value.data;

  /// Whether all futures have finished successfully.
  bool get hasData => value.hasData;

  @override
  void dispose() {
    _isDisposed = true;
    super.dispose();
  }
}

/// A future signal that waits for a quiet moment before running.
///
/// Useful for search inputs where you want to wait for the user to stop
/// typing. Only the latest operation counts: a slower earlier one that
/// finishes afterwards is ignored.
class DebouncedFutureSignal<T> extends Signal<SignalSnapshot<T>> {
  /// Creates an idle signal that waits [duration] before each operation.
  DebouncedFutureSignal({required this.duration, String? debugLabel})
    : super(
        SignalSnapshot<T>.idle(),
        debugLabel: debugLabel ?? 'DebouncedFutureSignal<$T>',
      );

  /// How long [schedule] waits for no further calls before running.
  final Duration duration;
  Timer? _debounceTimer;

  /// Counts operations, so only the latest one may write its outcome.
  int _generation = 0;

  /// Runs [futureBuilder] after [duration], unless called again first.
  void schedule(Future<T> Function() futureBuilder) {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(duration, () => _execute(futureBuilder));
  }

  /// Runs [futureBuilder] now, dropping a scheduled one.
  void executeNow(Future<T> Function() futureBuilder) {
    _debounceTimer?.cancel();
    _debounceTimer = null;
    _execute(futureBuilder);
  }

  Future<void> _execute(Future<T> Function() futureBuilder) async {
    final generation = ++_generation;
    value = SignalSnapshot<T>.loading();
    try {
      final result = await futureBuilder();
      if (generation != _generation) return;
      value = SignalSnapshot<T>.withData(result);
    } catch (e, st) {
      if (generation != _generation) return;
      value = SignalSnapshot<T>.withError(e, st);
    }
  }

  /// Drops a scheduled operation and ignores the outcome of a running one.
  void cancel() {
    _debounceTimer?.cancel();
    _debounceTimer = null;
    _generation++;
  }

  /// The current data.
  T? get data => value.data;

  /// Whether has data.
  bool get hasData => value.hasData;

  /// Whether is loading.
  bool get isLoading => value.isLoading;

  @override
  void dispose() {
    cancel();
    super.dispose();
  }
}

/// Creates a future signal.
FutureSignal<T> futureSignal<T>(
  Future<T> Function() futureBuilder, {
  String? debugLabel,
}) => FutureSignal(futureBuilder, debugLabel: debugLabel);
