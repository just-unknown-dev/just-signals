# Just Signals

Signal-driven state management for Flutter, built for **just_game_engine** and
usable in any Flutter app. Signals, lazy computed values and effects share one
glitch-free dependency graph, and widgets rebuild only when what they show
changes.

## Features

- **Core**: `Signal`, `Computed` and `Effect` with automatic dependency
  tracking, `batch`, `transaction` (with rollback) and `SignalScope` for
  lifetimes
- **Glitch-free updates**: listeners and effects run once per change, after
  the write or batch, and always see consistent values
- **Lazy, cached computed values** that stop a change from spreading when their
  result is the same
- **Flutter widgets**: `SignalBuilder`, `SignalBuilder2/3`, `SignalConsumer`,
  `SignalSelector`, providers and adapters to and from `ValueNotifier`
- **Async**: `AsyncSignal`, `FutureSignal`, `StreamSignal` and friends, where
  only the latest operation counts
- **DevTools tab**: every signal, computed value and effect of a running app
  in Flutter DevTools, with values, links, a live log of changes and editing

## Installation

Add to your `pubspec.yaml`:

```yaml
dependencies:
  just_signals: ^2.0.0
```

## Quick Start

### Signals

```dart
import 'package:just_signals/just_signals.dart';

final count = Signal(0);

print(count.value); // 0 (inside a Computed or Effect this records a dependency)
count.value++; // notifies dependents
count.update((c) => c * 2);
count.forceSet(count.value); // notify even when the value is the same
print(count.peek()); // read without recording a dependency
```

### Computed values

```dart
final firstName = Signal('John');
final lastName = Signal('Doe');

final fullName = Computed(() => '${firstName.value} ${lastName.value}');

print(fullName.value); // 'John Doe'
firstName.value = 'Jane';
print(fullName.value); // 'Jane Doe'
```

A computed is lazy: it runs on first read and again only when a signal it read
has changed. When the new result equals the old one (`==`, or `equals:`),
nothing that depends on it reacts. If the computation throws, the error is
kept and thrown on every read until a source changes.

### Effects

```dart
final count = Signal(0);

final effect = Effect(() {
  print('Count changed to: ${count.value}');
  return () => print('Cleanup'); // optional
});

count.value = 1; // Prints "Cleanup" then "Count changed to: 1"
effect.dispose(); // Prints "Cleanup"
```

Helpers: `watch(() => ...)` for effects without cleanup, `onChange(selector,
callback)` to react when one value changes, and `untracked(() => ...)` to read
without subscribing. Effects can be paused and resumed.

### Batching and transactions

```dart
batch(() {
  x.value = 10;
  y.value = 20;
}); // listeners and effects run once, here

transaction(() {
  gold.value -= price;
  if (gold.value < 0) throw InsufficientFunds();
}); // on error: values restored, nobody notified, error rethrown
```

Values are written at once, so computed values read inside a batch are already
up to date; only the notifications wait.

### Selecting part of a value

```dart
final user = Signal(User(name: 'Ada', score: 0));

final name = user.select((u) => u.name); // ignores score changes
final evens = numbers.whereItems((n) => n.isEven);
final labels = numbers.mapItems((n) => 'n$n');
final fullName = combine2(firstName, lastName, (a, b) => '$a $b');
```

### Scopes

```dart
final scope = SignalScope();
scope.run(() {
  final count = Signal(0); // registered with scope
  watch(() => print(count.value)); // an Effect, registered with scope
});
scope.dispose(); // disposes both
```

## Flutter Widgets

### SignalBuilder

Rebuilds when the signal notifies (like `ValueListenableBuilder`):

```dart
SignalBuilder<int>(
  signal: count,
  builder: (context, value, child) => Text('Count: $value'),
);
```

`SignalBuilder2` and `SignalBuilder3` do the same for two and three signals. A
signal written while a frame is being built, laid out or painted rebuilds its
widgets at the end of that frame.

### SignalConsumer (several signals)

```dart
SignalConsumer(
  signals: [firstName, lastName],
  builder: (context, child) => Text('${firstName.value} ${lastName.value}'),
);
```

### SignalSelector (partial rebuilds)

Only rebuilds when the selected part changes:

```dart
SignalSelector<User, String>(
  signal: userSignal,
  selector: (user) => user.name,
  builder: (context, name, child) => Text(name),
);
```

### Ownership and adapters

- `SignalScopeWidget` owns a `SignalScope` for its subtree;
  `context.createSignal(...)` registers a signal with it.
- `SignalProvider`, `ComputedProvider` and `EffectWidget` own one signal,
  computed value or effect while mounted.
- `signal.toValueNotifier()`, `valueListenable.toSignal()`,
  `ValueNotifierSignal` and `ListenableSignal` connect to existing Flutter code.

## Async Support

### AsyncSignal

```dart
final userSignal = AsyncSignal<User>();

await userSignal.load(() => api.fetchUser(userId)); // a newer load wins

SignalBuilder<SignalSnapshot<User>>(
  signal: userSignal,
  builder: (_, snapshot, _) {
    if (snapshot.isLoading) return const Text('Loading…');
    if (snapshot.hasError) return Text('Error: ${snapshot.error}');
    return Text('Hello ${snapshot.requireData.name}');
  },
);
```

### StreamSignal and FutureSignal

```dart
final messages = StreamSignal(messageStream); // cancelled on dispose
final config = FutureSignal(() => loadConfig());
final search = DebouncedFutureSignal<List<Result>>(
  duration: const Duration(milliseconds: 300),
);
search.schedule(() => api.search(query)); // a slower old search never wins
```

## Flutter DevTools

Debug builds come with a **just_signals** tab in Flutter DevTools. Run the app
in debug mode, open DevTools (the link `flutter run` prints, or "Dart: Open
DevTools" in VS Code) and pick the tab; DevTools asks once whether to enable
it.

- **List**: every signal, computed value and effect, with its value, how often
  it changed or ran, how long its last computation took, what it reads and
  what depends on it. Search, filter by kind, hide what nothing uses, and sort
  by changes, time or recency. Rows light up as they change.
- **Details**: the full value, the computed values and effects that read it,
  and its listeners, named after the widget that added them
  (`SignalBuilder<int> ← HealthBar ← Hud …`). Set a value that is a bool,
  number, string or null; notify again, recompute, or run, pause and resume
  an effect.
- **Graph**: what the selected node reads on the left and what reads it on
  the right, up to four links away.
- **Log**: each write, changed computed value and effect run, with times.

Name what you create to find it there: `Signal(0, debugLabel: 'player.hp')`.

The app does almost nothing for the tab until it connects: it keeps a weak
reference to each signal, and gathers changes only while a tab is open.
Release and profile builds record nothing. To leave it out of debug builds
too, set `SignalsDevTools.enabled = false` before creating any signal.

## ECS Integration

The reactive ECS classes (`ComponentSignal`, `EntitySignal`, `WorldSignal`,
`ReactiveSystem` and `ReactiveComponent`) come from the `just_game_engine`
package, which depends on `just_signals`:

```dart
import 'package:just_game_engine/just_game_engine.dart';

final transformSignals = TransformSignals(transform);
SignalBuilder<double>(
  signal: transformSignals.x,
  builder: (_, x, _) => Text('X: $x'),
);

final worldSignal = world.toSignal();
SignalBuilder<int>(
  signal: worldSignal.entityCount,
  builder: (_, count, _) => Text('Entities: $count'),
);
```

## Memory Layer

The zero-GC memory layer (`MemoryArena`, `ObjectPool`, `PoolManager`,
`TypedBuffer`) is in the separate
[`just_memory`](https://pub.dev/packages/just_memory) package. Depend on it
directly.

## Migrating from 1.x

- `AsyncSnapshot` is now `SignalSnapshot` (it clashed with Flutter's);
  `hasData` is true for null data too.
- `package:just_signals` no longer re-exports `just_memory`.
- `on(...)` is now `onChange(...)`. `once(...)` is gone (it only ran the
  function once, right away: call the function instead).
- The top-level `map(...)` and `where(...)` are now the `mapItems` and
  `whereItems` extension methods; `Selector` is gone (use `select`, which now
  takes `equals:`); the `.signal` extension on every object is gone (use
  `Signal(x)` or `signal(x)`).
- `SignalBatch`, `SignalTransaction` and `Signal.startTracking/stopTracking`
  are internal now; `dispatchNotifications` is gone.
- `Computed` is lazy and only notifies when its result changes;
  `dependencies` may include computed values.
- `SignalBuilder` rebuilds on every notification, `forceSet` included.
- Listener and effect errors are reported through `FlutterError.reportError`
  instead of being thrown at the writer. An effect whose first run throws is
  disposed, and the error is rethrown from its constructor.
- A listener added twice must be removed twice (as with `ChangeNotifier`);
  it is still called once per change.
- `SignalScope.run` registers signals and computed values too, and
  `register` throws for anything else.
- `FutureListSignal` lost `parallel` (the futures are already running);
  `StreamSignal` lost `cancelOnDispose` (it always cancels);
  `BroadcastStreamSignal` is gone.
- Two extensions were renamed, which only matters if you name them (in
  `show`/`hide`, say): `SignalSelectorExtension` is now
  `SignalSelectExtension`, and `toChangeNotifier()` moved from
  `SignalToValueNotifier` to `SignalToChangeNotifier`.

## Best Practices

1. **Batch related updates**, so listeners and effects run once.
2. **Select** when a widget needs only part of a signal's value.
3. **Create computed values once** (as `late final` fields), not in `build`.
4. **Dispose** signals, computed values and effects you created, or put them
   in a `SignalScope`.

## Architecture Overview

```
┌────────────────────────────────────────────────────────┐
│                    Flutter UI Layer                    │
│  ┌─────────────┐ ┌──────────────┐ ┌─────────────────┐  │
│  │SignalBuilder│ │SignalConsumer│ │ SignalSelector  │  │
│  └──────┬──────┘ └──────┬───────┘ └────────┬────────┘  │
└─────────┼───────────────┼──────────────────┼───────────┘
          │               │                  │
┌─────────┴───────────────┴──────────────────┴───────────┐
│              just_signals — Signals Layer              │
│  ┌──────┐   ┌────────┐   ┌──────┐   ┌───────────────┐  │
│  │Signal│   │Computed│   │Effect│   │ AsyncSignal   │  │
│  └──┬───┘   └───┬────┘   └──┬───┘   └───────────────┘  │
└─────┼───────────┼───────────┼──────────────────────────┘
      │           │           │
┌─────┴───────────┴───────────┴──────────────────────────┐
│         just_game_engine — ECS Integration             │
│  ┌───────────────┐  ┌────────────┐  ┌──────────────┐   │
│  │ComponentSignal│  │EntitySignal│  │ReactiveSystem│   │
│  └───────────────┘  └────────────┘  └──────────────┘   │
└────────────────────────────────────────────────────────┘
```

See [ARCHITECTURE_GUIDE.md](ARCHITECTURE_GUIDE.md) for a longer walkthrough.

## License

BSD 3-Clause License - see LICENSE file for details.
