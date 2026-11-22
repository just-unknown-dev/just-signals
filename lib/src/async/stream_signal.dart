library;

import 'dart:async';

import '../core/reactive.dart';
import 'async_signal.dart';

/// A signal that follows a Stream.
///
/// StreamSignal subscribes on creation, holds the latest event (or error)
/// and cancels the subscription when disposed. When the stream ends, the
/// last value stays.
///
/// ```dart
/// final messages = StreamSignal<Message>(messageStream);
///
/// SignalBuilder(
///   signal: messages,
///   builder: (_, snapshot, __) {
///     if (!snapshot.hasData) return Text('No messages');
///     return Text(snapshot.requireData.content);
///   },
/// );
/// ```
class StreamSignal<T> extends Signal<SignalSnapshot<T>> {
  /// Creates a stream signal.
  ///
  /// If [initialValue] is given (and not null), the signal starts with that
  /// data; otherwise it starts loading.
  StreamSignal(Stream<T> stream, {T? initialValue, String? debugLabel})
    : super(
        initialValue != null
            ? SignalSnapshot<T>.withData(initialValue)
            : SignalSnapshot<T>.loading(),
        debugLabel: debugLabel ?? 'StreamSignal<$T>',
      ) {
    _subscribe(stream);
  }

  StreamSubscription<T>? _subscription;

  /// Whether the signal is still subscribed (the stream has not ended and
  /// the signal has not been disposed).
  bool get isActive => _subscription != null;

  /// The current data value.
  T? get data => value.data;

  /// Whether has data.
  bool get hasData => value.hasData;

  /// Whether has error.
  bool get hasError => value.hasError;

  /// The current error.
  Object? get error => value.error;

  void _subscribe(Stream<T> stream) {
    late final StreamSubscription<T> subscription;
    subscription = stream.listen(
      (data) {
        value = SignalSnapshot<T>.withData(data);
      },
      onError: (Object error, StackTrace stackTrace) {
        value = SignalSnapshot<T>.withError(error, stackTrace);
      },
      onDone: () {
        // Keep the last value; just note that nothing more is coming.
        if (identical(_subscription, subscription)) _subscription = null;
      },
    );
    _subscription = subscription;
  }

  /// Unsubscribes from the current stream and follows [newStream] instead.
  void switchStream(Stream<T> newStream) {
    _subscription?.cancel();
    _subscription = null;
    value = SignalSnapshot<T>.loading();
    _subscribe(newStream);
  }

  /// Pauses the stream subscription.
  void pause() {
    _subscription?.pause();
  }

  /// Resumes the stream subscription.
  void resume() {
    _subscription?.resume();
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _subscription = null;
    super.dispose();
  }
}

/// A signal fed through its own broadcast [StreamController].
///
/// Useful when you want to create a stream signal that you control.
class StreamControllerSignal<T> extends Signal<SignalSnapshot<T>> {
  /// Creates an idle signal, or one holding [initialValue].
  StreamControllerSignal({
    T? initialValue,
    bool sync = false,
    String? debugLabel,
  }) : _controller = StreamController<T>.broadcast(sync: sync),
       super(
         initialValue != null
             ? SignalSnapshot<T>.withData(initialValue)
             : SignalSnapshot<T>.idle(),
         debugLabel: debugLabel ?? 'StreamControllerSignal<$T>',
       ) {
    _subscription = _controller.stream.listen(
      (data) => value = SignalSnapshot<T>.withData(data),
      onError: (Object error, StackTrace st) =>
          value = SignalSnapshot<T>.withError(error, st),
    );
  }

  final StreamController<T> _controller;
  late final StreamSubscription<T> _subscription;

  /// The underlying stream.
  Stream<T> get stream => _controller.stream;

  /// Adds a value to the stream.
  void add(T data) {
    _controller.add(data);
  }

  /// Adds an error to the stream.
  void addError(Object error, [StackTrace? stackTrace]) {
    _controller.addError(error, stackTrace);
  }

  /// The current data value.
  T? get data => value.data;

  /// Whether has data.
  bool get hasData => value.hasData;

  @override
  void dispose() {
    _subscription.cancel();
    _controller.close();
    super.dispose();
  }
}

/// Creates a stream signal from a stream.
StreamSignal<T> streamSignal<T>(
  Stream<T> stream, {
  T? initialValue,
  String? debugLabel,
}) => StreamSignal(stream, initialValue: initialValue, debugLabel: debugLabel);
