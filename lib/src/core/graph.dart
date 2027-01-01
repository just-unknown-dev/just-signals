part of 'reactive.dart';

/// The computed or effect whose reads are being recorded, if any.
_Target? _activeTarget;

/// Bumped by every notifying write, so a [Computed] nobody watches can tell
/// in one comparison that nothing anywhere has changed since it last ran.
int _globalVersion = 0;

/// How many batches are open. Listener calls and effect runs wait while it
/// is above zero.
int _batchDepth = 0;

/// Work waiting for the outermost batch to end.
List<_Job> _pending = <_Job>[];

/// The list being worked through while [_pending] collects the next round.
List<_Job> _running = <_Job>[];

/// How many times one listener job or effect may run in one flush before it
/// is called a cycle (effects or listeners that keep changing each other's
/// signals). Runs are only counted once a flush is this many rounds long, so
/// a long chain of effects, each running once, is fine.
const int _maxFlushRuns = 100;

/// A hard stop for a flush that never repeats a job but never ends either.
const int _maxFlushRounds = 100000;

/// An error thrown by [FlutterError.onError] itself while a batch was open,
/// kept until the outermost batch has finished its work.
Object? _escapedError;
StackTrace? _escapedStack;

/// Something that runs when a batch ends.
abstract class _Job {
  /// Does the queued work.
  void _runJob();

  /// Forgets the work without doing it (used when a cycle is broken off).
  void _dropJob();
}

/// Something that reads signals and wants to know when they change: a
/// [Computed] or an [Effect].
mixin _Target {
  /// The sources read during the last run, with the version each had then,
  /// in the order they were first read.
  Map<ReadonlySignal<Object?>, int> _sources =
      const <ReadonlySignal<Object?>, int>{};

  /// The sources read so far during the run in progress.
  Map<ReadonlySignal<Object?>, int>? _tracking;

  /// A source may have changed.
  void _notify();

  /// Starts recording reads. Returns the target that was active before.
  _Target? _startTracking() {
    final previous = _activeTarget;
    _activeTarget = this;
    _tracking = LinkedHashMap<ReadonlySignal<Object?>, int>.identity();
    return previous;
  }

  /// Records that [source] was read, at its current version.
  void _track(ReadonlySignal<Object?> source) {
    _tracking?[source] = source._version;
  }

  /// Stops recording, makes the recorded reads the new [_sources] and, when
  /// [subscribe] is true, moves the subscriptions over to them.
  void _endTracking(_Target? previous, {required bool subscribe}) {
    _activeTarget = previous;
    final next = _tracking ?? const <ReadonlySignal<Object?>, int>{};
    _tracking = null;
    final old = _sources;
    _sources = next;
    if (!subscribe) return;
    for (final source in old.keys) {
      if (!next.containsKey(source)) source._removeTarget(this);
    }
    for (final source in next.keys) {
      if (!old.containsKey(source)) source._addTarget(this);
    }
  }

  /// Subscribes to every source of the last run.
  void _subscribeAll() {
    for (final source in _sources.keys) {
      source._addTarget(this);
    }
  }

  /// Drops every subscription.
  void _unsubscribeAll() {
    for (final source in _sources.keys) {
      source._removeTarget(this);
    }
  }

  /// Whether any source has a newer version than the one last read.
  ///
  /// Computed sources are brought up to date first, so a computed that
  /// recomputed to an equal value does not count as a change.
  bool _sourcesChanged() {
    final sources = _sources;
    for (final source in sources.keys) {
      if (source is Computed<Object?>) source._refresh();
      if (source._version != sources[source]) return true;
    }
    return false;
  }

  /// Lets the computed sources (and theirs) announce their next change.
  ///
  /// A computed tells its dependents about a change once, then waits to be
  /// read. When this target let a notification go unread (it was running,
  /// or its queued run was dropped), the computeds would wait forever.
  void _resetNotifiedSources() {
    for (final source in _sources.keys) {
      if (source is Computed<Object?>) source._resetNotified();
    }
  }
}

void _startBatch() {
  _batchDepth++;
}

/// Closes a batch. Closing the outermost one runs the queued work.
void _endBatch() {
  if (_batchDepth > 1) {
    _batchDepth--;
    return;
  }
  // Stay inside the batch while flushing, so writes made by listeners and
  // effects join the queue instead of starting a flush of their own.
  final previousTarget = _activeTarget;
  _activeTarget = null;
  var rounds = 0;
  // Runs per job, counted only once the flush gets long.
  Map<_Job, int>? runs;
  Object? escaped;
  StackTrace? escapedStack;
  try {
    while (_pending.isNotEmpty) {
      if (++rounds > _maxFlushRuns) runs ??= Map<_Job, int>.identity();
      final jobs = _pending;
      _pending = _running;
      _running = jobs;
      for (var i = 0; i < jobs.length; i++) {
        final job = jobs[i];
        if (runs != null) {
          final count = runs[job] = (runs[job] ?? 0) + 1;
          if (count > _maxFlushRuns || rounds > _maxFlushRounds) {
            _abandonQueue();
            throw StateError(
              'just_signals: a listener or effect ran more than '
              '$_maxFlushRuns times in one update. Listeners and effects '
              "are changing each other's signals in a loop.",
            );
          }
        }
        try {
          job._runJob();
        } catch (error, stack) {
          _reportError(
            error,
            stack,
            'while running signal listeners and effects',
          );
        }
      }
      jobs.clear();
    }
  } finally {
    _activeTarget = previousTarget;
    _batchDepth--;
    // Taken in any case, so it never comes out of a later, unrelated batch
    // (a loop error thrown above wins over it).
    escaped = _escapedError;
    escapedStack = _escapedStack;
    _escapedError = null;
    _escapedStack = null;
  }
  if (escaped != null) Error.throwWithStackTrace(escaped, escapedStack!);
}

void _abandonQueue() {
  for (final job in _running) {
    job._dropJob();
  }
  for (final job in _pending) {
    job._dropJob();
  }
  _running.clear();
  _pending.clear();
}

/// Reports an error thrown by a listener, an effect or a cleanup without
/// stopping the others, the way [ChangeNotifier] does.
///
/// Some apps make [FlutterError.onError] rethrow. Inside a batch that error
/// waits until the outermost batch has run all its work, so no listener or
/// effect is left queued for good; then it is thrown.
void _reportError(Object error, StackTrace stack, String context) {
  final details = FlutterErrorDetails(
    exception: error,
    stack: stack,
    library: 'just_signals',
    context: ErrorDescription(context),
  );
  if (_batchDepth == 0) {
    FlutterError.reportError(details);
    return;
  }
  try {
    FlutterError.reportError(details);
  } catch (escaped, escapedStack) {
    if (_escapedError == null) {
      _escapedError = escaped;
      _escapedStack = escapedStack;
    }
  }
}

/// Runs [fn] without recording the signals it reads as dependencies of the
/// surrounding [Computed] or [Effect].
///
/// ```dart
/// effect(() {
///   final id = selectedId.value; // tracked
///   final all = untracked(() => items.value); // not tracked
///   print(all[id]);
///   return null;
/// });
/// ```
T untracked<T>(T Function() fn) {
  final previous = _activeTarget;
  _activeTarget = null;
  try {
    return fn();
  } finally {
    _activeTarget = previous;
  }
}
