// A tab talking to the inspector service of this very isolate, through JSON
// as DevTools carries it.

// The service is internal to just_signals, which ships this app.
// ignore_for_file: implementation_imports, invalid_use_of_internal_member

import 'dart:convert';

import 'package:just_signals/src/core/reactive.dart' show InspectorService;
import 'package:just_signals_devtools_extension/src/inspector_controller.dart';

export 'package:just_signals/src/core/reactive.dart' show InspectorService;

/// Calls and events of the in-process service, through JSON.
final class LoopbackTransport implements InspectorTransport {
  /// Every call made, by method.
  final List<String> calls = [];

  @override
  Future<Map<String, Object?>> call(
    String method,
    Map<String, Object?> args,
  ) async {
    calls.add(method);
    final reply = await InspectorService.handle(
      method,
      jsonDecode(jsonEncode(args)) as Map<String, Object?>,
    );
    return jsonDecode(jsonEncode(reply)) as Map<String, Object?>;
  }

  @override
  Stream<(String, Map<String, Object?>)> get events => InspectorService.events
      .map((e) => (e.$1, jsonDecode(jsonEncode(e.$2)) as Map<String, Object?>));

  @override
  Future<bool> collectGarbage() async => false;
}

/// A transport whose app answers [reply] to every call.
final class FixedTransport implements InspectorTransport {
  FixedTransport(this.reply);

  final Map<String, Object?> reply;

  @override
  Future<Map<String, Object?>> call(
    String method,
    Map<String, Object?> args,
  ) async => reply;

  @override
  Stream<(String, Map<String, Object?>)> get events => const Stream.empty();

  @override
  Future<bool> collectGarbage() async => false;
}

/// The id the app gave [node].
int idOf(Object node) => InspectorService.debugIdOf(node);
