library;

import 'package:flutter/foundation.dart';

import 'reactive.dart';

/// Derives computed values from a signal or a computed.
extension SignalSelectExtension<T> on ReadonlySignal<T> {
  /// A computed holding one part of this value.
  ///
  /// It only tells its dependents when that part changes (`==`, or
  /// [equals] when given), not on every change of this value.
  ///
  /// ```dart
  /// final user = Signal(User(name: 'John', age: 30));
  /// final name = user.select((u) => u.name);
  /// // Widgets and effects reading name ignore age changes.
  /// ```
  Computed<R> select<R>(
    R Function(T value) selector, {
    bool Function(R previous, R next)? equals,
    String? debugLabel,
  }) => Computed(
    () => selector(value),
    equals: equals,
    debugLabel: debugLabel ?? 'Select<$T, $R>',
  );

  /// One [select] per function in [selectors].
  List<Computed<Object?>> selectMany(
    List<Object? Function(T value)> selectors,
  ) => [for (final selector in selectors) select(selector)];
}

/// List helpers for a signal or computed holding a list.
extension ListSignalExtension<T> on ReadonlySignal<List<T>> {
  /// A computed list of the items that pass [test].
  ///
  /// It only tells its dependents when the filtered items change.
  Computed<List<T>> whereItems(
    bool Function(T item) test, {
    String? debugLabel,
  }) => Computed(
    () => value.where(test).toList(growable: false),
    equals: listEquals,
    debugLabel: debugLabel ?? 'WhereItems<$T>',
  );

  /// A computed list of [mapper] applied to every item.
  ///
  /// It only tells its dependents when the mapped items change.
  Computed<List<R>> mapItems<R>(
    R Function(T item) mapper, {
    String? debugLabel,
  }) => Computed(
    () => value.map(mapper).toList(growable: false),
    equals: listEquals,
    debugLabel: debugLabel ?? 'MapItems<$T, $R>',
  );
}

/// A computed value combining two signals.
///
/// ```dart
/// final firstName = Signal('John');
/// final lastName = Signal('Doe');
///
/// final fullName = combine2(
///   firstName,
///   lastName,
///   (first, last) => '$first $last',
/// );
/// ```
Computed<R> combine2<A, B, R>(
  ReadonlySignal<A> a,
  ReadonlySignal<B> b,
  R Function(A a, B b) combiner, {
  String? debugLabel,
}) => Computed(
  () => combiner(a.value, b.value),
  debugLabel: debugLabel ?? 'Combine2<$R>',
);

/// A computed value combining three signals.
Computed<R> combine3<A, B, C, R>(
  ReadonlySignal<A> a,
  ReadonlySignal<B> b,
  ReadonlySignal<C> c,
  R Function(A a, B b, C c) combiner, {
  String? debugLabel,
}) => Computed(
  () => combiner(a.value, b.value, c.value),
  debugLabel: debugLabel ?? 'Combine3<$R>',
);

/// A computed value combining four signals.
Computed<R> combine4<A, B, C, D, R>(
  ReadonlySignal<A> a,
  ReadonlySignal<B> b,
  ReadonlySignal<C> c,
  ReadonlySignal<D> d,
  R Function(A a, B b, C c, D d) combiner, {
  String? debugLabel,
}) => Computed(
  () => combiner(a.value, b.value, c.value, d.value),
  debugLabel: debugLabel ?? 'Combine4<$R>',
);

/// A computed list of the values of [signals], in order.
///
/// It only tells its dependents when one of the values changes.
Computed<List<T>> combineAll<T>(
  List<ReadonlySignal<T>> signals, {
  String? debugLabel,
}) => Computed(
  () => [for (final s in signals) s.value],
  equals: listEquals,
  debugLabel: debugLabel ?? 'CombineAll<$T>',
);
