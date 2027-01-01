// The just_signals inspector as a Flutter DevTools extension: the signals,
// computed values and effects of the app DevTools is connected to, with
// their values, links and a log of changes. It reaches them through the
// inspector service just_signals registers in debug builds.
//
// Built into ../extension/devtools/build (see README.md); not published.

// The wire format is internal to just_signals, which ships this app.
// ignore_for_file: implementation_imports, invalid_use_of_internal_member

import 'dart:async';
import 'dart:convert';

import 'package:devtools_extensions/devtools_extensions.dart';
import 'package:flutter/material.dart';
import 'package:vm_service/vm_service.dart';

import 'src/inspector_controller.dart';
import 'src/inspector_screen.dart';

void main() => runApp(const DevToolsExtension(child: InspectorExtension()));

/// Waits for the connected app's inspector service, then shows the
/// inspector on it; starts over when the app restarts.
class InspectorExtension extends StatefulWidget {
  /// Creates the extension's root.
  const InspectorExtension({super.key});

  @override
  State<InspectorExtension> createState() => _InspectorExtensionState();
}

class _InspectorExtensionState extends State<InspectorExtension> {
  InspectorController? _controller;
  IsolateRef? _isolate;
  int _attempt = 0;

  @override
  void initState() {
    super.initState();
    serviceManager.isolateManager.mainIsolate.addListener(_restart);
    serviceManager.connectedState.addListener(_restart);
    _restart();
  }

  @override
  void dispose() {
    serviceManager.isolateManager.mainIsolate.removeListener(_restart);
    serviceManager.connectedState.removeListener(_restart);
    _controller?.dispose();
    super.dispose();
  }

  /// Drops the inspector of the previous app (or run) and waits for the
  /// service of the current one.
  void _restart() {
    final isolate = serviceManager.connectedState.value.connected
        ? serviceManager.isolateManager.mainIsolate.value
        : null;
    if (isolate?.id == _isolate?.id &&
        (_controller != null || isolate == null)) {
      return;
    }
    _isolate = isolate;
    final old = _controller;
    _controller = null;
    old?.dispose();
    final attempt = ++_attempt;
    if (mounted) setState(() {});
    if (isolate == null) return;
    unawaited(
      serviceManager.serviceExtensionManager
          .waitForServiceExtensionAvailable(inspectorExtension)
          .then((_) {
            if (!mounted || attempt != _attempt) return;
            final controller = InspectorController(_DevToolsTransport());
            setState(() => _controller = controller);
            unawaited(controller.start());
          }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller != null) {
      return InspectorScreen(
        key: ObjectKey(controller),
        controller: controller,
      );
    }
    final connected = serviceManager.connectedState.value.connected;
    return _Waiting(
      title: connected ? 'Waiting for the app' : 'No app connected',
      message: connected
          ? 'The inspector appears once the app creates its first signal, '
                'computed value or effect in a debug build. It is off when '
                'the app sets SignalsDevTools.enabled to false.'
          : 'Run your app in debug mode and connect DevTools to it.',
    );
  }
}

/// Calls the app's inspector service through DevTools' VM service
/// connection.
final class _DevToolsTransport implements InspectorTransport {
  @override
  Future<Map<String, Object?>> call(
    String method,
    Map<String, Object?> args,
  ) async {
    final response = await serviceManager.callServiceExtensionOnMainIsolate(
      inspectorExtension,
      args: {'method': method, 'args': jsonEncode(args)},
    );
    return {...?response.json}.cast<String, Object?>();
  }

  @override
  Stream<(String, Map<String, Object?>)> get events {
    final service = serviceManager.service;
    if (service == null) return const Stream.empty();
    return service.onExtensionEvent
        .where(
          (e) => e.extensionKind?.startsWith(inspectorEventPrefix) ?? false,
        )
        .map(
          (e) => (
            e.extensionKind!,
            {...?e.extensionData?.data}.cast<String, Object?>(),
          ),
        );
  }

  @override
  Future<bool> collectGarbage() async {
    final service = serviceManager.service;
    final isolate = serviceManager.isolateManager.mainIsolate.value?.id;
    if (service == null || isolate == null) return false;
    // The list asked for next leaves out what this collects.
    await service.getAllocationProfile(isolate, gc: true);
    await Future<void>.delayed(const Duration(milliseconds: 150));
    return true;
  }
}

class _Waiting extends StatelessWidget {
  const _Waiting({required this.title, required this.message});

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surface,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.bolt,
                  size: 40,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(height: 12),
                Text(title, style: theme.textTheme.titleMedium),
                const SizedBox(height: 8),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
