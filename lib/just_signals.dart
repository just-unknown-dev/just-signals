/// Signal-driven state management for Flutter.
///
/// just_signals provides:
/// - **Core**: `Signal`, `Computed`, `Effect`, `batch`, `transaction` and
///   `SignalScope` on one glitch-free dependency graph
/// - **Flutter widgets**: `SignalBuilder`, `SignalConsumer`,
///   `SignalSelector` and friends, rebuilding only what changed
/// - **Async**: `AsyncSignal`, `FutureSignal` and `StreamSignal`
///
/// ## Quick Start
///
/// ```dart
/// import 'package:just_signals/just_signals.dart';
///
/// // Create a signal
/// final count = Signal(0);
///
/// // Update the signal
/// count.value++;
///
/// // Use in a widget
/// SignalBuilder<int>(
///   signal: count,
///   builder: (context, value, child) => Text('Count: $value'),
/// );
/// ```
library;

// Core
export 'src/core/reactive.dart'
    hide InspectorService, debugDescribeSignalListener;
export 'src/core/selector.dart';

// Flutter widgets
export 'src/widgets/signal_builder.dart';
export 'src/widgets/signal_scope_widget.dart';
export 'src/widgets/signal_listenable.dart';

// Async support
export 'src/async/async_signal.dart';
export 'src/async/stream_signal.dart';
export 'src/async/future_signal.dart';
