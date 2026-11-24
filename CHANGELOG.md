## [2.0.0] - 2026-11-22

A rebuilt reactive core and an audit's worth of fixes. See "Migrating from
1.x" in the README.

### Changed (breaking)

- New core: one dependency graph shared by `Signal`, `Computed` and `Effect`.
  Writes mark dependents stale at once; listeners and effects run once, after
  the write or batch, untracked, and always see consistent values.
- `Computed` is lazy (computes on first read), holds no subscriptions while
  nothing watches it, and only notifies when its result changes (`==` or the
  new `equals:`). Errors are cached and rethrown until a source changes.
- `AsyncSnapshot` is renamed `SignalSnapshot` (it clashed with Flutter's); it
  has value equality and a real `hasData` flag.
- `package:just_signals` no longer re-exports `just_memory`; the dependency is
  gone.
- `on` is now `onChange` (with `equals:`; the callback runs untracked).
  `once`, the top-level `map`/`where`, `Selector`, the `.signal` extension on
  every object, `BroadcastStreamSignal`, `FutureListSignal.parallel` and
  `StreamSignal.cancelOnDispose` are removed. `mapItems`/`whereItems` replace
  `map`/`where`.
- `SignalBatch`, `SignalTransaction`, `Signal.startTracking/stopTracking/
  isTracking` and `dispatchNotifications` are no longer public.
- `SignalBuilder` rebuilds on every notification (so `forceSet` with the same
  object rebuilds it), like `ValueListenableBuilder`.
- Errors thrown by listeners, effects and cleanups are reported through
  `FlutterError.reportError` and no longer stop the other listeners. If
  `FlutterError.onError` itself throws, that error comes out once the batch
  has finished all its work.
- An effect whose first run throws is disposed, and the error is rethrown to
  the code that created it.
- A listener or effect that runs more than 100 times in one update is taken
  to be a loop and raises a `StateError` (a long chain of effects, each
  running once, is fine).
- A listener added twice stays until it is removed twice, as with
  `ChangeNotifier`; it is called once per change. `listenerCount` counts
  different listeners.
- Cleanups run untracked, and a computed or effect that depended on a
  disposed signal no longer hears from it, even after re-subscribing.
- A `transaction` that fails also puts back the computed values read inside
  it, so their listeners and effects are not told either.

### Added

- A **just_signals tab in Flutter DevTools** (debug builds): every signal,
  computed value and effect with its value, links, run counts and times; the
  graph around one; a live log of changes; and setting values, notifying,
  recomputing, and running or pausing effects. Listeners added by
  `SignalBuilder` and friends are named after their widget. It costs a weak
  reference per signal until the tab connects, and nothing in release or
  profile builds. `SignalsDevTools.enabled = false` turns it off.
- `ReadonlySignal<T>`, the common base of `Signal` and `Computed`; `peek()`,
  `debugLabel` and `watch()` on both.
- `untracked()`, `Effect.isPaused`, and `equals:` on `Computed`, `computed()`
  and `select()`.

### Fixed

- `transaction()` never rolled back (and notified listeners anyway).
- `once()` always threw a `LateError`.
- Disposing a `SignalScope` with child scopes threw a
  `ConcurrentModificationError`; a scope made with `parent:` was not disposed
  with its parent.
- An effect reading a computed tracked the computed's old dependencies, so it
  stopped reacting after a condition inside the computed flipped.
- A computed read inside `batch()` returned a stale value.
- `Computed.invalidate()` silenced the next real change.
- A computed or effect that threw once lost all its subscriptions.
- One throwing listener stopped the rest; inside a batch, other signals'
  notifications were lost.
- `select()` and `combineAll()` notified even when nothing they hold changed.
- Reads made by listeners became dependencies of the effect whose write
  triggered them.
- `SignalBuilder` could show a stale value when a signal changed and changed
  back within one frame; signals written during build no longer throw.
- `SignalSelector` kept using the first `selector` it was given.
- `AsyncSignal.load` and `DebouncedFutureSignal` let a slower, older operation
  overwrite a newer one; `FutureSignal.reset()` did not stop the running one.
- `toValueNotifier()` and `toSignal()` never removed their listeners; writing
  the signal after disposing the notifier threw.
- `Effect.trigger()` undid `pause()`, and changes made while paused were lost.
- Disposing a signal or effect outside `run()` removed it from the wrong
  scope.
- `FutureListSignal` could leave errors from later futures unhandled.
- `StreamSignal.isActive` stayed true after the stream ended.
- Every notification copied the listener list.
- `SignalScopeWidget.of` (and `context.createSignal`) can be used from
  `initState`.
- `SignalBuilder2` and `SignalBuilder3` stopped listening to a signal when
  their signals swapped places.
- `SignalConsumer` left a listener behind when a notifier listed twice was
  dropped from its list.
- `ValueNotifierSignal`: the notifier's listeners saw the signal's old value.

---

## [1.0.2] - 2026-04-19

### Changed

- Moved the memory management layer out of `just_signals` into the dedicated `just_memory` package.
- `ObjectPool`, `RoundRobinPool`, `MemoryArena`, `TypedBuffer`, and `PoolManager` now live in `just_memory` for clearer package boundaries and reuse across the Just ecosystem.

---

## [1.0.1] - 2026-03-07

Fixed the git repository URL in `pubspec.yaml` to point to the correct GitHub repository for `just_signals`.

---

## [1.0.0] - 2026-03-07

Initial stable release of **just_signals** — a high-performance, signal-driven
state management package built for Flutter and `just_game_engine`.

### Core Signals (`lib/src/core/`)

- **`Signal<T>`** — mutable reactive primitive; notifies listeners only when
  the value actually changes. Supports `update()`, `forceNotify()`, and
  `debugLabel` for DevTools visibility.
- **`Computed<T>`** — lazily evaluated derived value that automatically tracks
  its own dependencies and caches the result until invalidated. Detects and
  throws on circular dependencies.
- **`Effect`** — side-effect callback that auto-tracks signal access, re-runs
  on dependency changes, and supports optional cleanup functions. Can be
  paused, resumed, and manually triggered.
- **`batch()` / `SignalBatch.run()`** — defers all listener notifications until
  the batch completes, collapsing multiple signal writes into a single
  rebuild pass.
- **`transaction()`** — like `batch()` but rolls back all signal values to
  their pre-transaction state if an exception is thrown.
- **`Selector<T, R>`** — derives a sub-value from a signal; only notifies
  when the selected portion changes. Extension `.select()` and `.selectMany()`
  available on all `Signal<T>` instances.
- **`combine2()` / `combine3()` / `combine4()`** — combines multiple signals
  into a single `Computed<R>` value.
- **`SignalScope`** — lifecycle container that automatically disposes all
  registered `Effect` instances when the scope is disposed.

### Flutter Widgets (`lib/src/widgets/`)

- **`SignalBuilder<T>`** — rebuilds only when a single `Signal<T>` or
  `Computed<T>` changes. Accepts an optional static `child` to avoid
  rebuilding unchanged sub-trees.
- **`SignalConsumer`** — rebuilds when any signal in a provided list changes.
  Ideal for widgets that depend on 2–5 related signals.
- **`SignalSelector<T, R>`** — subscribes to a derived slice of a signal;
  granular rebuilds without a full `Computed` declaration.
- **`SignalScopeWidget`** — `InheritedWidget` wrapper that exposes a
  `SignalScope` to the subtree, enabling automatic effect disposal tied to
  the widget lifecycle.
- **`SignalListenableBuilder`** — bridge for any `ValueListenable<T>` source,
  enabling `Signal` to integrate with existing Flutter APIs.

### Async Support (`lib/src/async/`)

- **`AsyncSignal<T>`** — wraps an async operation and exposes `idle`,
  `loading`, `data`, `error`, and `refreshing` states as a single
  `Signal<AsyncSnapshot<T>>`. Supports cancellation and refresh.
- **`StreamSignal<T>`** — wraps a `Stream<T>` with proper lifecycle
  management; auto-subscribes and disposes with the signal.
- **`FutureSignal<T>`** — wraps a `Future<T>` as a one-shot async signal,
  exposing the same loading/error/data pattern.

### Memory Layer — Zero-GC (`lib/src/memory/`)

- **`ObjectPool<T>`** — pre-allocates a pool of objects and recycles them via
  `acquire()` / `release()`, eliminating GC pressure in hot game-loop paths.
  Supports `initialSize`, `maxSize`, per-acquire and per-release callbacks,
  `prewarm()`, `shrink()`, and `releaseAll()`.
- **`RoundRobinPool<T>`** — fixed-size rotating pool; `next()` always returns
  the oldest object in the rotation, ideal for audio players and particle slots.
- **`MemoryArena`** — pre-allocated typed `Float32List` arena for entity
  position, velocity, and scale data. In-place `applyVelocity()` operation
  with no heap allocation per tick.
- **`TypedBuffer<T>`** — growable typed buffer with amortised resizing,
  optimised for particle and vertex data accumulation.
- **`PoolManager`** — centralised registry for multiple named `ObjectPool`
  instances; `register<T>()`, `acquire<T>()`, and `release<T>()` by key.

