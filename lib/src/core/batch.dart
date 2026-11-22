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

/// The values saved by the innermost running [transaction]: each signal
/// written in it, with the value and version from before its first write.
Map<Signal<Object?>, (Object?, int)>? _transactionFrame;

/// Runs [updates] as a [batch] that is undone if it throws.
///
/// If [updates] throws, every signal written inside it gets its old value
/// back, nobody is told about the abandoned values, and the error is
/// rethrown. A transaction inside another one undoes only its own writes.
///
/// ```dart
/// transaction(() {
///   balance.value -= 100;
///   if (balance.value < 0) throw InsufficientFundsException();
/// }); // Rolls back if the exception is thrown
/// ```
void transaction(void Function() updates) {
  final outer = _transactionFrame;
  final frame = <Signal<Object?>, (Object?, int)>{};
  _transactionFrame = frame;
  _startBatch();
  try {
    updates();
    if (outer != null) {
      // Committed into the outer transaction, which may still fail.
      for (final entry in frame.entries) {
        outer.putIfAbsent(entry.key, () => entry.value);
      }
    }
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
void _rollback(Map<Signal<Object?>, (Object?, int)> frame) {
  if (frame.isEmpty) return;
  _globalVersion++;
  for (final MapEntry(key: signal, value: (original, originalVersion))
      in frame.entries) {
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
}
