// Everything about the selected node: its value (editable for simple
// values), its numbers, what it reads, what reads it, its listeners, and
// the graph around it.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'graph_view.dart';
import 'inspector_controller.dart';
import 'inspector_theme.dart';

/// The selected node's details and graph, as two tabs.
class DetailsPane extends StatelessWidget {
  /// Creates the pane.
  const DetailsPane({super.key, required this.controller});

  /// Whose selection to show.
  final InspectorController controller;

  @override
  Widget build(BuildContext context) {
    final id = controller.selectedId;
    final scheme = Theme.of(context).colorScheme;
    if (id == null) {
      return _Empty(
        icon: Icons.touch_app_outlined,
        text:
            'Select a signal, computed value or effect to see its value, '
            'what it reads and what depends on it.',
        colour: scheme.onSurfaceVariant,
      );
    }
    final summary = controller.details?.summary ?? controller.node(id);
    if (controller.selectedGone || summary == null) {
      return _Empty(
        icon: Icons.delete_outline,
        text: controller.selectedGone
            ? 'It is gone: disposed, or garbage collected.'
            : 'Loading…',
        colour: scheme.onSurfaceVariant,
      );
    }
    return DefaultTabController(
      length: 2,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Heading(node: summary, controller: controller),
          TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: const [
              Tab(height: 34, text: 'Details'),
              Tab(height: 34, text: 'Graph'),
            ],
          ),
          const Divider(),
          Expanded(
            child: TabBarView(
              physics: const NeverScrollableScrollPhysics(),
              children: [
                _DetailsTab(controller: controller, node: summary),
                GraphPane(controller: controller),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.icon, required this.text, required this.colour});

  final IconData icon;
  final String text;
  final Color colour;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 32, color: colour),
          const SizedBox(height: 10),
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(color: colour),
          ),
        ],
      ),
    ),
  );
}

class _Heading extends StatelessWidget {
  const _Heading({required this.node, required this.controller});

  final NodeSummary node;
  final InspectorController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dim = theme.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              KindBadge(node.kind, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: SelectableText(
                  node.label,
                  maxLines: 1,
                  style: theme.textTheme.titleMedium,
                ),
              ),
              const SizedBox(width: 8),
              StatusChip(node.status),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            [
              node.type,
              '#${node.id}',
              if (node.scope != null) 'in scope ${node.scope}',
            ].join('  ·  '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: monoStyle(context, size: 11.5, color: dim),
          ),
          const SizedBox(height: 8),
          _Actions(node: node, controller: controller),
        ],
      ),
    );
  }
}

class _Actions extends StatelessWidget {
  const _Actions({required this.node, required this.controller});

  final NodeSummary node;
  final InspectorController controller;

  @override
  Widget build(BuildContext context) {
    Widget button(
      IconData icon,
      String label,
      String tip,
      VoidCallback onPressed,
    ) => Tooltip(
      message: tip,
      child: OutlinedButton.icon(
        onPressed: onPressed,
        icon: Icon(icon, size: 16),
        label: Text(label),
        style: OutlinedButton.styleFrom(
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: 10),
        ),
      ),
    );

    final id = node.id;
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      children: switch (node.kind) {
        NodeKind.signal => [
          button(
            Icons.campaign_outlined,
            'Notify',
            'Tell everything that depends on it again, with the same value '
                '(forceSet)',
            () => controller.notifyNode(id),
          ),
        ],
        NodeKind.computed => [
          button(
            Icons.refresh,
            'Recompute',
            'Compute it again now (invalidate, then read)',
            () => controller.notifyNode(id),
          ),
        ],
        NodeKind.effect => [
          button(
            Icons.play_arrow_outlined,
            'Run now',
            'Run the effect now (trigger)',
            () => controller.runEffect(id),
          ),
          if (node.status == NodeStatus.paused)
            button(
              Icons.play_circle_outline,
              'Resume',
              'Resume it; it runs once if something changed while paused',
              () => controller.setPaused(id, false),
            )
          else
            button(
              Icons.pause_circle_outline,
              'Pause',
              'Stop it reacting to changes until resumed',
              () => controller.setPaused(id, true),
            ),
        ],
      },
    );
  }
}

class _DetailsTab extends StatelessWidget {
  const _DetailsTab({required this.controller, required this.node});

  final InspectorController controller;
  final NodeSummary node;

  @override
  Widget build(BuildContext context) {
    final details = controller.details;
    final scheme = Theme.of(context).colorScheme;
    final dim = scheme.onSurfaceVariant;
    final isEffect = node.kind == NodeKind.effect;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        if (!isEffect) ...[
          const _SectionTitle('Value'),
          _ValueBox(
            text:
                details?.fullValue ??
                node.value ??
                (node.status == NodeStatus.error ? '' : 'not computed'),
            muted: details?.fullValue == null && node.value == null,
          ),
          if (node.editable)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: ValueEditor(
                key: ValueKey(('editor', node.id)),
                node: node,
                onSet: (type, value) =>
                    controller.setValue(node.id, type, value),
              ),
            ),
          if (details?.customEquals ?? false)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Uses its own equals to decide what counts as a change.',
                style: TextStyle(color: dim, fontSize: 12),
              ),
            ),
          const SizedBox(height: 16),
        ],
        if (details?.error != null) ...[
          _SectionTitle('Error', colour: scheme.error),
          _ValueBox(text: details!.error!, colour: scheme.error),
          if (details.errorStack != null)
            Theme(
              data: Theme.of(
                context,
              ).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text(
                  'Stack',
                  style: TextStyle(color: dim, fontSize: 13),
                ),
                children: [_ValueBox(text: details.errorStack!, small: true)],
              ),
            ),
          const SizedBox(height: 16),
        ],
        _Numbers(node: node),
        const SizedBox(height: 16),
        if (node.kind != NodeKind.signal)
          _RefSection(
            title: 'Reads',
            empty: 'Nothing (yet).',
            refs: details?.sources,
            controller: controller,
          ),
        if (!isEffect)
          _RefSection(
            title: 'Read by',
            empty: 'No computed value or effect.',
            refs: details?.targets,
            controller: controller,
          ),
        if (!isEffect) ...[
          _SectionTitle('Listeners (${node.listeners})'),
          if (details == null)
            const SizedBox.shrink()
          else if (details.listeners.isEmpty)
            Text('None.', style: TextStyle(color: dim))
          else
            for (final l in details.listeners)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: SelectableText(
                  l,
                  style: monoStyle(context, size: 11.5, color: dim),
                ),
              ),
        ],
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text, {this.colour});

  final String text;
  final Color? colour;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text(
      text,
      style: Theme.of(context).textTheme.labelLarge?.copyWith(
        color: colour ?? Theme.of(context).colorScheme.onSurfaceVariant,
        letterSpacing: 0.3,
      ),
    ),
  );
}

class _ValueBox extends StatelessWidget {
  const _ValueBox({
    required this.text,
    this.colour,
    this.muted = false,
    this.small = false,
  });

  final String text;
  final Color? colour;
  final bool muted;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      constraints: const BoxConstraints(maxHeight: 260),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Stack(
        children: [
          SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(10, 8, 34, 8),
            child: SelectableText(
              text,
              style: monoStyle(
                context,
                size: small ? 11 : 12.5,
                color: colour ?? (muted ? scheme.onSurfaceVariant : null),
              ),
            ),
          ),
          Positioned(
            top: 2,
            right: 2,
            child: IconButton(
              tooltip: 'Copy',
              iconSize: 16,
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.copy_outlined),
              onPressed: () => Clipboard.setData(ClipboardData(text: text)),
            ),
          ),
        ],
      ),
    );
  }
}

class _Numbers extends StatelessWidget {
  const _Numbers({required this.node});

  final NodeSummary node;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final average = node.runs > 0 && node.totalMicros > 0
        ? node.totalMicros ~/ node.runs
        : -1;
    final cells = <(String, String, String)>[
      if (node.kind != NodeKind.effect)
        ('Changes', formatCount(node.version), 'How often its value changed'),
      if (node.kind != NodeKind.signal) ...[
        (
          node.kind == NodeKind.effect ? 'Runs' : 'Computations',
          formatCount(node.runs),
          'While this tab was open',
        ),
        ('Last', formatMicros(node.lastMicros), 'The last one took'),
        ('Average', formatMicros(average), 'Their average time'),
      ],
      if (node.kind != NodeKind.signal)
        ('Reads', '${node.sources}', 'Signals and computed values it read'),
      if (node.kind != NodeKind.effect) ...[
        ('Read by', '${node.targets}', 'Computed values and effects'),
        ('Listeners', '${node.listeners}', 'Widgets and other callbacks'),
      ],
    ];
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (label, value, tip) in cells)
          Tooltip(
            message: tip,
            child: Container(
              width: 108,
              padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: scheme.outlineVariant),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 11,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    value.isEmpty ? '–' : value,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _RefSection extends StatelessWidget {
  const _RefSection({
    required this.title,
    required this.empty,
    required this.refs,
    required this.controller,
  });

  final String title;
  final String empty;
  final List<NodeRef>? refs;
  final InspectorController controller;

  @override
  Widget build(BuildContext context) {
    final refs = this.refs;
    final dim = Theme.of(context).colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionTitle(refs == null ? title : '$title (${refs.length})'),
          if (refs == null)
            const SizedBox.shrink()
          else if (refs.isEmpty)
            Text(empty, style: TextStyle(color: dim))
          else
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final r in refs)
                  ActionChip(
                    avatar: KindBadge(r.kind, size: 16),
                    label: Text(r.label),
                    tooltip: r.id == null ? 'Not listed' : 'Select it',
                    onPressed: r.id == null
                        ? null
                        : () => controller.select(r.id),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

/// Edits a simple value: a switch for a bool, a field for a number or a
/// string, and a field that reads JSON for null.
class ValueEditor extends StatefulWidget {
  /// Creates an editor for [node]'s value.
  const ValueEditor({super.key, required this.node, required this.onSet});

  /// Whose value to edit.
  final NodeSummary node;

  /// Called with the new value.
  final void Function(EditType type, Object? value) onSet;

  @override
  State<ValueEditor> createState() => _ValueEditorState();
}

class _ValueEditorState extends State<ValueEditor> {
  late final TextEditingController _text = TextEditingController(
    text: _initial(),
  );
  final FocusNode _focus = FocusNode();
  String? _error;

  EditType? get _type => EditType.forType(widget.node.valueType);

  String _initial() {
    final value = widget.node.value ?? '';
    if (_type == EditType.stringValue) {
      try {
        return jsonDecode(value) as String;
      } on Object {
        return value; // cut short: its closing quote is gone
      }
    }
    return _type == EditType.nullValue ? '' : value;
  }

  @override
  void didUpdateWidget(ValueEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Follow the app's value while the field is not being edited.
    if (oldWidget.node.value != widget.node.value && !_focus.hasFocus) {
      _text.text = _initial();
    }
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// The value the field holds, or null with [_error] set.
  (EditType, Object?)? _parse() {
    final text = _text.text;
    switch (_type) {
      case EditType.intValue:
        final n = int.tryParse(text.trim());
        if (n != null) return (EditType.intValue, n);
        _error = 'Not a whole number';
      case EditType.doubleValue:
        final n = double.tryParse(text.trim());
        if (n != null) return (EditType.doubleValue, n);
        _error = 'Not a number';
      case EditType.stringValue:
        return (EditType.stringValue, text);
      case EditType.nullValue || null:
        return _parseLoose(text.trim());
      case EditType.boolValue:
        return null; // a switch
    }
    return null;
  }

  /// Reads text typed for a signal that holds null: a number, true, false,
  /// null, a quoted string, or else the text as a string.
  (EditType, Object?)? _parseLoose(String text) {
    if (text == 'null') return (EditType.nullValue, null);
    if (text == 'true') return (EditType.boolValue, true);
    if (text == 'false') return (EditType.boolValue, false);
    final i = int.tryParse(text);
    if (i != null) return (EditType.intValue, i);
    final d = double.tryParse(text);
    if (d != null) return (EditType.doubleValue, d);
    if (text.length >= 2 && text.startsWith('"') && text.endsWith('"')) {
      try {
        return (EditType.stringValue, jsonDecode(text) as String);
      } on FormatException {
        // Taken as it is, below.
      }
    }
    return (EditType.stringValue, text);
  }

  void _apply() {
    setState(() => _error = null);
    final parsed = _parse();
    if (parsed == null) {
      setState(() {});
      return;
    }
    widget.onSet(parsed.$1, parsed.$2);
  }

  @override
  Widget build(BuildContext context) {
    final type = _type;
    final scheme = Theme.of(context).colorScheme;
    final setNull = Tooltip(
      message: 'Set it to null (if its type allows)',
      child: TextButton(
        onPressed: () => widget.onSet(EditType.nullValue, null),
        child: const Text('null'),
      ),
    );
    if (type == EditType.boolValue) {
      final on = widget.node.value == 'true';
      return Row(
        children: [
          Text('Set to', style: TextStyle(color: scheme.onSurfaceVariant)),
          const SizedBox(width: 8),
          Switch(
            value: on,
            onChanged: (v) => widget.onSet(EditType.boolValue, v),
          ),
          const Spacer(),
          setNull,
        ],
      );
    }
    final hint = switch (type) {
      EditType.intValue => 'A whole number',
      EditType.doubleValue => 'A number',
      EditType.stringValue => 'Text',
      _ => 'A number, true, false, or text',
    };
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: TextField(
            controller: _text,
            focusNode: _focus,
            style: monoStyle(context, size: 12.5),
            decoration: InputDecoration(
              isDense: true,
              hintText: hint,
              errorText: _error,
              border: const OutlineInputBorder(),
            ),
            keyboardType: type == EditType.stringValue
                ? TextInputType.text
                : const TextInputType.numberWithOptions(
                    signed: true,
                    decimal: true,
                  ),
            onSubmitted: (_) => _apply(),
          ),
        ),
        const SizedBox(width: 8),
        FilledButton.tonal(onPressed: _apply, child: const Text('Set')),
        if (type != EditType.nullValue) setNull,
      ],
    );
  }
}
