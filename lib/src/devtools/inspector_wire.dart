/// What an app and the just_signals DevTools tab connected to it send each
/// other: the service extension's name, the event kinds, and the JSON forms
/// of signals, computed values, effects and log entries.
@internal
library;

import 'package:flutter/foundation.dart' show internal;

/// The protocol's version. The tab refuses an app that speaks another.
const int inspectorProtocol = 1;

/// The just_signals version this protocol ships with (checked against
/// pubspec.yaml by a test).
const String inspectorPackageVersion = '2.0.0';

/// The one service extension an app registers; its parameters are `method`
/// and `args` (a JSON object).
const String inspectorExtension = 'ext.just_signals.call';

/// The kind of every event an app posts starts with this.
const String inspectorEventPrefix = 'just_signals.';

/// Event kind: an [InspectorUpdate] (what was created, changed, disposed,
/// and the log since the last one).
const String inspectorUpdateEvent = '${inspectorEventPrefix}update';

/// What a node of the graph is.
enum NodeKind {
  /// A `Signal` (or a subclass: async signals, adapters).
  signal,

  /// A `Computed` (or a `WritableComputed`).
  computed,

  /// An `Effect`.
  effect,
}

/// The state a node is in, as the list shows it.
enum NodeStatus {
  /// A signal something depends on.
  watched,

  /// A signal or computed nothing depends on (no computed, effect or
  /// listener).
  unused,

  /// A watched computed whose value is current.
  fresh,

  /// A watched computed a source of which changed; it recomputes when read.
  stale,

  /// A computed nothing watches: it holds no subscriptions and checks its
  /// sources when read.
  lazy,

  /// A computed that has not computed yet (or was disposed and reset).
  unread,

  /// A computed whose last computation threw.
  error,

  /// An effect that runs when what it read changes.
  active,

  /// A paused effect.
  paused,
}

/// The value types the tab can edit, by the name it sends with a new value.
enum EditType {
  /// `null`.
  nullValue('Null'),

  /// A `bool`.
  boolValue('bool'),

  /// An `int`.
  intValue('int'),

  /// A `double`.
  doubleValue('double'),

  /// A `String`.
  stringValue('String');

  const EditType(this.typeName);

  /// The Dart type's name (what `NodeSummary.valueType` says).
  final String typeName;

  /// The edit type for a value whose runtime type is [typeName], or null
  /// when the tab cannot edit it.
  static EditType? forType(String? typeName) {
    for (final t in values) {
      if (t.typeName == typeName) return t;
    }
    return null;
  }
}

T _as<T>(Map<String, Object?> json, String key) {
  final v = json[key];
  if (v is T) return v;
  throw FormatException('"$key" is missing or not a $T', json);
}

int? _optionalInt(Map<String, Object?> json, String key) =>
    (json[key] as num?)?.toInt();

List<Map<String, Object?>> _maps(Object? list) => [
  for (final item in list as List? ?? const [])
    (item as Map).cast<String, Object?>(),
];

/// One signal, computed or effect as the list shows it.
final class NodeSummary {
  /// Creates a summary.
  const NodeSummary({
    required this.id,
    required this.kind,
    required this.type,
    required this.label,
    required this.status,
    this.value,
    this.valueType,
    this.version = 0,
    this.runs = 0,
    this.lastMicros = -1,
    this.totalMicros = 0,
    this.sources = 0,
    this.targets = 0,
    this.listeners = 0,
    this.scope,
    this.editable = false,
  });

  /// The node's id, unique for the app's run.
  final int id;

  /// What it is.
  final NodeKind kind;

  /// Its runtime type, such as `Signal<int>` or `AsyncSignal<User>`.
  final String type;

  /// Its debug label (the type when none was given).
  final String label;

  /// Its state.
  final NodeStatus status;

  /// A short preview of the value (none for effects; the cached value for
  /// computeds).
  final String? value;

  /// The runtime type of the value.
  final String? valueType;

  /// How many times the value changed (signals and computeds).
  final int version;

  /// Runs of an effect, or computations of a computed, while the tab was
  /// connected.
  final int runs;

  /// How long the last run or computation took, in microseconds (-1: none
  /// seen).
  final int lastMicros;

  /// How long all [runs] took, in microseconds.
  final int totalMicros;

  /// How many signals and computeds it read last time (computeds, effects).
  final int sources;

  /// How many computeds and effects depend on it (signals, computeds).
  final int targets;

  /// How many listeners (widgets and other callbacks) it has.
  final int listeners;

  /// The debug label of its `SignalScope`, if it belongs to one.
  final String? scope;

  /// Whether the tab can set its value (a writable signal or computed
  /// holding null, a bool, a number or a string).
  final bool editable;

  /// Whether the label is just the type (no debug label was given).
  bool get hasDefaultLabel => label == type;

  /// Whether nothing depends on it.
  bool get isUnused =>
      kind != NodeKind.effect && targets == 0 && listeners == 0;

  /// The JSON form.
  Map<String, Object?> toJson() => {
    'id': id,
    'kind': kind.name,
    'type': type,
    'label': label,
    'status': status.name,
    'value': ?value,
    'valueType': ?valueType,
    if (version != 0) 'version': version,
    if (runs != 0) 'runs': runs,
    if (lastMicros >= 0) 'lastMicros': lastMicros,
    if (totalMicros != 0) 'totalMicros': totalMicros,
    if (sources != 0) 'sources': sources,
    if (targets != 0) 'targets': targets,
    if (listeners != 0) 'listeners': listeners,
    'scope': ?scope,
    if (editable) 'editable': true,
  };

  /// Reads the JSON form.
  factory NodeSummary.fromJson(Map<String, Object?> json) => NodeSummary(
    id: _as<num>(json, 'id').toInt(),
    kind: NodeKind.values.byName(_as<String>(json, 'kind')),
    type: _as<String>(json, 'type'),
    label: _as<String>(json, 'label'),
    status: NodeStatus.values.byName(_as<String>(json, 'status')),
    value: json['value'] as String?,
    valueType: json['valueType'] as String?,
    version: _optionalInt(json, 'version') ?? 0,
    runs: _optionalInt(json, 'runs') ?? 0,
    lastMicros: _optionalInt(json, 'lastMicros') ?? -1,
    totalMicros: _optionalInt(json, 'totalMicros') ?? 0,
    sources: _optionalInt(json, 'sources') ?? 0,
    targets: _optionalInt(json, 'targets') ?? 0,
    listeners: _optionalInt(json, 'listeners') ?? 0,
    scope: json['scope'] as String?,
    editable: json['editable'] == true,
  );
}

/// A node another node links to. [id] is null for one the inspector does
/// not list (created while the tab was off).
final class NodeRef {
  /// Creates a reference.
  const NodeRef({this.id, required this.kind, required this.label});

  /// The node's id, if listed.
  final int? id;

  /// What it is.
  final NodeKind kind;

  /// Its debug label.
  final String label;

  /// The JSON form.
  Map<String, Object?> toJson() => {
    'id': ?id,
    'kind': kind.name,
    'label': label,
  };

  /// Reads the JSON form.
  factory NodeRef.fromJson(Map<String, Object?> json) => NodeRef(
    id: _optionalInt(json, 'id'),
    kind: NodeKind.values.byName(_as<String>(json, 'kind')),
    label: _as<String>(json, 'label'),
  );
}

/// Everything the details pane shows about one node.
final class NodeDetails {
  /// Creates details.
  const NodeDetails({
    required this.summary,
    this.fullValue,
    this.error,
    this.errorStack,
    this.sources = const [],
    this.targets = const [],
    this.listeners = const [],
    this.customEquals = false,
  });

  /// The node as the list shows it.
  final NodeSummary summary;

  /// A longer preview of the value.
  final String? fullValue;

  /// The error the last computation threw (computeds).
  final String? error;

  /// Where it was thrown.
  final String? errorStack;

  /// What it read last time.
  final List<NodeRef> sources;

  /// The computeds and effects that depend on it.
  final List<NodeRef> targets;

  /// Its listeners: for a widget, the widget and its ancestors.
  final List<String> listeners;

  /// Whether a computed decides what counts as a change with its own
  /// `equals`.
  final bool customEquals;

  /// The JSON form.
  Map<String, Object?> toJson() => {
    'summary': summary.toJson(),
    'fullValue': ?fullValue,
    'error': ?error,
    'errorStack': ?errorStack,
    if (sources.isNotEmpty) 'sources': [for (final s in sources) s.toJson()],
    if (targets.isNotEmpty) 'targets': [for (final t in targets) t.toJson()],
    if (listeners.isNotEmpty) 'listeners': listeners,
    if (customEquals) 'customEquals': true,
  };

  /// Reads the JSON form.
  factory NodeDetails.fromJson(Map<String, Object?> json) => NodeDetails(
    summary: NodeSummary.fromJson(
      (json['summary'] as Map).cast<String, Object?>(),
    ),
    fullValue: json['fullValue'] as String?,
    error: json['error'] as String?,
    errorStack: json['errorStack'] as String?,
    sources: [for (final s in _maps(json['sources'])) NodeRef.fromJson(s)],
    targets: [for (final t in _maps(json['targets'])) NodeRef.fromJson(t)],
    listeners: [
      for (final l in json['listeners'] as List? ?? const []) l as String,
    ],
    customEquals: json['customEquals'] == true,
  );
}

/// A node of a [GraphSlice] with how far it is from the focus: negative
/// upstream (what the focus reads), positive downstream (what reads it).
typedef GraphNode = ({NodeSummary node, int depth});

/// The part of the graph around one node.
final class GraphSlice {
  /// Creates a slice.
  const GraphSlice({
    required this.focus,
    required this.nodes,
    required this.edges,
    this.truncated = false,
  });

  /// The node the slice is around.
  final int focus;

  /// The nodes in it, the focus included.
  final List<GraphNode> nodes;

  /// Its links, each from a source to a node that read it.
  final List<(int, int)> edges;

  /// Whether nodes were left out to keep it readable.
  final bool truncated;

  /// The JSON form.
  Map<String, Object?> toJson() => {
    'focus': focus,
    'nodes': [
      for (final n in nodes) {'depth': n.depth, ...n.node.toJson()},
    ],
    'edges': [
      for (final (from, to) in edges) [from, to],
    ],
    if (truncated) 'truncated': true,
  };

  /// Reads the JSON form.
  factory GraphSlice.fromJson(Map<String, Object?> json) => GraphSlice(
    focus: _as<num>(json, 'focus').toInt(),
    nodes: [
      for (final n in _maps(json['nodes']))
        (node: NodeSummary.fromJson(n), depth: _as<num>(n, 'depth').toInt()),
    ],
    edges: [
      for (final e in json['edges'] as List? ?? const [])
        (((e as List)[0] as num).toInt(), (e[1] as num).toInt()),
    ],
    truncated: json['truncated'] == true,
  );
}

/// What happened, in a [LogEntry].
enum LogKind {
  /// A signal was set (or force-set).
  set,

  /// A signal was set without notifying anyone (`setSilent`).
  silent,

  /// A failed transaction put a signal's value back.
  rollback,

  /// A computed's value changed.
  computed,

  /// A computed's computation threw.
  error,

  /// An effect ran.
  effect,
}

/// One change, as the log shows it.
final class LogEntry {
  /// Creates an entry.
  const LogEntry({
    required this.time,
    required this.id,
    required this.label,
    required this.kind,
    this.value,
    this.micros = -1,
  });

  /// When it happened, in microseconds since the epoch.
  final int time;

  /// The node's id.
  final int id;

  /// The node's debug label.
  final String label;

  /// What happened.
  final LogKind kind;

  /// The new value's preview (or the error).
  final String? value;

  /// How long an effect run or a computation took (-1: not measured).
  final int micros;

  /// The JSON form.
  Map<String, Object?> toJson() => {
    't': time,
    'id': id,
    'label': label,
    'kind': kind.name,
    'value': ?value,
    if (micros >= 0) 'us': micros,
  };

  /// Reads the JSON form.
  factory LogEntry.fromJson(Map<String, Object?> json) => LogEntry(
    time: _as<num>(json, 't').toInt(),
    id: _as<num>(json, 'id').toInt(),
    label: _as<String>(json, 'label'),
    kind: LogKind.values.byName(_as<String>(json, 'kind')),
    value: json['value'] as String?,
    micros: _optionalInt(json, 'us') ?? -1,
  );
}

/// What changed since the last update: posted as [inspectorUpdateEvent]
/// while the tab is connected.
final class InspectorUpdate {
  /// Creates an update.
  const InspectorUpdate({
    this.added = const [],
    this.changed = const [],
    this.removed = const [],
    this.log = const [],
    this.dropped = 0,
  });

  /// Nodes created since the last update.
  final List<NodeSummary> added;

  /// Nodes whose summary changed.
  final List<NodeSummary> changed;

  /// Ids of nodes disposed or garbage collected.
  final List<int> removed;

  /// What happened, oldest first.
  final List<LogEntry> log;

  /// Log entries left out because too many came at once.
  final int dropped;

  /// Whether it has nothing to say.
  bool get isEmpty =>
      added.isEmpty &&
      changed.isEmpty &&
      removed.isEmpty &&
      log.isEmpty &&
      dropped == 0;

  /// The JSON form.
  Map<String, Object?> toJson() => {
    if (added.isNotEmpty) 'added': [for (final n in added) n.toJson()],
    if (changed.isNotEmpty) 'changed': [for (final n in changed) n.toJson()],
    if (removed.isNotEmpty) 'removed': removed,
    if (log.isNotEmpty) 'log': [for (final e in log) e.toJson()],
    if (dropped != 0) 'dropped': dropped,
  };

  /// Reads the JSON form.
  factory InspectorUpdate.fromJson(Map<String, Object?> json) =>
      InspectorUpdate(
        added: [for (final n in _maps(json['added'])) NodeSummary.fromJson(n)],
        changed: [
          for (final n in _maps(json['changed'])) NodeSummary.fromJson(n),
        ],
        removed: [
          for (final id in json['removed'] as List? ?? const [])
            (id as num).toInt(),
        ],
        log: [for (final e in _maps(json['log'])) LogEntry.fromJson(e)],
        dropped: _optionalInt(json, 'dropped') ?? 0,
      );
}

/// The error a failed call replies with, as text.
String encodeInspectorError(Object error) => switch (error) {
  ArgumentError(:final message?) => '$message',
  StateError(:final message) => message,
  FormatException(:final message) => message,
  _ => '$error',
};
