part of 'reactive.dart';

/// Owns signals, computed values and effects, and disposes them together.
///
/// Everything created inside [run] is registered with the scope. Disposing
/// the scope disposes its child scopes, then its effects, computed values
/// and signals.
///
/// ```dart
/// final scope = SignalScope();
/// scope.run(() {
///   final count = Signal(0); // Registered with scope
///   final doubled = Computed(() => count.value * 2); // Registered with scope
///   watch(() => print(doubled.value)); // An Effect, registered with scope
/// });
/// scope.dispose(); // Disposes all three
/// ```
class SignalScope {
  /// Creates a scope, as a child of [parent] when given.
  SignalScope({this.parent, String? debugLabel})
    : _debugLabel = debugLabel ?? 'SignalScope' {
    final parent = this.parent;
    if (parent != null) {
      if (parent._isDisposed) {
        throw StateError('Cannot create a child of a disposed scope');
      }
      parent._children.add(this);
    }
  }

  /// The parent scope, if any. Disposing it disposes this one.
  final SignalScope? parent;
  final String _debugLabel;

  final Set<Signal<Object?>> _signals = LinkedHashSet.identity();
  final Set<Computed<Object?>> _computeds = LinkedHashSet.identity();
  final Set<Effect> _effects = LinkedHashSet.identity();
  final Set<SignalScope> _children = LinkedHashSet.identity();

  bool _isDisposed = false;

  /// The scope whose [run] is in progress.
  static SignalScope? _current;

  /// The scope whose [run] is in progress, if any.
  static SignalScope? get current => _current;

  /// Runs [fn] with this as the [current] scope, so the signals, computed
  /// values and effects it creates are registered here.
  T run<T>(T Function() fn) {
    if (_isDisposed) throw StateError('Cannot run in a disposed scope');
    final previous = _current;
    _current = this;
    try {
      return fn();
    } finally {
      _current = previous;
    }
  }

  /// Runs [fn] in [scope]. Same as `scope.run(fn)`.
  static T runInScope<T>(SignalScope scope, T Function() fn) => scope.run(fn);

  /// Creates a child scope, disposed along with this one.
  SignalScope createChild({String? debugLabel}) =>
      SignalScope(parent: this, debugLabel: debugLabel);

  /// Registers a [Signal], [Computed] or [Effect] with this scope, taking it
  /// out of the scope it belonged to before.
  void register(Object item) {
    if (_isDisposed) {
      throw StateError('Cannot register to disposed scope');
    }
    switch (item) {
      case Effect():
        if (item._owner != this) item._owner?._forget(item);
        item._owner = this;
        _effects.add(item);
      case Computed<Object?>():
        if (item._owner != this) item._owner?._forget(item);
        item._owner = this;
        _computeds.add(item);
      case Signal<Object?>():
        if (item._owner != this) item._owner?._forget(item);
        item._owner = this;
        _signals.add(item);
      default:
        throw ArgumentError.value(
          item,
          'item',
          'Only a Signal, Computed or Effect can be registered',
        );
    }
  }

  /// Takes [item] out of this scope without disposing it.
  void unregister(Object item) {
    _forget(item);
    switch (item) {
      case Effect() when item._owner == this:
        item._owner = null;
      case ReadonlySignal<Object?>() when item._owner == this:
        item._owner = null;
    }
  }

  void _forget(Object item) {
    switch (item) {
      case Effect():
        _effects.remove(item);
      case Computed<Object?>():
        _computeds.remove(item);
      case Signal<Object?>():
        _signals.remove(item);
    }
  }

  /// Disposes everything in this scope and its child scopes.
  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;

    for (final child in _children.toList(growable: false)) {
      child.dispose();
    }
    _children.clear();

    // Effects first: they read the computed values and signals.
    for (final effect in _effects.toList(growable: false)) {
      effect.dispose();
    }
    _effects.clear();

    for (final computed in _computeds.toList(growable: false)) {
      computed.dispose();
    }
    _computeds.clear();

    for (final signal in _signals.toList(growable: false)) {
      signal.dispose();
    }
    _signals.clear();

    parent?._children.remove(this);
  }

  /// Whether this scope has been disposed.
  bool get isDisposed => _isDisposed;

  /// How many signals, computed values and effects are registered here.
  int get itemCount => _signals.length + _computeds.length + _effects.length;

  @override
  String toString() =>
      '$_debugLabel(signals: ${_signals.length}, computed: ${_computeds.length}, effects: ${_effects.length})';
}

/// Creates a scope, runs [fn] in it and returns the scope.
///
/// ```dart
/// final scope = scoped(() {
///   final count = Signal(0);
///   // ... use count
/// });
/// // Later...
/// scope.dispose();
/// ```
SignalScope scoped(void Function() fn, {String? debugLabel}) {
  final scope = SignalScope(debugLabel: debugLabel);
  scope.run(fn);
  return scope;
}
