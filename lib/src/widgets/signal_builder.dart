library;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../core/reactive.dart' show debugDescribeSignalListener;

/// Rebuilds a [State] when something it listens to notifies.
///
/// A notification that arrives while the frame is building, laying out or
/// painting cannot call `setState` safely, so the rebuild waits for the end
/// of that frame. Builders read the current value when they build, so a
/// value that changes and changes back within one frame shows correctly.
mixin _RebuildOnNotify<W extends StatefulWidget> on State<W> {
  bool _rebuildScheduled = false;

  /// The listener this state adds. One object for the state's whole life,
  /// so the just_signals DevTools tab can tell which widget it belongs to.
  late final VoidCallback _listener = _debugNamed(_onNotify);

  /// Called when something listened to notifies.
  void _onNotify() => _markNeedsRebuild();

  VoidCallback _debugNamed(VoidCallback listener) {
    assert(debugDescribeSignalListener(listener, _debugDescribe));
    return listener;
  }

  /// This widget and its ancestors, as the DevTools tab lists listeners
  /// (with a plain ellipsis: fonts without the midline one show a box).
  String _debugDescribe() => mounted
      ? (context as Element)
            .debugGetCreatorChain(6)
            .replaceAll('\u22EF', '\u2026')
      : '${widget.toStringShort()} (unmounted)';

  void _markNeedsRebuild() {
    if (!mounted) return;
    final scheduler = SchedulerBinding.instance;
    if (scheduler.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      if (_rebuildScheduled) return;
      _rebuildScheduled = true;
      scheduler.addPostFrameCallback((_) {
        _rebuildScheduled = false;
        if (mounted) setState(() {});
      });
      return;
    }
    setState(() {});
  }
}

/// A widget that rebuilds when its signal notifies.
///
/// Only this widget rebuilds, leaving the rest of the tree untouched. It
/// rebuilds on every notification, including `Signal.forceSet` with the
/// same object, like Flutter's `ValueListenableBuilder`.
///
/// ```dart
/// final count = Signal(0);
///
/// SignalBuilder<int>(
///   signal: count,
///   builder: (context, value, child) => Text('Count: $value'),
/// );
/// ```
class SignalBuilder<T> extends StatefulWidget {
  /// Creates a widget that rebuilds when [signal] notifies.
  const SignalBuilder({
    super.key,
    required this.signal,
    required this.builder,
    this.child,
  });

  /// The signal to listen to.
  final ValueListenable<T> signal;

  /// Builds the widget from the signal's current value.
  final Widget Function(BuildContext context, T value, Widget? child) builder;

  /// Optional child widget that doesn't depend on the signal value.
  final Widget? child;

  @override
  State<SignalBuilder<T>> createState() => _SignalBuilderState<T>();
}

class _SignalBuilderState<T> extends State<SignalBuilder<T>>
    with _RebuildOnNotify {
  @override
  void initState() {
    super.initState();
    widget.signal.addListener(_listener);
  }

  @override
  void didUpdateWidget(SignalBuilder<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.signal != widget.signal) {
      oldWidget.signal.removeListener(_listener);
      widget.signal.addListener(_listener);
    }
  }

  @override
  void dispose() {
    widget.signal.removeListener(_listener);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return widget.builder(context, widget.signal.value, widget.child);
  }
}

/// A widget that rebuilds when any of several signals notifies.
///
/// ```dart
/// SignalConsumer(
///   signals: [firstName, lastName],
///   builder: (context, child) => Text('${firstName.value} ${lastName.value}'),
/// );
/// ```
class SignalConsumer extends StatefulWidget {
  /// Creates a widget that rebuilds when any of [signals] notifies.
  const SignalConsumer({
    super.key,
    required this.signals,
    required this.builder,
    this.child,
  });

  /// The signals to listen to.
  final List<ValueListenable<Object?>> signals;

  /// Builder function called when any signal changes.
  final Widget Function(BuildContext context, Widget? child) builder;

  /// Optional child widget that doesn't depend on signal values.
  final Widget? child;

  @override
  State<SignalConsumer> createState() => _SignalConsumerState();
}

class _SignalConsumerState extends State<SignalConsumer> with _RebuildOnNotify {
  /// The signals listened to, each once even when listed twice (a
  /// [ChangeNotifier] would count a second registration).
  late Set<ValueListenable<Object?>> _listening = widget.signals.toSet();

  @override
  void initState() {
    super.initState();
    for (final signal in _listening) {
      signal.addListener(_listener);
    }
  }

  @override
  void didUpdateWidget(SignalConsumer oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = widget.signals.toSet();
    for (final signal in _listening) {
      if (!next.contains(signal)) signal.removeListener(_listener);
    }
    for (final signal in next) {
      if (!_listening.contains(signal)) signal.addListener(_listener);
    }
    _listening = next;
  }

  @override
  void dispose() {
    for (final signal in _listening) {
      signal.removeListener(_listener);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return widget.builder(context, widget.child);
  }
}

/// A widget that builds from two signals.
class SignalBuilder2<A, B> extends StatefulWidget {
  /// Creates a widget that rebuilds when [signal1] or [signal2] notifies.
  const SignalBuilder2({
    super.key,
    required this.signal1,
    required this.signal2,
    required this.builder,
    this.child,
  });

  /// The first signal.
  final ValueListenable<A> signal1;

  /// The second signal.
  final ValueListenable<B> signal2;

  /// Builds the widget from both signals' current values.
  final Widget Function(BuildContext context, A value1, B value2, Widget? child)
  builder;

  /// Optional child widget that doesn't depend on the signal values.
  final Widget? child;

  @override
  State<SignalBuilder2<A, B>> createState() => _SignalBuilder2State<A, B>();
}

class _SignalBuilder2State<A, B> extends State<SignalBuilder2<A, B>>
    with _RebuildOnNotify {
  @override
  void initState() {
    super.initState();
    widget.signal1.addListener(_listener);
    widget.signal2.addListener(_listener);
  }

  @override
  void didUpdateWidget(SignalBuilder2<A, B> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.signal1 != widget.signal1) {
      oldWidget.signal1.removeListener(_listener);
      widget.signal1.addListener(_listener);
    }
    if (oldWidget.signal2 != widget.signal2) {
      oldWidget.signal2.removeListener(_listener);
      widget.signal2.addListener(_listener);
    }
  }

  @override
  void dispose() {
    widget.signal1.removeListener(_listener);
    widget.signal2.removeListener(_listener);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return widget.builder(
      context,
      widget.signal1.value,
      widget.signal2.value,
      widget.child,
    );
  }
}

/// A widget that builds from three signals.
class SignalBuilder3<A, B, C> extends StatefulWidget {
  /// Creates a widget that rebuilds when any of the three signals notifies.
  const SignalBuilder3({
    super.key,
    required this.signal1,
    required this.signal2,
    required this.signal3,
    required this.builder,
    this.child,
  });

  /// The first signal.
  final ValueListenable<A> signal1;

  /// The second signal.
  final ValueListenable<B> signal2;

  /// The third signal.
  final ValueListenable<C> signal3;

  /// Builds the widget from the three signals' current values.
  final Widget Function(
    BuildContext context,
    A value1,
    B value2,
    C value3,
    Widget? child,
  )
  builder;

  /// Optional child widget that doesn't depend on the signal values.
  final Widget? child;

  @override
  State<SignalBuilder3<A, B, C>> createState() =>
      _SignalBuilder3State<A, B, C>();
}

class _SignalBuilder3State<A, B, C> extends State<SignalBuilder3<A, B, C>>
    with _RebuildOnNotify {
  @override
  void initState() {
    super.initState();
    widget.signal1.addListener(_listener);
    widget.signal2.addListener(_listener);
    widget.signal3.addListener(_listener);
  }

  @override
  void didUpdateWidget(SignalBuilder3<A, B, C> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.signal1 != widget.signal1) {
      oldWidget.signal1.removeListener(_listener);
      widget.signal1.addListener(_listener);
    }
    if (oldWidget.signal2 != widget.signal2) {
      oldWidget.signal2.removeListener(_listener);
      widget.signal2.addListener(_listener);
    }
    if (oldWidget.signal3 != widget.signal3) {
      oldWidget.signal3.removeListener(_listener);
      widget.signal3.addListener(_listener);
    }
  }

  @override
  void dispose() {
    widget.signal1.removeListener(_listener);
    widget.signal2.removeListener(_listener);
    widget.signal3.removeListener(_listener);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return widget.builder(
      context,
      widget.signal1.value,
      widget.signal2.value,
      widget.signal3.value,
      widget.child,
    );
  }
}

/// A widget that builds from one part of a signal's value.
///
/// It only rebuilds when [selector]'s result changes (`==`, or [equals] when
/// given). The selector may change between builds (say, a different index):
/// the part is always taken with the current one.
class SignalSelector<T, R> extends StatefulWidget {
  /// Creates a widget that builds from `selector(signal.value)`.
  const SignalSelector({
    super.key,
    required this.signal,
    required this.selector,
    required this.builder,
    this.equals,
    this.child,
  });

  /// The signal to listen to.
  final ValueListenable<T> signal;

  /// Picks the part of the value this widget builds from.
  final R Function(T value) selector;

  /// Builds the widget from the selected part.
  final Widget Function(BuildContext context, R selected, Widget? child)
  builder;

  /// Whether two selected parts count as the same (default `==`).
  final bool Function(R previous, R current)? equals;

  /// Optional child widget that doesn't depend on the selected part.
  final Widget? child;

  @override
  State<SignalSelector<T, R>> createState() => _SignalSelectorState<T, R>();
}

class _SignalSelectorState<T, R> extends State<SignalSelector<T, R>>
    with _RebuildOnNotify {
  /// The part shown by the last build.
  late R _selected;

  R _select() => widget.selector(widget.signal.value);

  @override
  void initState() {
    super.initState();
    _selected = _select();
    widget.signal.addListener(_listener);
  }

  @override
  void didUpdateWidget(SignalSelector<T, R> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.signal != widget.signal) {
      oldWidget.signal.removeListener(_listener);
      widget.signal.addListener(_listener);
    }
  }

  @override
  void dispose() {
    widget.signal.removeListener(_listener);
    super.dispose();
  }

  @override
  void _onNotify() {
    final next = _select();
    final equals = widget.equals;
    final same = equals == null ? _selected == next : equals(_selected, next);
    if (!same) _markNeedsRebuild();
  }

  @override
  Widget build(BuildContext context) {
    _selected = _select();
    return widget.builder(context, _selected, widget.child);
  }
}
