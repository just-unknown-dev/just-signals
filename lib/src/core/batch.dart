part of 'reactive.dart';

/// Runs [updates] as one change: listeners and effects run once, after it.
///
/// Values are written at once, so computed values read inside the batch are
/// already up to date; only the notifications wait.
///
/// ```dart
/// batch(() {
///   x.value = 10;
///   y.value = 20;
///   z.value = 30;
/// }); // Listeners and effects run once, here
/// ```
void batch(void Function() updates) {
  _startBatch();
  try {
    updates();
  } finally {
    _endBatch();
  }
}

/// A computed's cached value, whether it has one, its cached error and
/// stack, and its version.
typedef _ComputedState = (Object?, bool, Object?, StackTrace?, int);

/// What the innermost running [transaction] can undo.
class _TransactionFrame {
  /// Each signal written, with its value and version from before its first
  /// write.
  final Map<Signal<Object?>, (Object?, int)> signals =
      LinkedHashMap<Signal<Object?>, (Object?, int)>.identity();

  /// Each computed that recomputed, with its state from before.
  final Map<Computed<Object?>, _ComputedState> computeds =
      LinkedHashMap<Computed<Object?>, _ComputedState>.identity();

  bool get isEmpty => signals.isEmpty && computeds.isEmpty;

  /// Hands what this frame would undo to [outer], which may still fail.
  void mergeInto(_TransactionFrame outer) {
    for (final entry in signals.entries) {
      outer.signals.putIfAbsent(entry.key, () => entry.value);
    }
    for (final entry in computeds.entries) {
      outer.computeds.putIfAbsent(entry.key, () => entry.value);
    }
  }
}

/// The frame of the innermost running [transaction].
_TransactionFrame? _transactionFrame;

/// Runs [updates] as a [batch] that is undone if it throws.
///
/// If [updates] throws, every signal written inside it gets its old value
/// back, nobody is told about the abandoned values (computed values that
/// were read inside it included), and the error is rethrown. A transaction
/// inside another one undoes only its own writes.
///
/// ```dart
/// transaction(() {
///   balance.value -= 100;
///   if (balance.value < 0) throw InsufficientFundsException();
/// }); // Rolls back if the exception is thrown
/// ```
void transaction(void Function() updates) {
  final outer = _transactionFrame;
  final frame = _TransactionFrame();
  _transactionFrame = frame;
  _startBatch();
  try {
    updates();
    // Committed into the outer transaction, which may still fail.
    if (outer != null) frame.mergeInto(outer);
  } catch (_) {
    _transactionFrame = outer;
    _rollback(frame);
    rethrow;
  } finally {
    _transactionFrame = outer;
    _endBatch();
  }
}

/// Puts back every value saved in [frame].
void _rollback(_TransactionFrame frame) {
  if (frame.isEmpty) return;
  _globalVersion++;
  for (final MapEntry(key: signal, value: (original, originalVersion))
      in frame.signals.entries) {
    signal._restore(original);
    // Dependents that last saw the original value have nothing new to see.
    for (final target in signal._targets) {
      final sources = target._sources;
      if (sources[signal] == originalVersion) sources[signal] = signal._version;
    }
    if (signal._listenerVersion == originalVersion) {
      signal._listenerVersion = signal._version;
    }
    // Those that cached a value from inside the transaction look again.
    signal._notifyTargets();
  }
  for (final MapEntry(key: computed, value: saved) in frame.computeds.entries) {
    computed._restoreFromTransaction(saved);
  }
}
