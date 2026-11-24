library;

import 'package:flutter/widgets.dart';

import '../core/reactive.dart';

/// Provides a [SignalScope] to descendant widgets for automatic cleanup.
///
/// When this widget is disposed, everything registered with its scope is
/// disposed too. Register with [SignalWidgetExtension.createSignal] and
/// [SignalWidgetExtension.createComputed], or with `scope.run(...)`:
///
/// ```dart
/// SignalScopeWidget(
///   child: MyGameUI(),
/// );
///
/// // In MyGameUI's State:
/// late final count = context.createSignal(0); // Disposed with the scope
/// ```
class SignalScopeWidget extends StatefulWidget {
  /// Creates a widget that owns a [SignalScope] for [child]'s subtree.
  const SignalScopeWidget({super.key, required this.child, this.debugLabel});

  /// The subtree that can use the scope.
  final Widget child;

  /// A name for the scope, for debugging.
  final String? debugLabel;

  /// The nearest [SignalScope] above [context], if any.
  ///
  /// The scope never changes for the life of a [SignalScopeWidget], so this
  /// does not make [context] depend on it, and it may be called from
  /// `initState`.
  static SignalScope? of(BuildContext context) {
    return context
        .getInheritedWidgetOfExactType<_SignalScopeInherited>()
        ?.scope;
  }

  /// The nearest [SignalScope] above [context]; throws if there is none.
  static SignalScope require(BuildContext context) {
    final scope = of(context);
    if (scope == null) {
      throw FlutterError('No SignalScopeWidget found in widget tree');
    }
    return scope;
  }

  @override
  State<SignalScopeWidget> createState() => _SignalScopeWidgetState();
}

class _SignalScopeWidgetState extends State<SignalScopeWidget> {
  late final SignalScope _scope = SignalScope(debugLabel: widget.debugLabel);

  @override
  void dispose() {
    _scope.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _SignalScopeInherited(scope: _scope, child: widget.child);
  }
}

class _SignalScopeInherited extends InheritedWidget {
  const _SignalScopeInherited({required this.scope, required super.child});

  final SignalScope scope;

  @override
  bool updateShouldNotify(_SignalScopeInherited oldWidget) {
    return scope != oldWidget.scope;
  }
}

/// A widget that owns a signal for its lifetime.
///
/// The signal from [create] is made once and disposed when this widget
/// unmounts.
///
/// ```dart
/// SignalProvider<int>(
///   create: (context) => Signal(0),
///   builder: (context, signal) => SignalBuilder(
///     signal: signal,
///     builder: (_, count, _) => Text('$count'),
///   ),
/// );
/// ```
class SignalProvider<T> extends StatefulWidget {
  /// Creates a widget that owns the signal made by [create].
  const SignalProvider({
    super.key,
    required this.create,
    required this.builder,
    this.dispose,
  });

  /// Creates the signal. Called once, from `initState`.
  final Signal<T> Function(BuildContext context) create;

  /// Builds the child widget with access to the signal.
  final Widget Function(BuildContext context, Signal<T> signal) builder;

  /// Optional custom dispose logic, used instead of `signal.dispose()`.
  final void Function(Signal<T> signal)? dispose;

  @override
  State<SignalProvider<T>> createState() => _SignalProviderState<T>();
}

class _SignalProviderState<T> extends State<SignalProvider<T>> {
  late final Signal<T> _signal;

  @override
  void initState() {
    super.initState();
    _signal = widget.create(context);
  }

  @override
  void dispose() {
    final custom = widget.dispose;
    if (custom != null) {
      custom(_signal);
    } else {
      _signal.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return widget.builder(context, _signal);
  }
}

/// A widget that owns a computed value for its lifetime.
///
/// [compute] is captured on the first build; a different function passed
/// later is ignored. Give the widget a new key to start over.
class ComputedProvider<T> extends StatefulWidget {
  /// Creates a widget that owns `Computed(compute)`.
  const ComputedProvider({
    super.key,
    required this.compute,
    required this.builder,
  });

  /// The computation, captured once.
  final T Function() compute;

  /// Builds the child widget with access to the computed value.
  final Widget Function(BuildContext context, Computed<T> computed) builder;

  @override
  State<ComputedProvider<T>> createState() => _ComputedProviderState<T>();
}

class _ComputedProviderState<T> extends State<ComputedProvider<T>> {
  late final Computed<T> _computed = Computed(widget.compute);

  @override
  void dispose() {
    _computed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return widget.builder(context, _computed);
  }
}

/// A widget that runs an effect while it is mounted.
///
/// [effect] is captured on the first build; a different function passed
/// later is ignored. Give the widget a new key to start over.
class EffectWidget extends StatefulWidget {
  /// Creates a widget that runs [effect] until it unmounts.
  const EffectWidget({super.key, required this.effect, required this.child});

  /// The effect function, captured once. It may return a cleanup.
  final void Function()? Function() effect;

  /// The subtree below.
  final Widget child;

  @override
  State<EffectWidget> createState() => _EffectWidgetState();
}

class _EffectWidgetState extends State<EffectWidget> {
  late final Effect _effect;

  @override
  void initState() {
    super.initState();
    _effect = Effect(widget.effect);
  }

  @override
  void dispose() {
    _effect.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return widget.child;
  }
}

/// Creates signals owned by the nearest [SignalScopeWidget].
extension SignalWidgetExtension on BuildContext {
  /// The nearest [SignalScope], if any.
  SignalScope? get signalScope => SignalScopeWidget.of(this);

  /// Creates a signal registered with the nearest scope.
  ///
  /// Call it once (in `initState` or a `late final` field), not in `build`,
  /// or every build makes a new signal. With no [SignalScopeWidget] above,
  /// nothing owns the signal: dispose it yourself.
  Signal<T> createSignal<T>(T initialValue, {String? debugLabel}) {
    final signal = Signal(initialValue, debugLabel: debugLabel);
    signalScope?.register(signal);
    return signal;
  }

  /// Creates a computed value registered with the nearest scope.
  ///
  /// Call it once (in `initState` or a `late final` field), not in `build`.
  /// With no [SignalScopeWidget] above, dispose it yourself.
  Computed<T> createComputed<T>(T Function() compute, {String? debugLabel}) {
    final computed = Computed(compute, debugLabel: debugLabel);
    signalScope?.register(computed);
    return computed;
  }
}
