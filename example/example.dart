// A small tour of just_signals: signals, computed values, effects, batches,
// selectors and an async signal, in a widgets-only Flutter app.
import 'package:flutter/widgets.dart';
import 'package:just_signals/just_signals.dart';

void main() => runApp(const ExampleApp());

// --- State -----------------------------------------------------------------

/// The app's state, built from signals.
class CounterStore {
  /// The count.
  final count = Signal(0, debugLabel: 'count');

  /// A player with a name and a score, as one value.
  final player = Signal((name: 'Ada', score: 0), debugLabel: 'player');

  /// Twice the count; recomputed only when count changes.
  late final doubled = Computed(() => count.value * 2, debugLabel: 'doubled');

  /// Whether the count is even. Widgets reading it rebuild only when the
  /// answer flips, not on every count change.
  late final isEven = Computed(() => count.value.isEven, debugLabel: 'isEven');

  /// The player's name alone: ignores score changes.
  late final playerName = player.select((p) => p.name);

  /// A pretend network call.
  final greeting = AsyncSignal<String>(debugLabel: 'greeting');

  /// Logs every change of the count (an effect re-runs when what it read
  /// changes).
  late final Effect _logger = Effect(() {
    debugPrint('count is now ${count.value}');
    return null;
  });

  void start() => _logger;

  void increment() => count.value++;

  /// Two writes, one notification: listeners and effects run once.
  void scoreAndCount() => batch(() {
    count.value++;
    player.value = (name: player.value.name, score: player.value.score + 10);
  });

  void rename() => player.update(
    (p) => (name: p.name == 'Ada' ? 'Grace' : 'Ada', score: p.score),
  );

  Future<void> loadGreeting() => greeting.load(() async {
    await Future<void>.delayed(const Duration(milliseconds: 500));
    return 'Hello, ${player.value.name}!';
  });

  void dispose() {
    _logger.dispose();
    for (final s in [count, player, greeting]) {
      s.dispose();
    }
    doubled.dispose();
    isEven.dispose();
    playerName.dispose();
  }
}

// --- UI --------------------------------------------------------------------

class ExampleApp extends StatelessWidget {
  const ExampleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return WidgetsApp(
      color: const Color(0xFF3355FF),
      builder: (context, _) => const DefaultTextStyle(
        style: TextStyle(fontSize: 18, color: Color(0xFF202020)),
        child: ColoredBox(color: Color(0xFFF4F4F4), child: ExamplePage()),
      ),
    );
  }
}

class ExamplePage extends StatefulWidget {
  const ExamplePage({super.key});

  @override
  State<ExamplePage> createState() => _ExamplePageState();
}

class _ExamplePageState extends State<ExamplePage> {
  final store = CounterStore();

  @override
  void initState() {
    super.initState();
    store.start();
  }

  @override
  void dispose() {
    store.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 12,
        children: [
          // Rebuilds when count changes.
          SignalBuilder<int>(
            signal: store.count,
            builder: (_, count, _) => Text('Count: $count'),
          ),
          // Rebuilds when count or doubled changes.
          SignalBuilder2<int, int>(
            signal1: store.count,
            signal2: store.doubled,
            builder: (_, count, doubled, _) => Text('$count x 2 = $doubled'),
          ),
          // Rebuilds only when the parity flips.
          SignalBuilder<bool>(
            signal: store.isEven,
            builder: (_, even, _) => Text(even ? 'Even' : 'Odd'),
          ),
          // Rebuilds only when the name changes, not the score.
          SignalBuilder<String>(
            signal: store.playerName,
            builder: (_, name, _) => Text('Player: $name'),
          ),
          // Or select inside the widget.
          SignalSelector<({String name, int score}), int>(
            signal: store.player,
            selector: (p) => p.score,
            builder: (_, score, _) => Text('Score: $score'),
          ),
          SignalBuilder<SignalSnapshot<String>>(
            signal: store.greeting,
            builder: (_, snapshot, _) => Text(switch (snapshot.state) {
              AsyncState.idle => 'Greeting: not loaded',
              AsyncState.loading || AsyncState.refreshing => 'Greeting: ...',
              AsyncState.data => 'Greeting: ${snapshot.requireData}',
              AsyncState.error => 'Greeting failed: ${snapshot.error}',
            }),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              _Button('+1', store.increment),
              _Button('+1 and +10 score', store.scoreAndCount),
              _Button('Rename', store.rename),
              _Button('Load greeting', store.loadGreeting),
            ],
          ),
        ],
      ),
    );
  }
}

class _Button extends StatelessWidget {
  const _Button(this.label, this.onTap);

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0xFF3355FF),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Text(
            label,
            style: const TextStyle(color: Color(0xFFFFFFFF), fontSize: 16),
          ),
        ),
      ),
    );
  }
}
