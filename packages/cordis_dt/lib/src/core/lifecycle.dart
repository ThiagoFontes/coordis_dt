/// The lifecycle states of a [Fiber].
enum FiberState {
  /// The plugin is waiting for its injected services.
  pending,

  /// The plugin is being applied.
  loading,

  /// The plugin is applied and its services are available.
  active,

  /// The plugin threw while loading.
  failed,

  /// The plugin is being torn down.
  unloading,

  /// The plugin has been disposed.
  disposed,
}

/// Base class for all Cordis errors.
class CordisError implements Exception {
  /// Creates an error with a stable [code] and a readable [message].
  const CordisError(this.code, this.message);

  /// Stable machine-readable error code.
  final String code;

  /// Human-readable error description.
  final String message;

  /// An effect was created on a disposed or unloading fiber.
  static const inactiveEffect = 'INACTIVE_EFFECT';

  /// [Context.plugin] received neither a [Plugin] nor a [PluginFactory].
  static const invalidPlugin = 'INVALID_PLUGIN';

  /// A service with the same name is already registered in this isolation.
  static const serviceExists = 'SERVICE_EXISTS';

  /// The requested service is not currently available.
  static const serviceNotProvided = 'SERVICE_NOT_PROVIDED';

  /// A service value was changed by a fiber that does not own it.
  static const foreignService = 'FOREIGN_SERVICE';

  /// A plugin accessed a service without declaring it in `inject`.
  static const missingInject = 'MISSING_INJECT';

  /// A computed accessor does not expose a setter.
  static const readonlyService = 'READONLY_SERVICE';

  /// The root fiber cannot be updated because it has no plugin factory.
  static const rootUpdate = 'ROOT_UPDATE';

  /// A waterfall listener called [WaterfallNext] more than once.
  static const nextCalledMultipleTimes = 'NEXT_CALLED_MULTIPLE_TIMES';

  @override
  String toString() => 'CordisError($code): $message';
}

/// Thrown when one or more listeners fail during [Context.parallel].
class ParallelEventError implements Exception {
  /// Creates an aggregate error for [event] from listener [errors].
  ParallelEventError(this.event, this.errors);

  /// The event whose listeners failed.
  final String event;

  /// Errors thrown by individual listeners.
  final List<Object> errors;

  @override
  String toString() =>
      'ParallelEventError("$event"): ${errors.length} listener(s) failed';
}

/// Diagnostic information about a reversible effect.
class EffectMeta {
  /// Creates metadata for an effect with an optional [label] and [children].
  const EffectMeta(this.label, [this.children = const []]);

  /// Label passed to the effect registration.
  final String label;

  /// Nested effects, reserved for future hierarchical diagnostics.
  final List<EffectMeta> children;

  @override
  String toString() =>
      children.isEmpty ? label : '$label(${children.join(', ')})';
}
