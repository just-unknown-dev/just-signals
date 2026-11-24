// The log: every write, changed computed value and effect run, newest
// first.

import 'package:flutter/material.dart';

import 'inspector_controller.dart';
import 'inspector_theme.dart';

/// The log with its toolbar.
class LogPanel extends StatelessWidget {
  /// Creates the panel.
  const LogPanel({super.key, required this.controller, this.onOpen});

  /// Whose log to show.
  final InspectorController controller;

  /// Called after an entry's node is selected.
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final entries = controller.visibleLog;
    final scheme = Theme.of(context).colorScheme;
    final dim = scheme.onSurfaceVariant;
    final small = TextStyle(fontSize: 12, color: dim);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 36,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                Text('Log', style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(width: 8),
                Tooltip(
                  message: controller.logging
                      ? 'Stop recording (the list still updates)'
                      : 'Record changes',
                  child: IconButton(
                    iconSize: 18,
                    visualDensity: VisualDensity.compact,
                    onPressed: () => controller.setLogging(!controller.logging),
                    icon: Icon(
                      controller.logging
                          ? Icons.pause_circle_outline
                          : Icons.fiber_manual_record,
                      color: controller.logging ? null : coral,
                    ),
                  ),
                ),
                Tooltip(
                  message: 'Clear the log',
                  child: IconButton(
                    iconSize: 18,
                    visualDensity: VisualDensity.compact,
                    onPressed: controller.log.isEmpty
                        ? null
                        : controller.clearLog,
                    icon: const Icon(Icons.block),
                  ),
                ),
                const SizedBox(width: 4),
                FilterChip(
                  label: const Text('Selected only'),
                  visualDensity: VisualDensity.compact,
                  selected: controller.logSelectedOnly,
                  onSelected: controller.selectedId == null
                      ? null
                      : (v) => controller.logSelectedOnly = v,
                ),
                const Spacer(),
                if (controller.dropped > 0)
                  Tooltip(
                    message:
                        'The app sends at most 4,000 entries a second; the '
                        'rest were counted but left out.',
                    child: Padding(
                      padding: const EdgeInsets.only(right: 12),
                      child: Text(
                        '${formatCount(controller.dropped)} left out',
                        style: small.copyWith(
                          color: kindColour(NodeKind.effect, scheme.brightness),
                        ),
                      ),
                    ),
                  ),
                Text(
                  controller.logging
                      ? '${formatCount(entries.length)} entries'
                      : 'Paused',
                  style: small,
                ),
              ],
            ),
          ),
        ),
        const Divider(),
        Expanded(
          child: entries.isEmpty
              ? Center(
                  child: Text(
                    controller.logging
                        ? 'Changes show up here as they happen.'
                        : 'Recording is paused.',
                    style: TextStyle(color: dim),
                  ),
                )
              : ListView.builder(
                  itemCount: entries.length,
                  itemExtent: 24,
                  itemBuilder: (context, i) => _LogRow(
                    entry: entries[i],
                    controller: controller,
                    onOpen: onOpen,
                  ),
                ),
        ),
      ],
    );
  }
}

class _LogRow extends StatelessWidget {
  const _LogRow({required this.entry, required this.controller, this.onOpen});

  final LogEntry entry;
  final InspectorController controller;
  final VoidCallback? onOpen;

  static String _time(int micros) {
    final t = DateTime.fromMicrosecondsSinceEpoch(micros);
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(t.hour)}:${two(t.minute)}:${two(t.second)}.'
        '${t.millisecond.toString().padLeft(3, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dim = scheme.onSurfaceVariant;
    final kind = switch (entry.kind) {
      LogKind.set || LogKind.silent || LogKind.rollback => NodeKind.signal,
      LogKind.computed || LogKind.error => NodeKind.computed,
      LogKind.effect => NodeKind.effect,
    };
    final colour = entry.kind == LogKind.error
        ? scheme.error
        : kindColour(kind, scheme.brightness);
    final what = switch (entry.kind) {
      LogKind.set => 'set',
      LogKind.silent => 'set silently',
      LogKind.rollback => 'rolled back',
      LogKind.computed => 'computed',
      LogKind.error => 'threw',
      LogKind.effect => 'ran',
    };
    final selected = entry.id == controller.selectedId;
    return InkWell(
      onTap: () {
        controller.select(entry.id);
        onOpen?.call();
      },
      child: Container(
        color: selected ? scheme.primary.withValues(alpha: 0.10) : null,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          children: [
            SizedBox(
              width: 92,
              child: Text(
                _time(entry.time),
                style: monoStyle(context, size: 11.5, color: dim),
              ),
            ),
            SizedBox(
              width: 84,
              child: Text(what, style: TextStyle(fontSize: 12, color: colour)),
            ),
            SizedBox(
              width: 180,
              child: Text(
                entry.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12.5),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                entry.value ?? '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: monoStyle(
                  context,
                  size: 12,
                  color: entry.kind == LogKind.error ? scheme.error : null,
                ),
              ),
            ),
            SizedBox(
              width: 72,
              child: Text(
                formatMicros(entry.micros),
                textAlign: TextAlign.right,
                style: TextStyle(fontSize: 11.5, color: dim),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
