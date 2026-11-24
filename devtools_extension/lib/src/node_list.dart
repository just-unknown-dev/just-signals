// The list of signals, computed values and effects.

import 'package:flutter/material.dart';

import 'inspector_controller.dart';
import 'inspector_theme.dart';

/// The widths of the list's fixed columns.
const double _badgeWidth = 28;
const double _countWidth = 64;
const double _timeWidth = 72;
const double _linksWidth = 76;
const double _statusWidth = 84;

/// Height of one row.
const double nodeRowHeight = 30;

/// The nodes the filters let through, with column headers.
class NodeList extends StatelessWidget {
  /// Creates the list.
  const NodeList({super.key, required this.controller, this.onOpen});

  /// What it shows.
  final InspectorController controller;

  /// Called after a row is chosen (the narrow layout then shows details).
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final nodes = controller.visible;
    final scheme = Theme.of(context).colorScheme;
    final wide = MediaQuery.sizeOf(context).width >= 700;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _HeaderRow(wide: wide),
        const Divider(),
        Expanded(
          child: nodes.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      controller.nodes.isEmpty
                          ? 'No signals yet. They appear as the app creates '
                                'them.'
                          : 'Nothing matches the filters.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    ),
                  ),
                )
              : ListView.builder(
                  itemCount: nodes.length,
                  itemExtent: nodeRowHeight,
                  itemBuilder: (context, i) => _NodeRow(
                    node: nodes[i],
                    controller: controller,
                    wide: wide,
                    onOpen: onOpen,
                  ),
                ),
        ),
      ],
    );
  }
}

class _HeaderRow extends StatelessWidget {
  const _HeaderRow({required this.wide});

  final bool wide;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.labelSmall?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      fontWeight: FontWeight.w600,
    );
    Widget cell(String text, {double? width, int flex = 0, String? tip}) {
      Widget child = Text(text, style: style, maxLines: 1);
      if (tip != null) child = Tooltip(message: tip, child: child);
      final right = width != null;
      child = Align(
        alignment: right ? Alignment.centerRight : Alignment.centerLeft,
        child: child,
      );
      return width != null
          ? SizedBox(width: width, child: child)
          : Expanded(flex: flex, child: child);
    }

    return SizedBox(
      height: 28,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          children: [
            const SizedBox(width: _badgeWidth),
            cell('Name', flex: 4),
            const SizedBox(width: 8),
            cell('Value', flex: 4),
            cell(
              'Changes',
              width: _countWidth,
              tip:
                  'How often the value changed; for an effect, how often it '
                  'ran while this tab was open',
            ),
            if (wide) ...[
              cell(
                'Last run',
                width: _timeWidth,
                tip: 'How long the last computation or effect run took',
              ),
              cell(
                'Links',
                width: _linksWidth,
                tip:
                    'Up: how many signals and computed values it reads. '
                    'Down: how many computed values, effects and listeners '
                    'depend on it.',
              ),
            ],
            const SizedBox(width: 8),
            SizedBox(
              width: _statusWidth,
              child: Text('State', style: style),
            ),
          ],
        ),
      ),
    );
  }
}

class _NodeRow extends StatelessWidget {
  const _NodeRow({
    required this.node,
    required this.controller,
    required this.wide,
    this.onOpen,
  });

  final NodeSummary node;
  final InspectorController controller;
  final bool wide;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final selected = controller.selectedId == node.id;
    final pulse = controller.pulseOf(node.id);
    final dim = scheme.onSurfaceVariant;
    final small = theme.textTheme.bodySmall?.copyWith(color: dim);
    final count = node.kind == NodeKind.effect ? node.runs : node.version;
    final (statusLabel, showStatus) = statusText(node.status);
    final value = node.value;

    return Material(
      color: selected
          ? scheme.primary.withValues(alpha: 0.14)
          : Colors.transparent,
      child: InkWell(
        onTap: () {
          controller.select(node.id);
          onOpen?.call();
        },
        child: Stack(
          children: [
            if (pulse != null)
              Positioned(
                left: 0,
                top: 3,
                bottom: 3,
                width: 3,
                child: ColoredBox(color: coral.withValues(alpha: 1 - pulse)),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                children: [
                  SizedBox(
                    width: _badgeWidth,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: KindBadge(node.kind),
                    ),
                  ),
                  Expanded(
                    flex: 4,
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: node.label,
                            style: TextStyle(
                              fontWeight: node.hasDefaultLabel
                                  ? FontWeight.w400
                                  : FontWeight.w500,
                              color: node.hasDefaultLabel
                                  ? dim
                                  : scheme.onSurface,
                            ),
                          ),
                          if (node.scope != null)
                            TextSpan(text: '  ${node.scope}', style: small),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 4,
                    child: Text(
                      value ??
                          (node.kind == NodeKind.effect ? '' : 'not computed'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: monoStyle(
                        context,
                        color: node.status == NodeStatus.error
                            ? scheme.error
                            : value == null
                            ? dim
                            : null,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: _countWidth,
                    child: Text(
                      count == 0 ? '' : formatCount(count),
                      textAlign: TextAlign.right,
                      style: small,
                    ),
                  ),
                  if (wide) ...[
                    SizedBox(
                      width: _timeWidth,
                      child: Text(
                        formatMicros(node.lastMicros),
                        textAlign: TextAlign.right,
                        style: small,
                      ),
                    ),
                    SizedBox(
                      width: _linksWidth,
                      child: _Links(node: node, style: small),
                    ),
                  ],
                  const SizedBox(width: 8),
                  SizedBox(
                    width: _statusWidth,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: showStatus
                          ? StatusChip(node.status)
                          : Text(statusLabel, style: small),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// What a node reads (up) and what depends on it (down).
class _Links extends StatelessWidget {
  const _Links({required this.node, this.style});

  final NodeSummary node;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final colour = style?.color;
    Widget count(IconData icon, int n) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 12, color: colour),
        Text('$n', style: style),
      ],
    );
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        if (node.kind != NodeKind.signal)
          count(Icons.arrow_upward, node.sources),
        if (node.kind == NodeKind.computed) const SizedBox(width: 8),
        if (node.kind != NodeKind.effect)
          count(Icons.arrow_downward, node.targets + node.listeners),
      ],
    );
  }
}
