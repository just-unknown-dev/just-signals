// Renders the inspector to PNG files, on a small game's signals: the wide
// layout in dark (the default) and light, the graph tab, and the narrow
// layout.
//
//   flutter test tool/screenshots_test.dart --dart-define=out=<folder>
//
// It runs as a widget test with the real Roboto and Material Icons fonts
// (from the Flutter SDK) and a monospace font from the system, so text is
// not drawn as test boxes.

// The service is internal to just_signals, which ships this app.
// ignore_for_file: invalid_use_of_internal_member, invalid_use_of_visible_for_testing_member

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_signals/just_signals.dart';
import 'package:just_signals_devtools_extension/src/inspector_controller.dart';
import 'package:just_signals_devtools_extension/src/inspector_screen.dart';

import '../test/support.dart';

const _out = String.fromEnvironment('out', defaultValue: 'build/screenshots');
final _boundary = GlobalKey();

Directory _materialFonts() {
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root != null) {
    final dir = Directory('$root/bin/cache/artifacts/material_fonts');
    if (dir.existsSync()) return dir;
  }
  var dir = File(Platform.resolvedExecutable).parent;
  while (dir.parent.path != dir.path) {
    final fonts = Directory('${dir.path}/material_fonts');
    if (fonts.existsSync()) return fonts;
    dir = dir.parent;
  }
  throw StateError('The Material fonts were not found; set FLUTTER_ROOT.');
}

const _monoFiles = [
  r'C:\Windows\Fonts\consola.ttf',
  '/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf',
  '/Library/Fonts/Courier New.ttf',
];

Future<void> _loadFonts() async {
  Future<void> load(String family, Iterable<String> files) async {
    final loader = FontLoader(family);
    for (final f in files) {
      final bytes = File(f).readAsBytesSync();
      loader.addFont(Future.value(ByteData.view(bytes.buffer)));
    }
    await loader.load();
  }

  final fonts = _materialFonts().path;
  await load('Roboto', [
    for (final w in ['regular', 'medium', 'bold']) '$fonts/roboto-$w.ttf',
  ]);
  await load('MaterialIcons', ['$fonts/materialicons-regular.otf']);
  final mono = _monoFiles.where((f) => File(f).existsSync()).take(1);
  if (mono.isNotEmpty) await load('Consolas', mono);
}

Future<void> _shot(WidgetTester tester, String name) async {
  await tester.pump();
  final boundary =
      _boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1.5);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final file = File('$_out/$name.png');
    file.parent.createSync(recursive: true);
    file.writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

/// A small game's state: the player, a level, a HUD and a save effect.
class _Game {
  final hp = Signal(80, debugLabel: 'player.hp');
  final maxHp = Signal(100, debugLabel: 'player.maxHp');
  final position = Signal((x: 12.5, y: 4.0), debugLabel: 'player.position');
  final inventory = Signal([
    'sword',
    'shield',
    'potion',
    'potion',
    'key',
  ], debugLabel: 'player.inventory');
  final score = Signal(1250, debugLabel: 'score');
  final paused = Signal(false, debugLabel: 'game.paused');
  final level = Signal('forest-2', debugLabel: 'level.name');
  final enemies = Signal(7, debugLabel: 'level.enemies');
  final muted = Signal<bool?>(null);
  late final hpRatio = Computed(
    () => hp.value / maxHp.value,
    debugLabel: 'hud.hpRatio',
  );
  late final dead = Computed(() => hp.value <= 0, debugLabel: 'player.dead');
  late final potions = inventory.select(
    (items) => items.where((i) => i == 'potion').length,
    debugLabel: 'hud.potions',
  );
  late final cleared = Computed(
    () => enemies.value == 0,
    debugLabel: 'level.cleared',
  );
  late final title = Computed(
    () => '${level.value} · ${score.value} pts',
    debugLabel: 'hud.title',
  );
  late final Effect save;
  late final Effect gameOver;

  _Game() {
    save = Effect(() {
      score.value;
      level.value;
      return null;
    }, debugLabel: 'autosave');
    gameOver = onChange(
      () => dead.value,
      (_) {},
      fireImmediately: false,
      debugLabel: 'gameOver',
    );
  }
}

class _Hud extends StatelessWidget {
  const _Hud(this.game);

  final _Game game;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      SignalBuilder<double>(
        signal: game.hpRatio,
        builder: (_, v, _) => Text('$v'),
      ),
      SignalBuilder<int>(
        signal: game.potions,
        builder: (_, v, _) => Text('$v'),
      ),
      SignalBuilder<String>(signal: game.title, builder: (_, v, _) => Text(v)),
    ],
  );
}

void main() {
  testWidgets('screenshots', (tester) async {
    await tester.runAsync(_loadFonts);
    debugDisableShadows = false;
    tester.view
      ..physicalSize = const Size(1440, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final game = _Game();
    final controller = InspectorController(LoopbackTransport());
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          fontFamily: 'Roboto',
          platform: TargetPlatform.windows,
        ),
        home: Stack(
          children: [
            Offstage(child: _Hud(game)),
            RepaintBoundary(
              key: _boundary,
              child: InspectorScreen(controller: controller),
            ),
          ],
        ),
      ),
    );
    final started = controller.start();
    await tester.pump();
    await started;
    await tester.pump();

    // Some play: damage, pick-ups, a kill, a few frames of movement.
    for (var i = 0; i < 6; i++) {
      game.position.value = (x: 12.5 + i * 0.75, y: 4.0);
      await tester.pump(const Duration(milliseconds: 16));
    }
    game.hp.value = 64;
    game.inventory.value = [...game.inventory.value, 'potion'];
    game.enemies.value = 6;
    game.score.value = 1400;
    await tester.pump(const Duration(milliseconds: 120));
    game.hp.value = 52;
    game.score.value = 1475;
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pump();

    controller.select(InspectorService.debugIdOf(game.hpRatio));
    await tester.pump();
    // Let chip and theme animations finish.
    await tester.pump(const Duration(milliseconds: 400));
    await _shot(tester, 'wide_dark');

    controller.themeMode = ThemeMode.light;
    controller.select(InspectorService.debugIdOf(game.hp));
    await tester.pump();
    // Let chip and theme animations finish.
    await tester.pump(const Duration(milliseconds: 400));
    await _shot(tester, 'wide_light');

    controller.themeMode = ThemeMode.dark;
    controller.select(InspectorService.debugIdOf(game.dead));
    await tester.pump();
    await tester.pump();
    await tester.tap(find.text('Graph'));
    await tester.pumpAndSettle();
    await _shot(tester, 'graph');

    tester.view.physicalSize = const Size(600, 860);
    await tester.pumpAndSettle();
    await _shot(tester, 'narrow');

    await tester.pumpWidget(const SizedBox());
    controller.dispose();
    InspectorService.reset();
    game.save.dispose();
    game.gameOver.dispose();
    await tester.pump();
    debugDisableShadows = true;
  });
}
