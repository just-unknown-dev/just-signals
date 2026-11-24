// The tab: a toolbar, the list, the selected node's details, and the log.
// Wide windows show them side by side; narrow ones as tabs.

import 'package:flutter/material.dart';

import 'details_pane.dart';
import 'inspector_controller.dart';
import 'inspector_theme.dart';
import 'log_panel.dart';
import 'node_list.dart';

/// Below this width the screen shows tabs instead of panes.
const double wideLayoutWidth = 900;

/// The inspector, themed, on [controller].
class InspectorScreen extends StatelessWidget {
  /// Creates the screen.
  const InspectorScreen({super.key, required this.controller});

  /// What it shows.
  final InspectorController controller;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final brightness = switch (controller.themeMode) {
        ThemeMode.system => MediaQuery.platformBrightnessOf(context),
        ThemeMode.light => Brightness.light,
        ThemeMode.dark => Brightness.dark,
      };
      return Theme(
        data: inspectorTheme(brightness, Theme.of(context)),
        child: Builder(
          builder: (context) => Material(
            color: Theme.of(context).colorScheme.surface,
            child: _Body(controller: controller),
          ),
        ),
      );
    },
  );
}

class _Body extends StatelessWidget {
  const _Body({required this.controller});

  final InspectorController controller;

  @override
  Widget build(BuildContext context) {
    final failure = controller.failure;
    if (failure != null) {
      return _Message(
        icon: Icons.link_off,
        title: 'Not connected',
        text: failure,
      );
    }
    if (!controller.isReady) {
      return const Center(child: CircularProgressIndicator());
    }
    final wide = MediaQuery.sizeOf(context).width >= wideLayoutWidth;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _TopBar(controller: controller, wide: wide),
        if (controller.notice != null) _Notice(controller: controller),
        const Divider(),
        Expanded(
          child: wide
              ? _WideLayout(controller: controller)
              : _NarrowLayout(controller: controller),
        ),
      ],
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.title, required this.text});

  final IconData icon;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 40, color: theme.colorScheme.onSurfaceVariant),
              const SizedBox(height: 12),
              Text(title, style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              Text(
                text,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.controller});

  final InspectorController controller;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      color: scheme.errorContainer,
      padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
      child: Row(
        children: [
          Icon(Icons.info_outline, size: 18, color: scheme.onErrorContainer),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              controller.notice!,
              style: TextStyle(color: scheme.onErrorContainer),
            ),
          ),
          IconButton(
            tooltip: 'Dismiss',
            iconSize: 18,
            color: scheme.onErrorContainer,
            onPressed: controller.clearNotice,
            icon: const Icon(Icons.close),
          ),
        ],
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.controller, required this.wide});

  final InspectorController controller;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dim = theme.colorScheme.onSurfaceVariant;
    final counts = [
      for (final kind in NodeKind.values)
        '${formatCount(controller.count(kind))} ${switch (kind) {
          NodeKind.signal => 'signals',
          NodeKind.computed => 'computed',
          NodeKind.effect => 'effects',
        }}',
    ].join(' · ');
    final dark = theme.brightness == Brightness.dark;

    final title = Row(
      children: [
        const Icon(Icons.bolt, color: coral, size: 22),
        const SizedBox(width: 6),
        Text('Just Signals', style: theme.textTheme.titleMedium),
        if (controller.appVersion != null) ...[
          const SizedBox(width: 6),
          Text(
            controller.appVersion!,
            style: theme.textTheme.bodySmall?.copyWith(color: dim),
          ),
        ],
        const SizedBox(width: 16),
        Expanded(
          child: Text(
            counts,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(color: dim),
          ),
        ),
        _icon(
          Icons.restart_alt,
          'Reset run counts and times',
          controller.resetCounters,
        ),
        _icon(
          Icons.delete_sweep_outlined,
          'Collect garbage, so signals nothing holds leave the list',
          controller.collectGarbage,
        ),
        _icon(Icons.refresh, 'Reload the list', controller.refresh),
        _icon(
          dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
          dark ? 'Light theme' : 'Dark theme',
          () => controller.themeMode = dark ? ThemeMode.light : ThemeMode.dark,
        ),
      ],
    );

    final filters = Row(
      children: [
        SizedBox(
          width: wide ? 260 : 180,
          height: 34,
          child: _SearchField(controller: controller),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final kind in NodeKind.values) ...[
                  FilterChip(
                    avatar: KindBadge(kind, size: 16),
                    label: Text(kindName(kind, plural: true)),
                    showCheckmark: false,
                    visualDensity: VisualDensity.compact,
                    selected: controller.kinds.contains(kind),
                    onSelected: (_) => controller.toggleKind(kind),
                  ),
                  const SizedBox(width: 6),
                ],
                const SizedBox(width: 6),
                Tooltip(
                  message:
                      'Hide signals and computed values nothing depends on',
                  child: FilterChip(
                    label: const Text('Hide unused'),
                    visualDensity: VisualDensity.compact,
                    selected: controller.hideUnused,
                    onSelected: (v) => controller.hideUnused = v,
                  ),
                ),
              ],
            ),
          ),
        ),
        PopupMenuButton<NodeSort>(
          tooltip: 'Sort',
          initialValue: controller.sort,
          onSelected: (s) => controller.sort = s,
          itemBuilder: (_) => [
            for (final s in NodeSort.values)
              PopupMenuItem(value: s, child: Text(s.label)),
          ],
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.sort, size: 18, color: dim),
                const SizedBox(width: 4),
                Text(controller.sort.label, style: TextStyle(color: dim)),
              ],
            ),
          ),
        ),
      ],
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [title, const SizedBox(height: 4), filters],
      ),
    );
  }

  Widget _icon(IconData icon, String tip, VoidCallback onPressed) => IconButton(
    tooltip: tip,
    iconSize: 19,
    visualDensity: VisualDensity.compact,
    onPressed: onPressed,
    icon: Icon(icon),
  );
}

class _SearchField extends StatefulWidget {
  const _SearchField({required this.controller});

  final InspectorController controller;

  @override
  State<_SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends State<_SearchField> {
  late final TextEditingController _text = TextEditingController(
    text: widget.controller.query,
  );

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: _text,
    onChanged: (v) {
      widget.controller.query = v;
      setState(() {});
    },
    style: const TextStyle(fontSize: 13),
    decoration: InputDecoration(
      isDense: true,
      hintText: 'Search names, types, values',
      prefixIcon: const Icon(Icons.search, size: 18),
      prefixIconConstraints: const BoxConstraints(minWidth: 34),
      suffixIcon: _text.text.isEmpty
          ? null
          : IconButton(
              tooltip: 'Clear',
              iconSize: 16,
              onPressed: () {
                _text.clear();
                widget.controller.query = '';
                setState(() {});
              },
              icon: const Icon(Icons.close),
            ),
      border: const OutlineInputBorder(),
      contentPadding: const EdgeInsets.symmetric(vertical: 8),
    ),
  );
}

class _WideLayout extends StatefulWidget {
  const _WideLayout({required this.controller});

  final InspectorController controller;

  @override
  State<_WideLayout> createState() => _WideLayoutState();
}

class _WideLayoutState extends State<_WideLayout> {
  double _logHeight = 220;
  bool _logOpen = true;

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    return LayoutBuilder(
      builder: (context, constraints) {
        final detailsWidth = (constraints.maxWidth * 0.4).clamp(360.0, 600.0);
        final logHeight = _logOpen
            ? _logHeight.clamp(120.0, constraints.maxHeight * 0.6)
            : 36.0;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: NodeList(controller: controller)),
                  const VerticalDivider(width: 1),
                  SizedBox(
                    width: detailsWidth,
                    child: DetailsPane(controller: controller),
                  ),
                ],
              ),
            ),
            MouseRegion(
              cursor: SystemMouseCursors.resizeRow,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onVerticalDragUpdate: (d) => setState(() {
                  _logOpen = true;
                  _logHeight = (logHeight - d.delta.dy).clamp(
                    120.0,
                    constraints.maxHeight * 0.6,
                  );
                }),
                onDoubleTap: () => setState(() => _logOpen = !_logOpen),
                child: Tooltip(
                  message: 'Drag to resize the log; double-click to fold it',
                  waitDuration: const Duration(seconds: 1),
                  child: Container(
                    height: 5,
                    alignment: Alignment.center,
                    child: const Divider(),
                  ),
                ),
              ),
            ),
            SizedBox(
              height: logHeight,
              child: _logOpen
                  ? LogPanel(controller: controller)
                  : _FoldedLog(onOpen: () => setState(() => _logOpen = true)),
            ),
          ],
        );
      },
    );
  }
}

class _FoldedLog extends StatelessWidget {
  const _FoldedLog({required this.onOpen});

  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onOpen,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          Text('Log', style: Theme.of(context).textTheme.titleSmall),
          const Spacer(),
          const Icon(Icons.expand_less, size: 18),
        ],
      ),
    ),
  );
}

class _NarrowLayout extends StatefulWidget {
  const _NarrowLayout({required this.controller});

  final InspectorController controller;

  @override
  State<_NarrowLayout> createState() => _NarrowLayoutState();
}

class _NarrowLayoutState extends State<_NarrowLayout>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 3, vsync: this);

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  void _showDetails() => _tabs.animateTo(1);

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TabBar(
          controller: _tabs,
          tabs: const [
            Tab(height: 36, text: 'Signals'),
            Tab(height: 36, text: 'Details'),
            Tab(height: 36, text: 'Log'),
          ],
        ),
        const Divider(),
        Expanded(
          child: TabBarView(
            controller: _tabs,
            physics: const NeverScrollableScrollPhysics(),
            children: [
              NodeList(controller: controller, onOpen: _showDetails),
              DetailsPane(controller: controller),
              LogPanel(controller: controller, onOpen: _showDetails),
            ],
          ),
        ),
      ],
    );
  }
}
