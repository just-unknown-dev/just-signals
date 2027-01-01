// The tab's look: black, white and greys with the coral of the Just Unknown
// logo, like the just_database and just_storage workbenches.

import 'package:flutter/material.dart';

import 'inspector_controller.dart';

/// The coral of the Just Unknown logo: the accent colour.
const Color coral = Color(0xFFF5746F);

/// Text on [coral].
const Color _ink = Color(0xFF1B1B1B);

/// The colours for [brightness]: neutral surfaces, [coral] as the accent.
ColorScheme inspectorColours(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  ColorScheme scheme(DynamicSchemeVariant variant) => ColorScheme.fromSeed(
    seedColor: coral,
    brightness: brightness,
    dynamicSchemeVariant: variant,
  );
  final neutral = scheme(DynamicSchemeVariant.monochrome);
  final accent = scheme(DynamicSchemeVariant.content);
  return neutral.copyWith(
    primary: dark ? coral : accent.primary,
    onPrimary: dark ? _ink : accent.onPrimary,
    primaryContainer: coral,
    onPrimaryContainer: _ink,
    secondary: accent.secondary,
    onSecondary: accent.onSecondary,
    tertiary: accent.tertiary,
    onTertiary: accent.onTertiary,
    surfaceTint: const Color(0x00000000),
  );
}

/// The theme for [brightness], with [base]'s font.
ThemeData inspectorTheme(Brightness brightness, ThemeData base) {
  final font = base.textTheme.bodyMedium;
  final colours = inspectorColours(brightness);
  return ThemeData(
    colorScheme: colours,
    fontFamily: font?.fontFamily,
    fontFamilyFallback: font?.fontFamilyFallback,
    visualDensity: VisualDensity.compact,
    platform: base.platform,
    dividerTheme: DividerThemeData(
      color: colours.outlineVariant,
      space: 1,
      thickness: 1,
    ),
    tooltipTheme: const TooltipThemeData(
      waitDuration: Duration(milliseconds: 500),
    ),
    // Material 3 paints a hovered, selected thumb in primaryContainer, which
    // is the coral of the track here.
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) =>
            states.contains(WidgetState.selected) ? colours.onPrimary : null,
      ),
    ),
  );
}

/// Fonts tried for values, in order (the first one the platform has wins).
const List<String> monoFamilies = [
  'Consolas',
  'Menlo',
  'SF Mono',
  'Roboto Mono',
  'DejaVu Sans Mono',
  'Liberation Mono',
  'Courier New',
  'monospace',
];

/// A monospace style for values, in the theme's text colour.
TextStyle monoStyle(BuildContext context, {double size = 12, Color? color}) =>
    TextStyle(
      fontFamily: monoFamilies.first,
      fontFamilyFallback: monoFamilies.sublist(1),
      fontSize: size,
      height: 1.35,
      color: color ?? Theme.of(context).colorScheme.onSurface,
    );

/// The colour of [kind]'s badge.
Color kindColour(NodeKind kind, Brightness brightness) {
  final dark = brightness == Brightness.dark;
  return switch (kind) {
    NodeKind.signal => dark ? coral : const Color(0xFFC8433D),
    NodeKind.computed =>
      dark ? const Color(0xFF6CC6E8) : const Color(0xFF1C7FA6),
    NodeKind.effect => dark ? const Color(0xFFE8C26C) : const Color(0xFF9A6B00),
  };
}

/// The letter on [kind]'s badge.
String kindLetter(NodeKind kind) => switch (kind) {
  NodeKind.signal => 'S',
  NodeKind.computed => 'C',
  NodeKind.effect => 'E',
};

/// What [kind] is called.
String kindName(NodeKind kind, {bool plural = false}) => switch (kind) {
  NodeKind.signal => plural ? 'Signals' : 'Signal',
  NodeKind.computed => plural ? 'Computed' : 'Computed',
  NodeKind.effect => plural ? 'Effects' : 'Effect',
};

/// A small square badge with [kind]'s letter.
class KindBadge extends StatelessWidget {
  /// Creates a badge.
  const KindBadge(this.kind, {super.key, this.size = 18});

  /// What it marks.
  final NodeKind kind;

  /// Its width and height.
  final double size;

  @override
  Widget build(BuildContext context) {
    final colour = kindColour(kind, Theme.of(context).brightness);
    return Tooltip(
      message: kindName(kind),
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: colour.withValues(alpha: 0.16),
          border: Border.all(color: colour.withValues(alpha: 0.7)),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text(
          kindLetter(kind),
          style: TextStyle(
            color: colour,
            fontSize: size * 0.58,
            fontWeight: FontWeight.w700,
            height: 1,
          ),
        ),
      ),
    );
  }
}

/// What [status] is called, and whether it is worth a chip in the list.
(String, bool) statusText(NodeStatus status) => switch (status) {
  NodeStatus.watched => ('watched', false),
  NodeStatus.unused => ('unused', true),
  NodeStatus.fresh => ('current', false),
  NodeStatus.stale => ('stale', true),
  NodeStatus.lazy => ('lazy', true),
  NodeStatus.unread => ('not read', true),
  NodeStatus.error => ('error', true),
  NodeStatus.active => ('active', false),
  NodeStatus.paused => ('paused', true),
};

/// What [status] means, for tooltips.
String statusHelp(NodeStatus status) => switch (status) {
  NodeStatus.watched => 'Computed values, effects or widgets depend on it.',
  NodeStatus.unused =>
    'Nothing depends on it: no computed value, effect or listener.',
  NodeStatus.fresh => 'Watched, and its value is current.',
  NodeStatus.stale =>
    'A source changed since it last computed; it computes again when read.',
  NodeStatus.lazy =>
    'Nothing watches it, so it holds no subscriptions and checks its '
        'sources when read.',
  NodeStatus.unread => 'It has not computed yet.',
  NodeStatus.error => 'Its last computation threw.',
  NodeStatus.active => 'It runs again when something it read changes.',
  NodeStatus.paused => 'Paused: it waits for resume() before running again.',
};

/// A small chip for [status].
class StatusChip extends StatelessWidget {
  /// Creates a chip.
  const StatusChip(this.status, {super.key});

  /// What it shows.
  final NodeStatus status;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (text, _) = statusText(status);
    final colour = switch (status) {
      NodeStatus.error => scheme.error,
      NodeStatus.stale ||
      NodeStatus.paused => kindColour(NodeKind.effect, scheme.brightness),
      _ => scheme.onSurfaceVariant,
    };
    return Tooltip(
      message: statusHelp(status),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(
          border: Border.all(color: colour.withValues(alpha: 0.55)),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          text,
          maxLines: 1,
          style: TextStyle(fontSize: 11, color: colour, height: 1.3),
        ),
      ),
    );
  }
}

/// [micros] as a short duration: "0.04 ms", "12 ms", "1.2 s".
String formatMicros(int micros) {
  if (micros < 0) return '';
  if (micros < 1000) return '${(micros / 1000).toStringAsFixed(2)} ms';
  if (micros < 100000) return '${(micros / 1000).toStringAsFixed(1)} ms';
  if (micros < 1000000) return '${(micros / 1000).round()} ms';
  return '${(micros / 1000000).toStringAsFixed(1)} s';
}

/// [n] with thousands separated: 12,345.
String formatCount(int n) {
  final s = '$n';
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0 && s[i - 1] != '-') b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}
