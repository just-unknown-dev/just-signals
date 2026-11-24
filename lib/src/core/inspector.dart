part of 'reactive.dart';

/// The just_signals tab of Flutter DevTools.
///
/// In debug builds the tab lists every signal, computed value and effect of
/// the app with its value, shows what depends on what, logs changes as they
/// happen and can set values. Until the tab connects, the app only keeps a
/// weak reference to each one; release and profile builds keep nothing.
abstract final class SignalsDevTools {
  /// Whether debug builds serve the DevTools tab (true by default).
  ///
  /// Set it to false before the first signal is created to leave the tab
  /// out: nothing is recorded and no service extension is registered.
  static bool enabled = true;
}

/// What the inspector keeps about one listed node.
final class _InspectorEntry {
  _InspectorEntry(this.id, Object node) : ref = WeakReference(node);

  final int id;
  final WeakReference<Object> ref;

  /// Runs or computations while a tab was connected, and their times.
  int runs = 0;
  int totalMicros = 0;
  int lastMicros = -1;

  void ran(int micros) {
    runs++;
    if (micros < 0) return;
    lastMicros = micros;
    totalMicros += micros;
  }
}

/// The registry behind the DevTools tab (debug builds only: every call to
/// it sits inside an `assert`).
abstract final class _Inspector {
  static int _lastId = 0;

  /// Every listed node by id, oldest first.
  static final Map<int, _InspectorEntry> entries = <int, _InspectorEntry>{};

  static final Expando<_InspectorEntry> _entryOf = Expando('just_signals');

  /// The size at which [entries] is next swept of garbage-collected nodes
  /// (a Finalizer per node would cost several times more to create).
  static int _sweepAt = _minSweep;
  static const int _minSweep = 4096;

  /// Time since the last sweep while a tab is connected.
  static final Stopwatch _sinceSweep = Stopwatch();

  /// Descriptions of listeners, given by the widgets that add them.
  static final Expando<String Function()> listenerNames = Expando(
    'just_signals listener',
  );

  /// Whether a tab is connected. Changes are gathered only then.
  static bool watching = false;

  /// Whether the tab wants log entries.
  static bool logging = true;

  /// Log entries one update may carry; more are counted as dropped.
  static const int logBudget = 400;

  /// Preview lengths: in the list and the log, and in the details pane.
  static const int shortPreview = 120;
  static const int longPreview = 20000;

  // Gathered for the next update.
  static final Set<int> _added = <int>{};
  static final Set<int> _dirty = <int>{};
  static final Set<int> _removed = <int>{};
  static final List<LogEntry> _log = <LogEntry>[];
  static int _dropped = 0;
  static Timer? _timer;

  /// How long changes are gathered into one update.
  static Duration updateDelay = const Duration(milliseconds: 100);

  /// Lists [node]. The first one registers the service extension.
  static _InspectorEntry add(Object node) {
    if (_lastId == 0) InspectorService._register();
    final entry = _InspectorEntry(++_lastId, node);
    entries[entry.id] = entry;
    _entryOf[node] = entry;
    if (entries.length > _sweepAt) sweep();
    if (watching) {
      _added.add(entry.id);
      _schedule();
    }
    return entry;
  }

  /// Takes [node] off the list (it was disposed).
  static void remove(Object node) {
    final entry = _entryOf[node];
    if (entry == null) return;
    _entryOf[node] = null;
    if (!identical(entries.remove(entry.id), entry)) return;
    _gone(entry.id);
    _schedule();
  }

  /// A tab must hear that [id] is gone.
  static void _gone(int id) {
    if (!watching) return;
    if (!_added.remove(id)) _removed.add(id);
    _dirty.remove(id);
  }

  /// Drops the entries of garbage-collected nodes.
  static void sweep() {
    final dead = [
      for (final entry in entries.values)
        if (entry.ref.target == null) entry.id,
    ];
    for (final id in dead) {
      entries.remove(id);
      _gone(id);
    }
    _sweepAt = entries.length * 2 > _minSweep ? entries.length * 2 : _minSweep;
    _sinceSweep
      ..reset()
      ..start();
  }

  /// The entry of [node], listing it again when a disposed signal or
  /// computed is used (they work on after `dispose`; effects do not).
  static _InspectorEntry? entryFor(Object node) {
    final entry = _entryOf[node];
    if (entry != null) return entry;
    if (!SignalsDevTools.enabled || (node is Effect && node._isDisposed)) {
      return null;
    }
    return add(node);
  }

  /// The node listed as [id], or null when it is gone.
  static Object? nodeOf(int id) => entries[id]?.ref.target;

  /// [node]'s summary needs sending again.
  static void touch(Object node) {
    final entry = entryFor(node);
    if (entry == null) return;
    _dirty.add(entry.id);
    _schedule();
  }

  /// [node] ran (an effect) or computed (a computed) in [micros].
  static void ran(Object node, int micros) {
    final entry = entryFor(node);
    if (entry == null) return;
    entry.ran(micros);
    _dirty.add(entry.id);
    _schedule();
  }

  /// Logs [kind] for [node], with [value] as the new value.
  static void log(
    Object node,
    String label,
    LogKind kind, {
    Object? value,
    bool hasValue = false,
    int micros = -1,
  }) {
    final entry = entryFor(node);
    if (entry == null) return;
    _dirty.add(entry.id);
    _schedule();
    if (!logging) return;
    if (_log.length >= logBudget) {
      _dropped++;
      return;
    }
    _log.add(
      LogEntry(
        time: DateTime.now().microsecondsSinceEpoch,
        id: entry.id,
        label: label,
        kind: kind,
        value: hasValue ? preview(value, shortPreview) : null,
        micros: micros,
      ),
    );
  }

  /// A stopwatch, started, when a tab is connected.
  static Stopwatch? stopwatch() => watching ? (Stopwatch()..start()) : null;

  static void _schedule() {
    if (_timer != null || !watching) return;
    _timer = Timer(updateDelay, flush);
  }

  /// Sends what was gathered now.
  static void flush() {
    _timer?.cancel();
    _timer = null;
    final update = takeUpdate();
    if (!update.isEmpty) InspectorService._post(update);
  }

  /// What was gathered, which is then forgotten.
  static InspectorUpdate takeUpdate() {
    // Collected nodes leave the tab within about a second of a change.
    if (_sinceSweep.elapsedMilliseconds >= 1000) sweep();
    final added = <NodeSummary>[];
    final changed = <NodeSummary>[];
    for (final id in _added) {
      final summary = summaryOf(id);
      if (summary != null) added.add(summary);
    }
    for (final id in _dirty) {
      if (_added.contains(id)) continue;
      final summary = summaryOf(id);
      if (summary != null) changed.add(summary);
    }
    final update = InspectorUpdate(
      added: added,
      changed: changed,
      removed: _removed.toList(growable: false),
      log: List.of(_log),
      dropped: _dropped,
    );
    clearGathered();
    return update;
  }

  static void clearGathered() {
    _added.clear();
    _dirty.clear();
    _removed.clear();
    _log.clear();
    _dropped = 0;
    _timer?.cancel();
    _timer = null;
  }

  /// The listed nodes still alive, dropping those that are not.
  static List<NodeSummary> list() {
    sweep();
    return [
      for (final entry in entries.values)
        if (entry.ref.target case final node?) summarize(entry, node),
    ];
  }

  static NodeSummary? summaryOf(int id) {
    final entry = entries[id];
    final node = entry?.ref.target;
    return node == null ? null : summarize(entry!, node);
  }

  // ---------------------------------------------------------------------------
  // Describing nodes
  // ---------------------------------------------------------------------------

  static NodeSummary summarize(_InspectorEntry entry, Object node) =>
      untracked(() {
        switch (node) {
          case Computed<Object?>():
            final value = node._hasValue ? node._cached : null;
            return NodeSummary(
              id: entry.id,
              kind: NodeKind.computed,
              type: _typeName(node),
              label: node._debugLabel,
              status: _computedStatus(node),
              value: node._hasValue
                  ? preview(value, shortPreview)
                  : node._error != null
                  ? preview(node._error, shortPreview)
                  : null,
              valueType: node._hasValue ? _typeName(value) : null,
              version: node._version,
              runs: entry.runs,
              lastMicros: entry.lastMicros,
              totalMicros: entry.totalMicros,
              sources: node._sources.length,
              targets: node._targets.length,
              listeners: node._listeners.length,
              scope: node._owner?._debugLabel,
              editable:
                  node is WritableComputed<Object?> &&
                  node._hasValue &&
                  _isEditable(value),
            );
          case Signal<Object?>():
            final value = node._value;
            return NodeSummary(
              id: entry.id,
              kind: NodeKind.signal,
              type: _typeName(node),
              label: node._debugLabel,
              status: node._isObserved ? NodeStatus.watched : NodeStatus.unused,
              value: preview(value, shortPreview),
              valueType: _typeName(value),
              version: node._version,
              targets: node._targets.length,
              listeners: node._listeners.length,
              scope: node._owner?._debugLabel,
              editable: _isEditable(value),
            );
          case Effect():
            return NodeSummary(
              id: entry.id,
              kind: NodeKind.effect,
              type: _typeName(node),
              label: node._debugLabel,
              status: node._isPaused ? NodeStatus.paused : NodeStatus.active,
              runs: entry.runs,
              lastMicros: entry.lastMicros,
              totalMicros: entry.totalMicros,
              sources: node._sources.length,
              scope: node._owner?._debugLabel,
            );
          default:
            throw StateError('not a signal, computed or effect: $node');
        }
      });

  static NodeStatus _computedStatus(Computed<Object?> c) {
    if (c._error != null) return NodeStatus.error;
    if (!c._hasValue) return NodeStatus.unread;
    if (!c._isObserved) return NodeStatus.lazy;
    return _looksStale(c, 0) ? NodeStatus.stale : NodeStatus.fresh;
  }

  /// Whether a source of [c] changed since it last computed, without
  /// reading anything. (Its stale flag says only that one may have: it is
  /// also set when something starts watching it.)
  static bool _looksStale(Computed<Object?> c, int depth) {
    if (c._flags & Computed._dirty != 0) return true;
    if (depth > 32) return false; // a broken cycle's sources point back
    for (final MapEntry(key: source, value: version) in c._sources.entries) {
      if (source._version != version) return true;
      if (source is Computed<Object?> && _looksStale(source, depth + 1)) {
        return true;
      }
    }
    return false;
  }

  static bool _isEditable(Object? value) =>
      value == null || value is bool || value is num || value is String;

  static String _typeName(Object? value) => value.runtimeType.toString();

  static String _labelOf(Object node) => switch (node) {
    ReadonlySignal<Object?>() => node._debugLabel,
    Effect() => node._debugLabel,
    _ => '$node',
  };

  static NodeKind _kindOf(Object node) => switch (node) {
    Computed<Object?>() => NodeKind.computed,
    Effect() => NodeKind.effect,
    _ => NodeKind.signal,
  };

  static NodeRef _ref(Object node) => NodeRef(
    id: entryFor(node)?.id,
    kind: _kindOf(node),
    label: _labelOf(node),
  );

  static Iterable<Object> _sourcesOf(Object node) =>
      node is _Target ? node._sources.keys : const <Object>[];

  static Iterable<Object> _targetsOf(Object node) =>
      node is ReadonlySignal<Object?> ? node._targets : const <Object>[];

  /// Everything the details pane shows about [id], or null when it is gone.
  static NodeDetails? details(int id) {
    final entry = entries[id];
    final node = entry?.ref.target;
    if (node == null) return null;
    return untracked(() {
      final summary = summarize(entry!, node);
      Object? value;
      var hasValue = false;
      String? error;
      String? errorStack;
      var customEquals = false;
      switch (node) {
        case Computed<Object?>():
          hasValue = node._hasValue;
          value = node._cached;
          final e = node._error;
          if (e != null) {
            error = preview(e, longPreview);
            errorStack = _trimStack(node._errorStack);
          }
          customEquals = node._hasCustomEquals;
        case Signal<Object?>():
          hasValue = true;
          value = node._value;
      }
      final listeners = node is ReadonlySignal<Object?>
          ? [
              for (final MapEntry(key: listener, value: count)
                  in node._listeners.entries)
                count > 1
                    ? '${describeListener(listener)} (added $count times)'
                    : describeListener(listener),
            ]
          : const <String>[];
      return NodeDetails(
        summary: summary,
        fullValue: hasValue ? preview(value, longPreview) : null,
        error: error,
        errorStack: errorStack,
        sources: [for (final s in _sourcesOf(node)) _ref(s)],
        targets: [for (final t in _targetsOf(node)) _ref(t)],
        listeners: listeners,
        customEquals: customEquals,
      );
    });
  }

  static String? _trimStack(StackTrace? stack) {
    if (stack == null) return null;
    final lines = '$stack'.trimRight().split('\n');
    return lines.length <= 40
        ? lines.join('\n')
        : '${lines.take(40).join('\n')}\n…';
  }

  static final RegExp _functionName = RegExp(r"from Function '([^'@]+)");

  /// What the details pane says about [listener]: the widget that added it,
  /// or the function's name.
  static String describeListener(VoidCallback listener) {
    final describe = listenerNames[listener];
    if (describe != null) {
      try {
        return describe();
      } catch (_) {
        // Fall back to the function.
      }
    }
    final text = '$listener';
    final name = _functionName.firstMatch(text)?.group(1);
    return name != null ? '$name()' : 'a closure';
  }

  /// The nodes around [id]: what it reads and what reads it, up to [depth]
  /// links away each way.
  static GraphSlice graph(int id, int depth, {int maxNodes = 80}) {
    final focus = nodeOf(id);
    if (focus == null) throw StateError('that node is gone');
    return untracked(() {
      final depthOf = LinkedHashMap<Object, int>.identity()..[focus] = 0;
      var truncated = false;
      void walk(Iterable<Object> Function(Object) next, int sign) {
        var frontier = <Object>[focus];
        for (var d = 1; d <= depth && frontier.isNotEmpty; d++) {
          final found = <Object>[];
          for (final node in frontier) {
            for (final other in next(node)) {
              if (depthOf.containsKey(other)) continue;
              if (depthOf.length >= maxNodes) {
                truncated = true;
                continue;
              }
              depthOf[other] = d * sign;
              found.add(other);
            }
          }
          frontier = found;
        }
        if (frontier.any((n) => next(n).isNotEmpty)) truncated = true;
      }

      walk(_sourcesOf, -1);
      walk(_targetsOf, 1);
      final ids = <Object, int>{
        for (final node in depthOf.keys) node: entryFor(node)?.id ?? -1,
      };
      return GraphSlice(
        focus: id,
        nodes: [
          for (final MapEntry(key: node, value: depth) in depthOf.entries)
            if (ids[node]! >= 0)
              (node: summarize(_entryOf[node]!, node), depth: depth),
        ],
        edges: [
          for (final node in depthOf.keys)
            for (final source in _sourcesOf(node))
              if (depthOf.containsKey(source) &&
                  ids[source]! >= 0 &&
                  ids[node]! >= 0)
                (ids[source]!, ids[node]!),
        ],
        truncated: truncated,
      );
    });
  }

  // ---------------------------------------------------------------------------
  // Previews
  // ---------------------------------------------------------------------------

  /// [value] as text of at most about [max] characters. Strings are quoted;
  /// lists, sets and maps show their first items.
  static String preview(Object? value, int max) {
    String text;
    try {
      text = _preview(value, max, 0);
    } catch (e) {
      text = '<toString threw ${e.runtimeType}>';
    }
    return text.length <= max ? text : '${text.substring(0, max)}…';
  }

  static String _preview(Object? value, int max, int depth) {
    if (value is String) {
      final cut = value.length > max ? value.substring(0, max) : value;
      return jsonEncode(cut);
    }
    if (depth > 2 && (value is Iterable || value is Map)) return '…';
    if (value is Map) {
      final b = StringBuffer('{');
      var shown = 0;
      for (final MapEntry(:key, :value) in value.entries) {
        if (b.length >= max) break;
        if (shown > 0) b.write(', ');
        b
          ..write(_preview(key, max, depth + 1))
          ..write(': ')
          ..write(_preview(value, max, depth + 1));
        shown++;
      }
      final rest = value.length - shown;
      if (rest > 0) b.write('${shown > 0 ? ', ' : ''}… +$rest');
      b.write('}');
      return b.toString();
    }
    if (value is Iterable) {
      final (open, close) = switch (value) {
        List() => ('[', ']'),
        Set() => ('{', '}'),
        _ => ('(', ')'),
      };
      final b = StringBuffer(open);
      var shown = 0;
      for (final item in value) {
        if (b.length >= max) break;
        if (shown > 0) b.write(', ');
        b.write(_preview(item, max, depth + 1));
        shown++;
      }
      // Only lists and sets know their length without walking.
      if (value is List || value is Set) {
        final rest = value.length - shown;
        if (rest > 0) b.write('${shown > 0 ? ', ' : ''}… +$rest');
      } else if (b.length >= max) {
        b.write(', …');
      }
      b.write(close);
      return b.toString();
    }
    return '$value';
  }

  // ---------------------------------------------------------------------------
  // What the tab can do
  // ---------------------------------------------------------------------------

  static Object _node(int id) =>
      nodeOf(id) ??
      (throw StateError('that signal is gone (disposed or collected)'));

  /// Sets the value of the signal or writable computed [id] to [json],
  /// read as [type] (an [EditType] name).
  static void setValue(int id, Object? json, String type) {
    final node = _node(id);
    final edit =
        EditType.forType(type) ??
        (throw ArgumentError('cannot set a value of type $type'));
    final Object? value = switch ((edit, json)) {
      (EditType.nullValue, _) => null,
      (EditType.boolValue, final bool b) => b,
      (EditType.intValue, final num n) when n == n.truncate() => n.toInt(),
      (EditType.doubleValue, final num n) => n.toDouble(),
      (EditType.stringValue, final String s) => s,
      _ => throw ArgumentError('"$json" is not a ${edit.typeName}'),
    };
    try {
      switch (node) {
        case WritableComputed<Object?>():
          node.value = value;
        case Signal<Object?>():
          node.value = value;
        default:
          throw ArgumentError('only a signal or a writable computed is set');
      }
    } on TypeError {
      throw ArgumentError(
        '${_typeName(node)} cannot hold ${value == null ? 'null' : 'a ${edit.typeName}'}',
      );
    }
  }

  /// Tells the dependents of signal [id] again, or recomputes computed
  /// [id].
  static void notify(int id) {
    switch (_node(id)) {
      case final Computed<Object?> c:
        c.invalidate();
        // A computed nothing watches waits for a read; read it now.
        try {
          c.peek();
        } catch (_) {
          // Kept as the computed's error, which the tab shows.
        }
      case final Signal<Object?> s:
        s.forceSet(s._value);
      default:
        throw ArgumentError('only a signal or a computed notifies');
    }
  }

  /// Runs, pauses or resumes effect [id].
  static void effect(int id, String action) {
    final node = _node(id);
    if (node is! Effect) throw ArgumentError('that is not an effect');
    switch (action) {
      case 'run':
        node.trigger();
      case 'pause':
        node.pause();
      case 'resume':
        node.resume();
      default:
        throw ArgumentError('unknown effect action "$action"');
    }
    touch(node);
  }

  /// Zeroes the run counts and times.
  static void resetCounters() {
    for (final entry in entries.values) {
      entry
        ..runs = 0
        ..totalMicros = 0
        ..lastMicros = -1;
    }
  }
}

// -----------------------------------------------------------------------------
// Hooks: each returns true and is called inside an `assert`, so release and
// profile builds leave them out.
// -----------------------------------------------------------------------------

/// [node] (a signal, computed or effect) was created.
bool _debugCreated(Object node) {
  if (SignalsDevTools.enabled) _Inspector.add(node);
  return true;
}

/// [node] was disposed.
bool _debugDisposed(Object node) {
  _Inspector.remove(node);
  return true;
}

/// Something the summary of [node] shows changed (its dependents, its
/// listeners, its state).
bool _debugTouched(Object node) {
  if (_Inspector.watching) _Inspector.touch(node);
  return true;
}

/// Signal [signal] got [value] ([kind] says how).
bool _debugSignalSet(Signal<Object?> signal, Object? value, LogKind kind) {
  if (_Inspector.watching) {
    _Inspector.log(
      signal,
      signal._debugLabel,
      kind,
      value: value,
      hasValue: true,
    );
  }
  return true;
}

/// A stopwatch for a run or computation, when a tab is connected.
Stopwatch? _debugStopwatch() => _Inspector.stopwatch();

/// Computed [computed] computed (timed by [watch]); [change] says whether
/// its value changed or it failed.
bool _debugComputed(
  Computed<Object?> computed,
  Stopwatch? watch, {
  LogKind? change,
}) {
  if (!_Inspector.watching) return true;
  final micros = watch?.elapsedMicroseconds ?? -1;
  _Inspector.ran(computed, micros);
  if (change != null) {
    _Inspector.log(
      computed,
      computed._debugLabel,
      change,
      value: change == LogKind.error ? computed._error : computed._cached,
      hasValue: true,
      micros: micros,
    );
  }
  return true;
}

/// Effect [effect] ran (timed by [watch]).
bool _debugEffectRan(Effect effect, Stopwatch? watch) {
  if (!_Inspector.watching) return true;
  final micros = watch?.elapsedMicroseconds ?? -1;
  _Inspector.ran(effect, micros);
  _Inspector.log(effect, effect._debugLabel, LogKind.effect, micros: micros);
  return true;
}

/// Names [listener] in the DevTools tab with what [describe] returns, such
/// as the widget that added it. Call it inside an `assert`.
@internal
bool debugDescribeSignalListener(
  VoidCallback listener,
  String Function() describe,
) {
  _Inspector.listenerNames[listener] = describe;
  return true;
}
