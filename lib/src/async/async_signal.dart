library;

import 'package:flutter/foundation.dart';

import '../core/reactive.dart';

/// Represents the state of an async operation.
enum AsyncState {
  /// Initial state, not yet started.
  idle,

  /// Currently loading.
  loading,

  /// Successfully completed with data.
  data,

  /// Failed with an error.
  error,

  /// Loading again while keeping the data from before.
  refreshing,
}

/// A signal that runs async operations and holds their outcome.
///
/// AsyncSignal tracks loading, error and data states, replacing nested
/// FutureBuilders. Only the latest [load] counts: a slower earlier one that
/// finishes afterwards is ignored.
///
/// ```dart
/// final userSignal = AsyncSignal<User>();
///
/// // Load data
/// await userSignal.load(() => api.fetchUser(userId));
///
/// // Use in widget
/// SignalBuilder(
///   signal: userSignal,
///   builder: (_, snapshot, __) {
///     if (snapshot.isLoading) return CircularProgressIndicator();
///     if (snapshot.hasError) return Text('Error: ${snapshot.error}');
///     return Text('Hello ${snapshot.requireData.name}');
///   },
/// );
/// ```
class AsyncSignal<T> extends Signal<SignalSnapshot<T>> {
  /// Creates an idle async signal, or one holding [initialData].
  AsyncSignal({T? initialData, String? debugLabel})
    : super(
        initialData != null
            ? SignalSnapshot<T>.withData(initialData)
            : SignalSnapshot<T>.idle(),
        debugLabel: debugLabel ?? 'AsyncSignal<$T>',
      );

  /// Counts operations, so only the latest one may write its outcome.
  int _generation = 0;

  /// The current state.
  AsyncState get state => value.state;

  /// Whether loading (or refreshing).
  bool get isLoading => value.isLoading;

  /// Whether refreshing (loading while keeping the data from before).
  bool get isRefreshing => value.state == AsyncState.refreshing;

  /// Whether there is data.
  bool get hasData => value.hasData;

  /// Whether there is an error.
  bool get hasError => value.hasError;

  /// The current data (null if not loaded).
  T? get data => value.data;

  /// The current error (null if no error).
  Object? get error => value.error;

  /// Runs [loader] and stores its outcome.
  ///
  /// With [refresh] and existing data, the state becomes
  /// [AsyncState.refreshing] (data kept) instead of [AsyncState.loading].
  /// Returns the result, or null if it failed or was overtaken by a later
  /// operation, [cancel], [reset], [setData] or [setError].
  Future<T?> load(Future<T> Function() loader, {bool refresh = false}) async {
    final generation = ++_generation;
    final current = peek();
    value = refresh && current.hasData
        ? current.copyWithState(AsyncState.refreshing)
        : SignalSnapshot<T>.loading();

    try {
      final result = await loader();
      if (generation != _generation) return null;
      value = SignalSnapshot<T>.withData(result);
      return result;
    } catch (error, stackTrace) {
      if (generation != _generation) return null;
      value = SignalSnapshot<T>.withError(error, stackTrace);
      return null;
    }
  }

  /// Like [load] with `refresh: true`: keeps the data visible meanwhile.
  Future<T?> refresh(Future<T> Function() loader) {
    return load(loader, refresh: true);
  }

  /// Ignores the outcome of the operation in progress. The state is left
  /// as it is; call [reset] to go back to idle.
  void cancel() {
    _generation++;
  }

  /// Sets the data directly, overriding any operation in progress.
  void setData(T newData) {
    cancel();
    value = SignalSnapshot<T>.withData(newData);
  }

  /// Sets an error directly, overriding any operation in progress.
  void setError(Object error, [StackTrace? stackTrace]) {
    cancel();
    value = SignalSnapshot<T>.withError(error, stackTrace);
  }

  /// Goes back to idle, ignoring any operation in progress.
  void reset() {
    cancel();
    value = SignalSnapshot<T>.idle();
  }

  /// Replaces the data with `updater(data)`, if there is data.
  void updateData(T Function(T current) updater) {
    final current = peek();
    if (current.hasData) {
      value = SignalSnapshot<T>.withData(updater(current.data as T));
    }
  }

  @override
  void dispose() {
    cancel();
    super.dispose();
  }
}

/// A snapshot of an async operation's state.
///
/// Named so it does not clash with Flutter's own `AsyncSnapshot`.
@immutable
class SignalSnapshot<T> {
  const SignalSnapshot._({
    required this.state,
    this.data,
    this.hasData = false,
    this.error,
    this.stackTrace,
  });

  /// Initial idle state.
  const SignalSnapshot.idle() : this._(state: AsyncState.idle);

  /// Loading state.
  const SignalSnapshot.loading() : this._(state: AsyncState.loading);

  /// Data state.
  const SignalSnapshot.withData(T data)
    : this._(state: AsyncState.data, data: data, hasData: true);

  /// Error state.
  const SignalSnapshot.withError(Object error, [StackTrace? stackTrace])
    : this._(state: AsyncState.error, error: error, stackTrace: stackTrace);

  /// Which state the operation is in.
  final AsyncState state;

  /// The data, if [hasData].
  final T? data;

  /// Whether there is data, even if that data is null.
  final bool hasData;

  /// The error, if the operation failed.
  final Object? error;

  /// Where [error] was thrown.
  final StackTrace? stackTrace;

  /// Whether nothing has started yet.
  bool get isIdle => state == AsyncState.idle;

  /// Whether loading or refreshing.
  bool get isLoading =>
      state == AsyncState.loading || state == AsyncState.refreshing;

  /// Whether there is an error.
  bool get hasError => error != null;

  /// The data; throws a [StateError] if there is none.
  T get requireData {
    if (!hasData) {
      throw StateError('No data available');
    }
    return data as T;
  }

  /// A copy in [newState], keeping the data. The error is kept only when
  /// [newState] is [AsyncState.error].
  SignalSnapshot<T> copyWithState(AsyncState newState) {
    final keepError = newState == AsyncState.error;
    return SignalSnapshot._(
      state: newState,
      data: data,
      hasData: hasData,
      error: keepError ? error : null,
      stackTrace: keepError ? stackTrace : null,
    );
  }

  /// A copy with [mapper] applied to the data, if any.
  SignalSnapshot<R> map<R>(R Function(T data) mapper) {
    return SignalSnapshot._(
      state: state,
      data: hasData ? mapper(data as T) : null,
      hasData: hasData,
      error: error,
      stackTrace: stackTrace,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SignalSnapshot<T> &&
      other.state == state &&
      other.hasData == hasData &&
      other.data == data &&
      other.error == error;

  @override
  int get hashCode => Object.hash(state, hasData, data, error);

  @override
  String toString() => 'SignalSnapshot($state, data: $data, error: $error)';
}

/// Creates an async signal with optional initial data.
AsyncSignal<T> asyncSignal<T>({T? initialData, String? debugLabel}) =>
    AsyncSignal(initialData: initialData, debugLabel: debugLabel);
