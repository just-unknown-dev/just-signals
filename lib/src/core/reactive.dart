/// The reactive core: signals, computed values, effects, batches and scopes.
///
/// They all share one dependency graph, so they live in one library (split
/// into parts) and reach each other's private bookkeeping.
///
/// How a change travels:
///
/// 1. Writing a [Signal] bumps its version and tells its dependents at once.
///    A [Computed] only marks itself stale (and passes that on); an [Effect]
///    and any listener are queued.
/// 2. When the outermost write or [batch] finishes, the queue runs: listeners
///    are called and effects re-run, untracked.
/// 3. Reading a stale [Computed] checks its sources' versions first and only
///    recomputes when one really changed. When the new value equals the old
///    one, its own version stays put, so nothing downstream reacts.
library;

import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';

import '../devtools/inspector_wire.dart';

part 'batch.dart';
part 'computed.dart';
part 'effect.dart';
part 'graph.dart';
part 'inspector.dart';
part 'inspector_service.dart';
part 'readonly_signal.dart';
part 'scope.dart';
part 'signal.dart';
