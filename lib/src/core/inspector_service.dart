part of 'reactive.dart';

/// The app's side of the just_signals DevTools tab, in debug builds: one
/// service extension ([inspectorExtension]) that runs [handle], and
/// [inspectorUpdateEvent] events while a tab is connected.
///
/// It is registered when the first signal, computed or effect is created
/// (unless [SignalsDevTools.enabled] is false). Until a tab connects, the
/// app gathers nothing; when the last one leaves (or stops calling for
/// [sessionTimeout]), it stops again.
@internal
abstract final class InspectorService {
  static bool _registered = false;
  static int _sessionCount = 0;

  /// Each connected tab's session, with when it last called.
  static final Map<String, DateTime> _sessions = <String, DateTime>{};
  static Timer? _expiry;

  static final StreamController<(String, Map<String, Object?>)> _events =
      StreamController.broadcast(sync: true);

  /// The events posted to connected tabs: (kind, data).
  static Stream<(String, Map<String, Object?>)> get events => _events.stream;

  /// How long a session may go without a call before the app forgets it (a
  /// tab that was closed without saying so). Tabs ping more often.
  static const Duration sessionTimeout = Duration(seconds: 45);

  /// How long changes are gathered into one update.
  static Duration get updateDelay => _Inspector.updateDelay;
  static set updateDelay(Duration delay) => _Inspector.updateDelay = delay;

  /// The DevTools screen of the tab (DevTools names it after the package).
  static const String inspectorScreen = 'just_signals_ext';

  static void _register() {
    if (_registered) return;
    _registered = true;
    try {
      developer.registerExtension(inspectorExtension, (_, params) async {
        Map<String, Object?> args;
        try {
          final decoded = jsonDecode(params['args'] ?? '{}');
          args = decoded is Map<String, Object?> ? decoded : const {};
        } on FormatException {
          args = const {};
        }
        final reply = await handle(params['method'] ?? '', args);
        return developer.ServiceExtensionResponse.result(jsonEncode(reply));
      });
    } on ArgumentError {
      return; // registered already (by an earlier copy of this code)
    }
    _events.stream.listen((e) => developer.postEvent(e.$1, e.$2));
    unawaited(_announce());
  }

  static Future<void> _announce() async {
    final developer.ServiceProtocolInfo info;
    try {
      info = await developer.Service.getInfo();
    } on UnsupportedError {
      return; // the web: the app can't learn its address (DevTools still can)
    }
    final uri = info.serverUri;
    final ws = info.serverWebSocketUri;
    if (uri == null || ws == null) return; // no VM service: nothing connects
    debugPrint(
      banner(uri.resolve('devtools/$inspectorScreen?uri=$ws').toString()),
    );
  }

  /// What the console says when the service starts: [link] opens the tab
  /// in the DevTools that `flutter run` serves.
  @visibleForTesting
  static String banner(String link) {
    final lines = [
      'Just Signals inspector (debug builds)',
      null,
      'Open it in Flutter DevTools, the "just_signals" tab:',
      link,
      'On a phone or emulator, open the DevTools link flutter run',
      'prints instead and choose that tab. Enable it when asked.',
    ];
    var width = 0;
    for (final l in lines) {
      if (l != null && l.length > width) width = l.length;
    }
    width += 2;
    return [
      '╔${'═' * width}╗',
      for (final l in lines)
        l == null ? '╟${'─' * width}╢' : '║ ${l.padRight(width - 2)} ║',
      '╚${'═' * width}╝',
    ].join('\n');
  }

  /// Runs the call [method] with [args] (decoded JSON). The reply is
  /// `{'ok': true, ...}` or `{'ok': false, 'error': ...}`.
  static Future<Map<String, Object?>> handle(
    String method,
    Map<String, Object?> args,
  ) async {
    try {
      final session = args['session'];
      if (session is String && _sessions.containsKey(session)) {
        _sessions[session] = DateTime.now();
      }
      return {'ok': true, ..._dispatch(method, args)};
    } catch (e) {
      return {'ok': false, 'error': encodeInspectorError(e)};
    }
  }

  static Map<String, Object?> _dispatch(
    String method,
    Map<String, Object?> args,
  ) {
    switch (method) {
      case 'connect':
        final session = 's${++_sessionCount}';
        _sessions[session] = DateTime.now();
        _expiry ??= Timer.periodic(sessionTimeout ~/ 3, (_) => _expire());
        if (!_Inspector.watching) {
          _Inspector.clearGathered();
          _Inspector.watching = true;
          _Inspector.sweep();
        }
        return {
          'protocol': inspectorProtocol,
          'version': inspectorPackageVersion,
          'session': session,
          'logging': _Inspector.logging,
        };
      case 'disconnect':
        _sessions.remove(args['session']);
        if (_sessions.isEmpty) _stop();
        return const {};
      case 'ping':
        if (!_sessions.containsKey(args['session'])) {
          throw StateError(
            'the session ended (was the app restarted?); reload the tab',
          );
        }
        return const {};
      case 'list':
        // What was gathered so far is in the list.
        _Inspector.clearGathered();
        return {
          'nodes': [for (final n in _Inspector.list()) n.toJson()],
          'logging': _Inspector.logging,
        };
      case 'details':
        final details = _Inspector.details(_id(args));
        return {'details': ?details?.toJson()};
      case 'graph':
        final depth = args['depth'];
        return {
          'graph': _Inspector.graph(
            _id(args),
            depth is int ? depth.clamp(1, 6) : 2,
          ).toJson(),
        };
      case 'set':
        final type = args['type'];
        if (type is! String) {
          throw ArgumentError('the call needs "type"');
        }
        _Inspector.setValue(_id(args), args['value'], type);
        return _afterAction(args);
      case 'notify':
        _Inspector.notify(_id(args));
        return _afterAction(args);
      case 'run' || 'pause' || 'resume':
        _Inspector.effect(_id(args), method);
        return _afterAction(args);
      case 'logging':
        _Inspector.logging = args['on'] != false;
        return {'logging': _Inspector.logging};
      case 'resetCounters':
        _Inspector.resetCounters();
        return {
          'nodes': [for (final n in _Inspector.list()) n.toJson()],
        };
      default:
        throw ArgumentError('unknown inspector call "$method"');
    }
  }

  /// The node's summary after an action (its own update may come later).
  static Map<String, Object?> _afterAction(Map<String, Object?> args) {
    final summary = _Inspector.summaryOf(_id(args));
    return {'node': ?summary?.toJson()};
  }

  static int _id(Map<String, Object?> args) {
    final id = args['id'];
    if (id is int) return id;
    if (id is double && id == id.truncate()) return id.toInt();
    throw ArgumentError('the call needs "id"');
  }

  static void _post(InspectorUpdate update) {
    if (_events.hasListener) {
      _events.add((inspectorUpdateEvent, update.toJson()));
    }
  }

  static void _expire() {
    final now = DateTime.now();
    _sessions.removeWhere((_, seen) => now.difference(seen) > sessionTimeout);
    if (_sessions.isEmpty) _stop();
  }

  /// Stops gathering (the last tab left).
  static void _stop() {
    _expiry?.cancel();
    _expiry = null;
    _Inspector._sinceSweep.stop();
    _Inspector.watching = false;
    _Inspector.logging = true;
    _Inspector.clearGathered();
  }

  /// Sends what was gathered now, instead of after [updateDelay] (tests).
  @visibleForTesting
  static void flush() => _Inspector.flush();

  /// Forgets every session and stops gathering (tests).
  @visibleForTesting
  static void reset() {
    _sessions.clear();
    _stop();
    _Inspector.resetCounters();
  }

  /// Whether a tab is connected (tests).
  @visibleForTesting
  static bool get isWatching => _Inspector.watching;

  /// Lists [node] now even when [SignalsDevTools.enabled] was false when it
  /// was created (tests).
  @visibleForTesting
  static int debugIdOf(Object node) =>
      (_Inspector._entryOf[node] ?? _Inspector.add(node)).id;
}
