// The graph around the selected node: what it reads on the left, what
// reads it on the right, a column per link.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'inspector_controller.dart';
import 'inspector_theme.dart';

/// Where each node of a [GraphSlice] goes.
final class GraphLayout {
  GraphLayout._(this.rects, this.size);

  /// A node's width and height, and the gaps between them.
  static const double nodeWidth = 184;
  static const double nodeHeight = 50;
  static const double columnGap = 72;
  static const double rowGap = 14;
  static const double padding = 24;

  /// Each node's box, by id.
  final Map<int, Rect> rects;

  /// The size everything fits in.
  final Size size;

  /// Lays out [slice]: a column per depth, each column ordered to keep
  /// links short (by the average row of each node's neighbours).
  factory GraphLayout.of(GraphSlice slice) {
    final byDepth = <int, List<int>>{};
    for (final n in slice.nodes) {
      (byDepth[n.depth] ??= []).add(n.node.id);
    }
    final depths = byDepth.keys.toList()..sort();
    final columns = [for (final d in depths) byDepth[d]!..sort()];
    final neighbours = <int, List<int>>{};
    for (final (from, to) in slice.edges) {
      (neighbours[from] ??= []).add(to);
      (neighbours[to] ??= []).add(from);
    }
    final row = <int, double>{};
    void number(List<int> column) {
      for (var i = 0; i < column.length; i++) {
        row[column[i]] = i.toDouble();
      }
    }

    double centre(int id, List<int> side) {
      final rows = [
        for (final n in neighbours[id] ?? const <int>[])
          if (side.contains(n)) row[n]!,
      ];
      if (rows.isEmpty) return row[id]!;
      return rows.reduce((a, b) => a + b) / rows.length;
    }

    for (final c in columns) {
      number(c);
    }
    // One sweep each way.
    for (var i = 1; i < columns.length; i++) {
      final side = columns[i - 1];
      final keys = {for (final id in columns[i]) id: centre(id, side)};
      columns[i].sort((a, b) => keys[a]!.compareTo(keys[b]!));
      number(columns[i]);
    }
    for (var i = columns.length - 2; i >= 0; i--) {
      final side = columns[i + 1];
      final keys = {for (final id in columns[i]) id: centre(id, side)};
      columns[i].sort((a, b) => keys[a]!.compareTo(keys[b]!));
      number(columns[i]);
    }

    final tallest = columns.fold<int>(0, (m, c) => math.max(m, c.length));
    const step = nodeHeight + rowGap;
    final rects = <int, Rect>{};
    for (var ci = 0; ci < columns.length; ci++) {
      final column = columns[ci];
      final top = padding + (tallest - column.length) * step / 2;
      final left = padding + ci * (nodeWidth + columnGap);
      for (var ri = 0; ri < column.length; ri++) {
        rects[column[ri]] = Rect.fromLTWH(
          left,
          top + ri * step,
          nodeWidth,
          nodeHeight,
        );
      }
    }
    return GraphLayout._(
      rects,
      Size(
        padding * 2 +
            columns.length * nodeWidth +
            math.max(0, columns.length - 1) * columnGap,
        padding * 2 + tallest * step - rowGap,
      ),
    );
  }
}

/// The graph around the selected node, with its depth control.
class GraphPane extends StatelessWidget {
  /// Creates the pane.
  const GraphPane({super.key, required this.controller});

  /// Whose graph to show.
  final InspectorController controller;

  @override
  Widget build(BuildContext context) {
    final graph = controller.graph;
    final scheme = Theme.of(context).colorScheme;
    final small = Theme.of(
      context,
    ).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  graph == null
                      ? ''
                      : graph.truncated
                      ? 'More links than shown: reach further, or select '
                            'a node to move there.'
                      : 'Reads on the left, read by on the right.',
                  style: small,
                  maxLines: 2,
                ),
              ),
              Text('Links', style: small),
              const SizedBox(width: 6),
              SegmentedButton<int>(
                showSelectedIcon: false,
                style: const ButtonStyle(
                  visualDensity: VisualDensity(horizontal: -4, vertical: -4),
                ),
                segments: [
                  for (var d = 1; d <= 4; d++)
                    ButtonSegment(value: d, label: Text('$d')),
                ],
                selected: {controller.graphDepth},
                onSelectionChanged: (s) => controller.graphDepth = s.first,
              ),
            ],
          ),
        ),
        const Divider(),
        Expanded(
          child: graph == null
              ? const Center(child: CircularProgressIndicator())
              : GraphView(
                  slice: graph,
                  onSelect: controller.select,
                  pulseOf: controller.pulseOf,
                ),
        ),
      ],
    );
  }
}

/// Draws a [GraphSlice]; tapping a node calls [onSelect].
class GraphView extends StatefulWidget {
  /// Creates the view.
  const GraphView({
    super.key,
    required this.slice,
    required this.onSelect,
    this.pulseOf,
  });

  /// What to draw.
  final GraphSlice slice;

  /// Called with the id of a tapped node.
  final ValueChanged<int> onSelect;

  /// How far a node's change highlight has faded (null: none).
  final double? Function(int id)? pulseOf;

  @override
  State<GraphView> createState() => _GraphViewState();
}

class _GraphViewState extends State<GraphView> {
  final _transform = TransformationController();
  late GraphLayout _layout = GraphLayout.of(widget.slice);
  Size _viewport = Size.zero;
  (int, Size)? _framed;

  @override
  void didUpdateWidget(GraphView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.slice, widget.slice)) {
      _layout = GraphLayout.of(widget.slice);
    }
  }

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  /// The smallest zoom the whole slice is fitted at; a bigger slice is
  /// shown at this zoom around the focus instead.
  static const double _minFit = 0.6;

  /// Fits the slice in the view, or centres the focus when it does not fit
  /// (once per focus and slice size, so updates do not move the view).
  void _frame() {
    final focus = widget.slice.focus;
    final size = _layout.size;
    if (_framed == (focus, size) || _viewport.isEmpty) return;
    final rect = _layout.rects[focus];
    if (rect == null) return;
    _framed = (focus, size);
    final fit = math.min(
      1.0,
      math.min(_viewport.width / size.width, _viewport.height / size.height),
    );
    final double scale;
    final Offset offset;
    if (fit >= _minFit) {
      scale = fit;
      offset = Offset(
        (_viewport.width - size.width * scale) / 2,
        (_viewport.height - size.height * scale) / 2,
      );
    } else {
      scale = _minFit;
      offset = _viewport.center(Offset.zero) - rect.center * scale;
    }
    _transform.value = Matrix4.diagonal3Values(scale, scale, 1)
      ..setTranslationRaw(offset.dx, offset.dy, 0);
  }

  @override
  Widget build(BuildContext context) {
    final slice = widget.slice;
    final byId = {for (final n in slice.nodes) n.node.id: n.node};
    return LayoutBuilder(
      builder: (context, constraints) {
        _viewport = constraints.biggest;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _frame();
        });
        return ClipRect(
          child: InteractiveViewer(
            transformationController: _transform,
            constrained: false,
            boundaryMargin: const EdgeInsets.all(400),
            minScale: 0.3,
            maxScale: 2,
            child: SizedBox.fromSize(
              size: _layout.size,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _EdgePainter(
                        layout: _layout,
                        edges: slice.edges,
                        focus: slice.focus,
                        line: Theme.of(context).colorScheme.outline,
                        accent: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ),
                  for (final MapEntry(key: id, value: rect)
                      in _layout.rects.entries)
                    Positioned.fromRect(
                      rect: rect,
                      child: _GraphNode(
                        node: byId[id]!,
                        focus: id == slice.focus,
                        pulse: widget.pulseOf?.call(id),
                        onTap: () => widget.onSelect(id),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _GraphNode extends StatelessWidget {
  const _GraphNode({
    required this.node,
    required this.focus,
    required this.onTap,
    this.pulse,
  });

  final NodeSummary node;
  final bool focus;
  final double? pulse;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colour = kindColour(node.kind, scheme.brightness);
    final pulse = this.pulse;
    final border = focus
        ? scheme.primary
        : pulse != null
        ? Color.lerp(coral, colour.withValues(alpha: 0.5), pulse)!
        : colour.withValues(alpha: 0.5);
    final value = node.kind == NodeKind.effect
        ? (node.runs > 0 ? 'ran ${formatCount(node.runs)}×' : 'effect')
        : node.value ?? 'not computed';
    return Tooltip(
      message: '${node.label}\n${node.type}',
      waitDuration: const Duration(milliseconds: 600),
      child: Material(
        color: focus
            ? scheme.primary.withValues(alpha: 0.12)
            : scheme.surfaceContainerHigh,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(color: border, width: focus ? 2 : 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 5, 8, 5),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  children: [
                    KindBadge(node.kind, size: 15),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        node.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: scheme.onSurface,
                        ),
                      ),
                    ),
                    if (node.listeners > 0)
                      Tooltip(
                        message:
                            '${node.listeners} listener'
                            '${node.listeners == 1 ? '' : 's'} (widgets and '
                            'callbacks)',
                        child: Padding(
                          padding: const EdgeInsets.only(left: 4),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.widgets_outlined,
                                size: 12,
                                color: scheme.onSurfaceVariant,
                              ),
                              Text(
                                '${node.listeners}',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: monoStyle(
                    context,
                    size: 11,
                    color: node.status == NodeStatus.error
                        ? scheme.error
                        : scheme.onSurfaceVariant,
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

class _EdgePainter extends CustomPainter {
  _EdgePainter({
    required this.layout,
    required this.edges,
    required this.focus,
    required this.line,
    required this.accent,
  });

  final GraphLayout layout;
  final List<(int, int)> edges;
  final int focus;
  final Color line;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    for (final (from, to) in edges) {
      final a = layout.rects[from];
      final b = layout.rects[to];
      if (a == null || b == null) continue;
      final near = from == focus || to == focus;
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = near ? 1.6 : 1.1
        ..color = near ? accent : line.withValues(alpha: 0.7);
      final path = Path();
      Offset end;
      Offset direction;
      if (a.right < b.left) {
        final start = a.centerRight;
        end = b.centerLeft;
        final dx = (end.dx - start.dx) / 2;
        path
          ..moveTo(start.dx, start.dy)
          ..cubicTo(
            start.dx + dx,
            start.dy,
            end.dx - dx,
            end.dy,
            end.dx,
            end.dy,
          );
        direction = const Offset(1, 0);
      } else {
        // Same column (or backwards): loop round the right-hand side.
        final start = a.centerRight;
        end = b.centerRight;
        const out = 36.0;
        path
          ..moveTo(start.dx, start.dy)
          ..cubicTo(
            start.dx + out,
            start.dy,
            end.dx + out,
            end.dy,
            end.dx,
            end.dy,
          );
        direction = const Offset(-1, 0);
      }
      canvas.drawPath(path, paint);
      _arrow(canvas, end, direction, paint.color);
    }
  }

  void _arrow(Canvas canvas, Offset tip, Offset direction, Color colour) {
    const length = 7.0;
    const half = 3.5;
    final back = tip - direction * length;
    final normal = Offset(-direction.dy, direction.dx);
    final path = Path()
      ..moveTo(tip.dx, tip.dy)
      ..lineTo(back.dx + normal.dx * half, back.dy + normal.dy * half)
      ..lineTo(back.dx - normal.dx * half, back.dy - normal.dy * half)
      ..close();
    canvas.drawPath(path, Paint()..color = colour);
  }

  @override
  bool shouldRepaint(_EdgePainter old) =>
      !identical(old.layout, layout) ||
      old.focus != focus ||
      old.line != line ||
      old.accent != accent;
}
