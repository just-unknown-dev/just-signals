// The tab's state: the app's signals as the app last described them, the
// selection, the log, and the filters. It reaches the app through an
// [InspectorTransport].

// The wire format is internal to just_signals, which ships this app.
// ignore_for_file: implementation_imports, invalid_use_of_internal_member

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:just_signals/src/devtools/inspector_wire.dart';

export 'package:just_signals/src/devtools/inspector_wire.dart';

/// How the tab talks to the app.
abstract interface class InspectorTransport {
  /// Calls the app's inspector service. The reply is `{'ok': true, ...}` or
  /// `{'ok': false, 'error': ...}`.
  Future<Map<String, Object?>> call(String method, Map<String, Object?> args);

  /// The events the app posts: (kind, data).
  Stream<(String, Map<String, Object?>)> get events;

  /// Has the app's isolate collect garbage, so signals nothing holds leave
  /// the list. False when it cannot.
  Future<bool> collectGarbage();
}

/// A call the app refused.
final class InspectorCallException implements Exception {
  /// Creates the exception.
  const InspectorCallException(this.message);

  /// What the app said.
  final String message;

  @override
  String toString() => message;
}

/// The orders the list can be sorted in.
enum NodeSort {
  /// As they were created.
  created('Creation order'),

  /// By label.
  name('Name'),

  /// Most changes (or runs) first.
  changes('Most changes'),

  /// Slowest last run or computation first.
  slowest('Slowest'),

  /// Most recently changed first.
  recent('Recently changed');

  const NodeSort(this.label);

  /// What the sort menu says.
  final String label;
}

/// The state of the tab.
class InspectorController extends ChangeNotifier {
  /// Creates a controller that talks to the app through [transport]. Call
  /// [start] to connect.
  InspectorController(this._transport);

  final InspectorTransport _transport;

  /// How many log entries are kept; older ones go.
  static const int logLimit = 5000;

  /// How often the tab tells the app it is still there.
  static const Duration pingInterval = Duration(seconds: 15);

  /// How long a changed row stays highlighted.
  static const Duration pulse = Duration(milliseconds: 1500);

  String? _session;
  StreamSubscription<(String, Map<String, Object?>)>? _events;
  Timer? _ping;
  Timer? _settle;
  bool _disposed = false;

  /// Why the tab cannot show the app (it speaks another protocol, or the
  /// connection failed); null while all is well.
  String? get failure => _failure;
  String? _failure;

  /// Whether the first list has arrived.
  bool get isReady => _ready;
  bool _ready = false;

  /// A message about the last action, such as why a value was not set.
  String? get notice => _notice;
  String? _notice;

  /// The app's just_signals version.
  String? get appVersion => _appVersion;
  String? _appVersion;

  // ---------------------------------------------------------------------------
  // Nodes
  // ---------------------------------------------------------------------------

  /// In creation order (map literals keep it).
  final Map<int, NodeSummary> _nodes = {};

  /// When each node last changed (this clock, in milliseconds).
  final Map<int, int> _changedAt = {};

  /// Every node, oldest first.
  Iterable<NodeSummary> get nodes => _nodes.values;

  /// The node with [id], if listed.
  NodeSummary? node(int id) => _nodes[id];

  /// How many nodes of [kind] are listed.
  int count(NodeKind kind) => _nodes.values.where((n) => n.kind == kind).length;

  /// How far (0 to 1) the highlight of [id]'s last change has faded; null
  /// when it is not highlighted.
  double? pulseOf(int id) {
    final at = _changedAt[id];
    if (at == null) return null;
    final age = _now() - at;
    if (age >= pulse.inMilliseconds) return null;
    return age / pulse.inMilliseconds;
  }

  /// The clock, in milliseconds (tests replace it).
  @visibleForTesting
  int Function() now = () => DateTime.now().millisecondsSinceEpoch;
  int _now() => now();

  // ---------------------------------------------------------------------------
  // Filters
  // ---------------------------------------------------------------------------

  /// The search text: matches labels, types, scopes and values.
  String get query => _query;
  String _query = '';
  set query(String value) {
    if (value == _query) return;
    _query = value;
    _changedList();
  }

  /// The kinds shown.
  Set<NodeKind> get kinds => _kinds;
  Set<NodeKind> _kinds = {...NodeKind.values};

  /// Shows or hides [kind].
  void toggleKind(NodeKind kind) {
    final next = {..._kinds};
    if (!next.remove(kind)) next.add(kind);
    _kinds = next;
    _changedList();
  }

  /// Whether signals and computeds nothing depends on are hidden.
  bool get hideUnused => _hideUnused;
  bool _hideUnused = false;
  set hideUnused(bool value) {
    if (value == _hideUnused) return;
    _hideUnused = value;
    _changedList();
  }

  /// The list's order.
  NodeSort get sort => _sort;
  NodeSort _sort = NodeSort.created;
  set sort(NodeSort value) {
    if (value == _sort) return;
    _sort = value;
    _changedList();
  }

  List<NodeSummary>? _visible;

  /// The nodes the filters let through, in [sort] order.
  List<NodeSummary> get visible => _visible ??= _filter();

  List<NodeSummary> _filter() {
    final q = _query.trim().toLowerCase();
    final list = [
      for (final n in _nodes.values)
        if (_kinds.contains(n.kind) &&
            !(_hideUnused && n.isUnused) &&
            (q.isEmpty || _matches(n, q)))
          n,
    ];
    int score(NodeSummary n) => n.kind == NodeKind.effect ? n.runs : n.version;
    switch (_sort) {
      case NodeSort.created:
        break;
      case NodeSort.name:
        list.sort(
          (a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()),
        );
      case NodeSort.changes:
        list.sort((a, b) => score(b).compareTo(score(a)));
      case NodeSort.slowest:
        list.sort((a, b) => b.lastMicros.compareTo(a.lastMicros));
      case NodeSort.recent:
        list.sort(
          (a, b) => (_changedAt[b.id] ?? 0).compareTo(_changedAt[a.id] ?? 0),
        );
    }
    return list;
  }

  static bool _matches(NodeSummary n, String q) =>
      n.label.toLowerCase().contains(q) ||
      n.type.toLowerCase().contains(q) ||
      (n.scope?.toLowerCase().contains(q) ?? false) ||
      (n.value?.toLowerCase().contains(q) ?? false) ||
      '#${n.id}' == q;

  void _changedList() {
    _visible = null;
    _notify();
  }

  // ---------------------------------------------------------------------------
  // Selection
  // ---------------------------------------------------------------------------

  /// The selected node's id.
  int? get selectedId => _selectedId;
  int? _selectedId;

  /// The selected node's details, once they have arrived.
  NodeDetails? get details => _details;
  NodeDetails? _details;

  /// Whether the selected node is gone (disposed or collected).
  bool get selectedGone => _selectedGone;
  bool _selectedGone = false;

  /// The graph around the selected node, once it has arrived.
  GraphSlice? get graph => _graph;
  GraphSlice? _graph;

  /// How many links away from the selected node the graph reaches.
  int get graphDepth => _graphDepth;
  int _graphDepth = 2;
  set graphDepth(int value) {
    final depth = value.clamp(1, 4);
    if (depth == _graphDepth) return;
    _graphDepth = depth;
    _notify();
    unawaited(_loadGraph());
  }

  /// Selects [id] (null clears the selection).
  void select(int? id) {
    if (id == _selectedId) return;
    _selectedId = id;
    _details = null;
    _graph = null;
    _selectedGone = false;
    _notify();
    if (id != null) {
      unawaited(_loadDetails());
      unawaited(_loadGraph());
    }
  }

  bool _detailsLoading = false;
  bool _detailsAgain = false;

  Future<void> _loadDetails() async {
    if (_detailsLoading) {
      _detailsAgain = true;
      return;
    }
    _detailsLoading = true;
    try {
      do {
        _detailsAgain = false;
        final id = _selectedId;
        if (id == null) return;
        final reply = await _call('details', {'id': id});
        if (_disposed || id != _selectedId) continue;
        final json = reply['details'];
        if (json is Map) {
          _details = NodeDetails.fromJson(json.cast<String, Object?>());
          _nodes[id] = _details!.summary;
          _selectedGone = false;
        } else {
          _selectedGone = true;
        }
        _visible = null;
        _notify();
      } while (_detailsAgain);
    } on Object catch (e) {
      _show(e);
    } finally {
      _detailsLoading = false;
    }
  }

  bool _graphLoading = false;
  bool _graphAgain = false;

  Future<void> _loadGraph() async {
    if (_graphLoading) {
      _graphAgain = true;
      return;
    }
    _graphLoading = true;
    try {
      do {
        _graphAgain = false;
        final id = _selectedId;
        if (id == null) return;
        final reply = await _call('graph', {'id': id, 'depth': _graphDepth});
        if (_disposed || id != _selectedId) continue;
        _graph = GraphSlice.fromJson(
          (reply['graph'] as Map).cast<String, Object?>(),
        );
        _notify();
      } while (_graphAgain);
    } on InspectorCallException {
      // The node is gone; the details say so.
    } on Object catch (e) {
      _show(e);
    } finally {
      _graphLoading = false;
    }
  }

  // ---------------------------------------------------------------------------
  // Log
  // ---------------------------------------------------------------------------

  final List<LogEntry> _log = [];

  /// The log, oldest first.
  List<LogEntry> get log => _log;

  /// Log entries the app left out because too many came at once.
  int get dropped => _dropped;
  int _dropped = 0;

  /// Whether the app is sending log entries.
  bool get logging => _logging;
  bool _logging = true;

  /// Whether the log shows only the selected node's entries.
  bool get logSelectedOnly => _logSelectedOnly;
  bool _logSelectedOnly = false;
  set logSelectedOnly(bool value) {
    if (value == _logSelectedOnly) return;
    _logSelectedOnly = value;
    _notify();
  }

  /// The log entries shown, newest first.
  List<LogEntry> get visibleLog {
    final id = _selectedId;
    final shown = _logSelectedOnly && id != null
        ? _log.where((e) => e.id == id)
        : _log;
    return shown.toList().reversed.toList(growable: false);
  }

  /// Asks the app to start or stop sending log entries.
  Future<void> setLogging(bool on) => _action(() async {
    final reply = await _call('logging', {'on': on});
    _logging = reply['logging'] != false;
  });

  /// Empties the log.
  void clearLog() {
    _log.clear();
    _dropped = 0;
    _notify();
  }

  // ---------------------------------------------------------------------------
  // Look
  // ---------------------------------------------------------------------------

  /// Light or dark (dark by default).
  ThemeMode get themeMode => _themeMode;
  ThemeMode _themeMode = ThemeMode.dark;
  set themeMode(ThemeMode value) {
    if (value == _themeMode) return;
    _themeMode = value;
    _notify();
  }

  // ---------------------------------------------------------------------------
  // Connecting
  // ---------------------------------------------------------------------------

  /// Connects to the app and loads the list.
  Future<void> start() async {
    try {
      final reply = await _call('connect', const {});
      final protocol = reply['protocol'];
      if (protocol != inspectorProtocol) {
        _failure =
            'The app uses just_signals ${reply['version'] ?? '(unknown)'}, '
            'whose inspector speaks protocol $protocol; this tab speaks '
            '$inspectorProtocol. Use the tab of the just_signals version the '
            'app depends on.';
        _notify();
        return;
      }
      _session = reply['session'] as String?;
      _appVersion = reply['version'] as String?;
      _logging = reply['logging'] != false;
      _events = _transport.events.listen(_onEvent);
      _ping = Timer.periodic(pingInterval, (_) => _pingApp());
      await refresh();
    } on Object catch (e) {
      _failure = 'Could not reach the app: $e';
      _notify();
    }
  }

  Future<void> _pingApp() async {
    try {
      await _call('ping', {'session': _session});
    } on Object catch (e) {
      _failure = '$e';
      _ping?.cancel();
      _notify();
    }
  }

  /// Loads the whole list again.
  Future<void> refresh() async {
    try {
      final reply = await _call('list', const {});
      if (_disposed) return;
      final ids = <int>{};
      final fresh = <int, NodeSummary>{};
      for (final json in reply['nodes'] as List? ?? const []) {
        final n = NodeSummary.fromJson((json as Map).cast<String, Object?>());
        fresh[n.id] = n;
        ids.add(n.id);
      }
      _nodes
        ..clear()
        ..addAll(fresh);
      _changedAt.removeWhere((id, _) => !ids.contains(id));
      _logging = reply['logging'] != false;
      _ready = true;
      _visible = null;
      _notify();
      if (_selectedId != null) {
        unawaited(_loadDetails());
        unawaited(_loadGraph());
      }
    } on Object catch (e) {
      if (!_ready) {
        _failure = 'Could not list the signals: $e';
        _notify();
      } else {
        _show(e);
      }
    }
  }

  void _onEvent((String, Map<String, Object?>) event) {
    if (event.$1 != inspectorUpdateEvent || _disposed) return;
    final InspectorUpdate update;
    try {
      update = InspectorUpdate.fromJson(event.$2);
    } on FormatException {
      return;
    }
    apply(update);
  }

  /// Applies an update the app posted.
  @visibleForTesting
  void apply(InspectorUpdate update) {
    final now = _now();
    for (final n in update.added) {
      _nodes[n.id] = n;
    }
    for (final n in update.changed) {
      final before = _nodes[n.id];
      _nodes[n.id] = n;
      if (before == null ||
          before.version != n.version ||
          before.runs != n.runs ||
          before.value != n.value) {
        _changedAt[n.id] = now;
      }
    }
    for (final id in update.removed) {
      _nodes.remove(id);
      _changedAt.remove(id);
    }
    if (update.log.isNotEmpty) {
      _log.addAll(update.log);
      final over = _log.length - logLimit;
      if (over > 0) _log.removeRange(0, over);
    }
    _dropped += update.dropped;
    _visible = null;

    final id = _selectedId;
    if (id != null) {
      if (update.removed.contains(id)) {
        _selectedGone = true;
      } else if (update.changed.any((n) => n.id == id)) {
        unawaited(_loadDetails());
      }
      final graph = _graph;
      final touched = {
        for (final n in update.changed) n.id,
        ...update.removed,
        for (final n in update.added) n.id,
      };
      if (graph != null &&
          (graph.nodes.any((g) => touched.contains(g.node.id)) ||
              update.added.isNotEmpty)) {
        unawaited(_loadGraph());
      }
    }
    _notify();
    // Repaint once the highlights have faded.
    _settle?.cancel();
    _settle = Timer(pulse, _notify);
  }

  // ---------------------------------------------------------------------------
  // Actions
  // ---------------------------------------------------------------------------

  /// Sets the value of signal [id] to [value] of [type].
  Future<void> setValue(int id, EditType type, Object? value) =>
      _action(() async {
        final reply = await _call('set', {
          'id': id,
          'type': type.typeName,
          'value': value,
        });
        _took(reply);
      });

  /// Notifies the dependents of signal [id] again, or recomputes computed
  /// [id].
  Future<void> notifyNode(int id) =>
      _action(() async => _took(await _call('notify', {'id': id})));

  /// Runs effect [id] now.
  Future<void> runEffect(int id) =>
      _action(() async => _took(await _call('run', {'id': id})));

  /// Pauses or resumes effect [id].
  Future<void> setPaused(int id, bool paused) => _action(
    () async => _took(await _call(paused ? 'pause' : 'resume', {'id': id})),
  );

  /// Zeroes the run counts and times.
  Future<void> resetCounters() => _action(() async {
    await _call('resetCounters', const {});
    await refresh();
  });

  /// Has the app collect garbage, then lists what is left.
  Future<void> collectGarbage() => _action(() async {
    if (!await _transport.collectGarbage()) {
      _notice = 'This connection cannot collect garbage.';
      return;
    }
    await refresh();
  });

  /// Forgets [notice].
  void clearNotice() {
    if (_notice == null) return;
    _notice = null;
    _notify();
  }

  void _took(Map<String, Object?> reply) {
    final json = reply['node'];
    if (json is! Map) return;
    final n = NodeSummary.fromJson(json.cast<String, Object?>());
    _nodes[n.id] = n;
    _visible = null;
    if (n.id == _selectedId) unawaited(_loadDetails());
  }

  Future<void> _action(Future<void> Function() body) async {
    _notice = null;
    try {
      await body();
    } on Object catch (e) {
      _show(e);
      return;
    }
    _notify();
  }

  void _show(Object error) {
    _notice = '$error';
    _notify();
  }

  Future<Map<String, Object?>> _call(
    String method,
    Map<String, Object?> args,
  ) async {
    final reply = await _transport.call(method, {
      ...args,
      'session': ?_session,
    });
    if (reply['ok'] != true) {
      throw InspectorCallException(
        reply['error'] as String? ?? 'the app did not answer',
      );
    }
    return reply;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _ping?.cancel();
    _settle?.cancel();
    unawaited(_events?.cancel());
    final session = _session;
    if (session != null) {
      unawaited(
        _transport
            .call('disconnect', {'session': session})
            .then<void>((_) {}, onError: (Object _) {}),
      );
    }
    super.dispose();
  }
}
