import 'dart:async';
import 'package:meta/meta.dart';

import 'context.dart';

/// Creates a plugin instance for a given configuration.
///
/// Config-aware plugins are registered with `ctx.plugin(factory, config)`,
/// which lets Cordis rebuild the plugin when the configuration is updated.
typedef PluginFactory = Plugin Function(dynamic config);

/// Base contract for Cordis plugins.
///
/// A plugin may be registered either as an instance ([Context.plugin]) or
/// through a [PluginFactory] when it needs configuration.
abstract class Plugin {
  /// Human-readable plugin name, used for diagnostics.
  String? get name => null;

  /// Services that must be available before [apply] is called.
  List<String> get inject => const [];

  /// Applies the plugin to the supplied plugin context.
  ///
  /// Everything created through `ctx` (services, listeners, effects and
  /// nested plugins) is tracked by the plugin's fiber and undone when the
  /// fiber is disposed.
  FutureOr<void> apply(Context ctx);
}

/// Convenience base class for services.
///
/// A service is automatically provided under [name] and removed when its
/// owning fiber is disposed.
abstract class Service {
  /// Creates a service bound to [ctx] and registers it under [name].
  Service(this.ctx, this.name) {
    ctx.provide(name, this);
  }

  /// The context that owns this service.
  final Context ctx;

  /// The service name used in the registry.
  final String name;
}

@internal
class FunctionalPlugin extends Plugin {
  FunctionalPlugin(this._inject, this._apply, this.name);

  final List<String> _inject;
  final FutureOr<void> Function(Context ctx) _apply;

  @override
  final String? name;

  @override
  List<String> get inject => _inject;

  @override
  FutureOr<void> apply(Context ctx) => _apply(ctx);
}
