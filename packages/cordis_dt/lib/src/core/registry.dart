import 'package:meta/meta.dart';

import 'fiber.dart';
import 'plugin.dart';

/// Runtime information for a plugin known to the [Registry].
class PluginRuntime {
  PluginRuntime._(this.key, this.factory, this.name);

  /// The instance or factory used as the registry key.
  final Object key;

  /// Factory used to rebuild the plugin on [Fiber.update].
  final PluginFactory factory;

  /// Optional plugin name, used by diagnostics and [Fiber.name].
  final String? name;
  final List<Fiber> _fibers = <Fiber>[];

  /// All fibers currently registered for this plugin.
  List<Fiber> get fibers => List<Fiber>.unmodifiable(_fibers);

  /// Number of active registrations of this plugin.
  int get size => _fibers.length;

  /// Whether this plugin currently has at least one fiber.
  bool get isActive => _fibers.isNotEmpty;

  /// Registers [fiber] under this runtime.
  @internal
  void addFiber(Fiber fiber) => _fibers.add(fiber);

  /// Removes [fiber] from this runtime.
  @internal
  void removeFiber(Fiber fiber) => _fibers.remove(fiber);
}

/// The plugin registry.
///
/// Unlike the JavaScript Cordis registry, plugins are keyed by the exact
/// object (or factory) passed to [Context.plugin].
class Registry {
  final Map<Object, PluginRuntime> _runtimes = <Object, PluginRuntime>{};
  int _counter = 0;

  /// Monotonic counter used to assign [Fiber.uid] values.
  int get counter => _counter;

  /// Number of distinct registered plugin keys.
  int get size => _runtimes.length;

  /// Registered plugin keys.
  Iterable<Object> get keys => _runtimes.keys;

  /// Registered runtimes.
  Iterable<PluginRuntime> get values => _runtimes.values;

  /// Registered key/runtime pairs.
  Iterable<MapEntry<Object, PluginRuntime>> get entries => _runtimes.entries;

  /// Returns the runtime for [pluginOrFactory], if registered.
  PluginRuntime? get(Object pluginOrFactory) => _runtimes[pluginOrFactory];

  /// Whether [pluginOrFactory] is registered.
  bool has(Object pluginOrFactory) => _runtimes.containsKey(pluginOrFactory);

  /// Returns the runtime for [key], creating it when needed.
  @internal
  PluginRuntime obtainRuntime(
          Object key, PluginFactory factory, String? name) =>
      _runtimes.putIfAbsent(key, () => PluginRuntime._(key, factory, name));

  /// All registered runtimes, used by the lifecycle internals.
  @internal
  Iterable<PluginRuntime> get runtimesInternal => _runtimes.values;

  /// Removes [runtime] when it no longer owns any fiber.
  @internal
  void removeRuntime(PluginRuntime runtime) {
    if (identical(_runtimes[runtime.key], runtime)) {
      _runtimes.remove(runtime.key);
    }
  }

  /// Allocates a monotonic fiber id.
  @internal
  int nextUid() => ++_counter;

  /// Disposes every fiber registered for [pluginOrFactory].
  Future<void> delete(Object pluginOrFactory) async {
    final runtime = _runtimes.remove(pluginOrFactory);
    if (runtime == null) return;
    for (final fiber in runtime._fibers.toList().reversed) {
      await fiber.dispose();
    }
  }
}
