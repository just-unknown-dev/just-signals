part of 'reactive.dart';

/// A value that can be read and watched: a [Signal] or a [Computed].
///
/// Reading [value] inside a [Computed] or an [Effect] makes it a dependency
/// of that computed or effect. It also works as a Flutter [ValueListenable],
/// so it plugs into `ValueListenableBuilder`, `AnimatedBuilder` and friends.
///
/// Listeners are called after the write (or the [batch]) that changed the
/// value has finished, once per change. An error thrown by a listener is
/// reported through [FlutterError.reportError] and does not stop the others.
///
/// As with a [ChangeNotifier], a listener added twice stays until it is
/// removed twice; it is called once per change.
abstract class ReadonlySignal<T> implements ValueListenable<T>, _Job {
  ReadonlySignal._(this._debugLabel) {
    SignalScope._current?.register(this);
    assert(_debugCreated(this));
  }

  final String _debugLabel;

  /// Bumped every time the value changes.
  int _version = 0;

  /// The [_version] the listeners last heard about.
  int _listenerVersion = 0;

  /// Computeds and effects that depend on this.
  final Set<_Target> _targets = LinkedHashSet<_Target>.identity();

  /// Each listener with how many times it was added and not yet removed.
  final Map<VoidCallback, int> _listeners = <VoidCallback, int>{};

  /// The listeners as a list, rebuilt only after one is added or removed.
  List<VoidCallback>? _listenerSnapshot;

  bool _listenerJobQueued = false;

  /// The scope this belongs to, if any.
  SignalScope? _owner;

  /// A name for debugging, shown by [toString].
  String get debugLabel => _debugLabel;

  /// The current value.
  ///
  /// Inside a [Computed] or an [Effect] this records a dependency.
  @override
  T get value;

  /// The current value, without recording a dependency.
  T peek() {
    final previous = _activeTarget;
    _activeTarget = null;
    try {
      return value;
    } finally {
      _activeTarget = previous;
    }
  }

  /// Whether a computed, an effect or a listener depends on this.
  bool get _isObserved => _targets.isNotEmpty || _listeners.isNotEmpty;

  /// Records a read of this inside the running computed or effect.
  void _trackRead() {
    _activeTarget?._track(this);
  }

  void _addTarget(_Target target) {
    final wasObserved = _isObserved;
    if (_targets.add(target) && !wasObserved) _onFirstObserver();
    assert(_debugTouched(this));
  }

  void _removeTarget(_Target target) {
    if (_targets.remove(target) && !_isObserved) _onLastObserverGone();
    assert(_debugTouched(this));
  }

  /// Something started depending on this.
  void _onFirstObserver() {}

  /// Nothing depends on this anymore.
  void _onLastObserverGone() {}

  /// The value changed (or was forced): bump the version and tell everyone.
  void _changed() {
    _version++;
    _globalVersion++;
    _startBatch();
    try {
      _notifyTargets();
      _queueListeners();
    } finally {
      _endBatch();
    }
  }

  void _notifyTargets() {
    for (final target in _targets) {
      target._notify();
    }
  }

  void _queueListeners() {
    if (_listeners.isEmpty || _listenerJobQueued) return;
    _listenerJobQueued = true;
    _pending.add(this);
  }

  /// Gets [_version] current before listeners are compared against it.
  void _prepareForListeners() {}

  @override
  void _runJob() {
    _listenerJobQueued = false;
    // All removed (or disposed) since the job was queued.
    if (_listeners.isEmpty) return;
    _prepareForListeners();
    if (_version == _listenerVersion) return;
    _listenerVersion = _version;
    final listeners = _listenerSnapshot ??= _listeners.keys.toList(
      growable: false,
    );
    for (final listener in listeners) {
      // Skip one an earlier listener removed.
      if (!_listeners.containsKey(listener)) continue;
      try {
        listener();
      } catch (error, stack) {
        _reportError(error, stack, 'while notifying listeners of $_debugLabel');
      }
    }
  }

  @override
  void _dropJob() {
    _listenerJobQueued = false;
  }

  @override
  void addListener(VoidCallback listener) {
    assert(_debugTouched(this));
    final count = _listeners[listener];
    if (count != null) {
      _listeners[listener] = count + 1;
      return;
    }
    final wasObserved = _isObserved;
    final first = _listeners.isEmpty;
    _listeners[listener] = 1;
    _listenerSnapshot = null;
    if (!wasObserved) _onFirstObserver();
    if (first) {
      // A new audience: only changes from now on are news to it.
      _prepareForListeners();
      _listenerVersion = _version;
    }
  }

  @override
  void removeListener(VoidCallback listener) {
    final count = _listeners[listener];
    if (count == null) return;
    assert(_debugTouched(this));
    if (count > 1) {
      _listeners[listener] = count - 1;
      return;
    }
    _listeners.remove(listener);
    _listenerSnapshot = null;
    if (!_isObserved) _onLastObserverGone();
  }

  /// Whether anything listens to this.
  bool get hasListeners => _listeners.isNotEmpty;

  /// How many different listeners are attached.
  int get listenerCount => _listeners.length;

  /// Adds [callback] as a listener and returns a function that removes it.
  ///
  /// ```dart
  /// final stop = count.watch(() => print('Changed!'));
  /// // Later...
  /// stop();
  /// ```
  VoidCallback watch(VoidCallback callback) {
    addListener(callback);
    return () => removeListener(callback);
  }

  /// Drops every listener and dependent and leaves its [SignalScope].
  ///
  /// Computeds and effects that depend on this stop hearing about it (until
  /// a later run of theirs reads it again).
  @mustCallSuper
  void dispose() {
    final wasObserved = _isObserved;
    _listeners.clear();
    _listenerSnapshot = null;
    for (final target in _targets) {
      // A new map: the target may be part-way through its sources.
      target._sources = LinkedHashMap<ReadonlySignal<Object?>, int>.identity()
        ..addAll(target._sources)
        ..remove(this);
    }
    _targets.clear();
    if (wasObserved) _onLastObserverGone();
    _owner?._forget(this);
    _owner = null;
    assert(_debugDisposed(this));
  }
}
