import 'dart:async';
import 'package:meta/meta.dart';

import 'fiber.dart';
import 'internal.dart';
import 'keys.dart';
import 'lifecycle.dart';
import 'logger.dart';
import 'plugin.dart';
import 'reflect.dart';
import 'registry.dart';
import 'types.dart';

/// Resolves the default service value for a get interceptor.
typedef GetNext = Object? Function();

/// Synchronously intercepts service lookups.
///
/// The callback can return its own value, or call [next] to continue the
/// pipeline. This is the Dart equivalent of Cordis' `internal/get` waterfall.
typedef GetInterceptor = Object? Function(
  Context ctx,
  String name,
  GetNext next,
);

/// Performs the default service write for a set interceptor.
typedef SetNext = bool Function();

/// Synchronously intercepts service writes.
///
/// Return `false` to veto the write, `true` to accept it without calling
/// [next], or call [next] to run the default ownership checks and assignment.
/// This is the Dart equivalent of Cordis' `internal/set` waterfall.
typedef SetInterceptor = bool Function(
  Context ctx,
  String name,
  Object? value,
  SetNext next,
);

/// The dependency container, service locator, event bus and plugin registry.
///
/// Each plugin runs in its own child [Context], backed by a [Fiber]. Contexts
/// share the root service store and event bus, while [isolate] can create a
/// scoped view with its own instance of a service.
class Context {
  /// Creates a context backed by [state].
  @internal
  Context.internal(
    this._parent,
    this._state,
    this._isolateOverride,
    this._interceptOverride,
  ) {
    _root = _parent?._root ?? this;
    baseUrl = _parent?.baseUrl;
  }

  /// Creates a new root context and its root [Fiber].
  factory Context() {
    final state = ContextState();
    final root = Context.internal(
      null,
      state,
      <String, Object>{},
      <String, Object?>{},
    );
    state.root = root;
    root._fiber = Fiber.rootInternal(root);
    return root;
  }

  final Context? _parent;
  final ContextState _state;
  final Map<String, Object> _isolateOverride;
  final Map<String, Object?> _interceptOverride;

  late final Context _root;
  late final Fiber _fiber;
  LoggerService? _logger;
  ReflectService? _reflect;

  /// Optional base path/URL inherited by child contexts.
  String? baseUrl;

  /// The fiber that owns this context.
  Fiber get fiber => _fiber;

  /// Internal state shared by the core implementation.
  @internal
  ContextState get stateInternal => _state;

  /// Internal lookup used by the event/service notification pipeline.
  @internal
  ServiceBinding? getImplInternal(
    String name, {
    bool strict = true,
    bool enforceInject = true,
  }) =>
      _getImpl(name, strict: strict, enforceInject: enforceInject);

  /// Internal isolate-key resolution used by dependency notifications.
  @internal
  Object isolateKeyInternal(String name) => _isolateKey(name);

  /// Attaches [fiber] as the owner of this context.
  @internal
  void attachFiber(Fiber fiber) => _fiber = fiber;

  /// The root context of this context tree.
  Context get root => _root;

  /// Whether this is the root context.
  bool get isRoot => _parent == null;

  /// The current lifecycle state of the owning fiber.
  FiberState get state => _fiber.state;

  /// The logger view bound to this context.
  LoggerService get logger => _logger ??= LoggerService.internal(this);

  /// Low-level service-store access, mirroring `ctx.reflect` in Cordis.
  ReflectService get reflect => _reflect ??= ReflectService.internal(this);

  /// The plugin registry.
  Registry get registry => _state.registry;

  /// Creates a child context. Child contexts share the service store and event
  /// bus with their parent, but effects and plugins are owned by the child.
  Context extend() {
    final child = Context.internal(
      this,
      _state,
      <String, Object>{},
      <String, Object?>{},
    );
    child._fiber = _fiber;
    return child;
  }

  /// Creates an isolated child context in which [name] resolves to a fresh
  /// service slot. Services provided through this context do not leak into
  /// the parent context.
  Context isolate(String name, [Object? label]) {
    final child = Context.internal(
      this,
      _state,
      <String, Object>{},
      <String, Object?>{},
    );
    child._isolateOverride[name] = label ?? Object();
    child._fiber = _fiber;
    return child;
  }

  /// Creates a child context carrying an intercepted configuration layer.
  ///
  /// Multiple [intercept] calls build a root-to-leaf chain. Read it back with
  /// [interceptOf] or [intercepts].
  Context intercept(String name, Object? config) {
    final child = Context.internal(
      this,
      _state,
      <String, Object>{},
      <String, Object?>{},
    );
    child._interceptOverride[name] = config;
    child._fiber = _fiber;
    return child;
  }

  /// All intercepted configurations for [name], ordered root to leaf.
  List<T> intercepts<T>(String name) {
    final chain = <Context>[];
    for (Context? ctx = this; ctx != null; ctx = ctx._parent) {
      chain.add(ctx);
    }
    final result = <T>[];
    for (final ctx in chain.reversed) {
      if (!ctx._interceptOverride.containsKey(name)) continue;
      result.add(ctx._interceptOverride[name] as T);
    }
    return result;
  }

  /// The closest intercepted configuration for [name], if any.
  T? interceptOf<T>(String name) {
    final values = intercepts<T>(name);
    return values.isEmpty ? null : values.last;
  }

  /// Merges every intercepted configuration for [name] from root to leaf.
  T? interceptMerged<T>(String name, T Function(List<T> values) merge) {
    final values = intercepts<T>(name);
    return values.isEmpty ? null : merge(values);
  }

  /// Registers a reversible effect.
  ///
  /// The function returned by [execute] is invoked (in reverse order) when the
  /// owning fiber is disposed, or when the returned disposer is called.
  FutureOr<Disposer> effect(
    FutureOr<Disposer> Function() execute, [
    String label = 'anonymous',
  ]) {
    _fiber.assertCanEffect();

    final disposers = <Disposer>[];
    var disposed = false;

    Future<void> dispose() async {
      if (disposed) return;
      disposed = true;
      final snapshot = disposers.reversed.toList();
      disposers.clear();
      Object? firstError;
      StackTrace? firstStack;
      for (final disposer in snapshot) {
        try {
          await disposer();
        } catch (error, stack) {
          firstError ??= error;
          firstStack ??= stack;
        }
      }
      if (firstError != null) {
        Error.throwWithStackTrace(firstError, firstStack ?? StackTrace.current);
      }
    }

    final result = execute();
    if (result is Future) {
      final task = (result as Future<Disposer>).then((disposer) {
        disposers.add(disposer);
        return dispose;
      });
      _fiber.addDisposableInternal(() => task.then((d) => d()), label);
      final completer = Completer<Disposer>();
      task.then(completer.complete, onError: completer.completeError);
      return completer.future;
    }

    disposers.add(result);
    _fiber.addDisposableInternal(dispose, label);
    return dispose;
  }

  /// Registers a teardown hook on the current fiber.
  void onDispose(FutureOr<void> Function() hook) {
    effect(() => () => hook(), 'ctx.onDispose()');
  }

  /// Looks up a service.
  ///
  /// When [strict] is true the service is only visible if its providing fiber
  /// is active (self-provided services are always visible to their owner).
  /// Inside a plugin, accessing a service that was not declared in `inject`
  /// throws a [CordisError].
  ///
  /// Registered [onGet] interceptors run before the default lookup.
  T? get<T>(String name, {bool strict = true}) {
    final accessor = _state.accessors[name];
    if (accessor != null) return accessor.get(this) as T?;

    final hooks = _state.getHooks.toList();
    Object? dispatch(int index) {
      if (index >= hooks.length) {
        return _getImpl(name, strict: strict)?.value;
      }
      final hook = hooks[index];
      var called = false;
      Object? next() {
        if (called) {
          throw const CordisError(
            CordisError.nextCalledMultipleTimes,
            'next() called multiple times',
          );
        }
        called = true;
        return dispatch(index + 1);
      }

      return hook.callback(this, name, next);
    }

    return dispatch(0) as T?;
  }

  /// Registers a synchronous service-lookup interceptor.
  ///
  /// Interceptors run in registration order (or first when [prepend] is true)
  /// and are automatically removed when this context's fiber is disposed.
  Disposer onGet(GetInterceptor interceptor, {bool prepend = false}) {
    final result = effect(() {
      final hook = GetHook(this, interceptor);
      if (prepend) {
        _state.getHooks.insert(0, hook);
      } else {
        _state.getHooks.add(hook);
      }
      return () => _state.getHooks.remove(hook);
    }, 'ctx.onGet()');
    return result as Disposer;
  }

  /// Registers a synchronous service-write interceptor.
  ///
  /// Interceptors run in registration order (or first when [prepend] is true)
  /// and are automatically removed when this context's fiber is disposed.
  Disposer onSet(SetInterceptor interceptor, {bool prepend = false}) {
    final result = effect(() {
      final hook = SetHook(this, interceptor);
      if (prepend) {
        _state.setHooks.insert(0, hook);
      } else {
        _state.setHooks.add(hook);
      }
      return () => _state.setHooks.remove(hook);
    }, 'ctx.onSet()');
    return result as Disposer;
  }

  /// Like [get], but throws when the service is unavailable.
  T require<T>(String name, {bool strict = true}) {
    final value = get<T>(name, strict: strict);
    if (value == null) {
      throw CordisError(
        CordisError.serviceNotProvided,
        'service "$name" is not available',
      );
    }
    return value;
  }

  /// Whether a service is currently declared for [name].
  bool has(String name) {
    try {
      return _getImpl(name, strict: false, enforceInject: false) != null;
    } catch (_) {
      return false;
    }
  }

  /// Updates the value of a service provided by the current fiber.
  ///
  /// Registered [onSet] interceptors run before the default ownership checks.
  /// Returns whether the write was accepted.
  bool set(String name, Object? value) {
    final accessor = _state.accessors[name];
    if (accessor != null) {
      final setter = accessor.set;
      if (setter == null) {
        throw CordisError(
          CordisError.readonlyService,
          'service "$name" is read-only',
        );
      }
      return setter(this, value);
    }

    final hooks = _state.setHooks.toList();
    bool dispatch(int index) {
      if (index >= hooks.length) {
        final impl = _getImpl(name, strict: false);
        if (impl == null) {
          throw CordisError(
            CordisError.serviceNotProvided,
            'cannot set service "$name" without provide',
          );
        }
        if (!identical(impl.ctx._fiber, _fiber)) {
          throw CordisError(
            CordisError.foreignService,
            'cannot set service "$name" from another fiber',
          );
        }
        impl.value = value;
        return true;
      }
      final hook = hooks[index];
      var called = false;
      bool next() {
        if (called) {
          throw const CordisError(
            CordisError.nextCalledMultipleTimes,
            'next() called multiple times',
          );
        }
        called = true;
        return dispatch(index + 1);
      }

      return hook.callback(this, name, value, next);
    }

    return dispatch(0);
  }

  /// Provides a service. The optional [check] predicate can declare the
  /// service as temporarily unavailable, which makes injected fibers unload.
  FutureOr<Disposer> provide(
    String name, [
    Object? value,
    bool Function()? check,
  ]) {
    return effect(() {
      final key = _isolateKey(name);
      final existing = _state.store[key];
      if (existing != null) {
        throw CordisError(
          CordisError.serviceExists,
          'service "$name" has already been registered at '
          '<${existing.ctx._fiber.name}>',
        );
      }

      final impl = ServiceBinding(
        uid: ++_state.implCounter,
        name: name,
        ctx: this,
        value: value,
        check: check,
        isolate: key,
      );
      _state.store[key] = impl;
      _fiber.provisions.add(impl);
      _state.notify(
        [name],
        filter: (ctx, n) => identical(ctx._isolateKey(n), key),
      );

      return () async {
        if (identical(_state.store[impl.isolate], impl)) {
          _state.store.remove(impl.isolate);
        }
        _state.notify(
          [name],
          filter: (ctx, n) => identical(ctx._isolateKey(n), impl.isolate),
        );

        if (impl.dependents.isNotEmpty) {
          impl.release ??= Completer<void>();
          await impl.release!.future;
        }
        _fiber.provisions.remove(impl);
      };
    }, 'ctx.provide("$name")');
  }

  /// Registers a computed property backed by a getter and an optional setter.
  void accessor(
    String name, {
    required Object? Function(Context ctx) get,
    bool Function(Context ctx, Object? value)? set,
  }) {
    effect(() {
      _state.accessors[name] = ServiceAccessor(get, set);
      return () {
        final current = _state.accessors[name];
        if (current != null && identical(current.get, get)) {
          _state.accessors.remove(name);
        }
      };
    }, 'ctx.accessor("$name")');
  }

  /// Registers and immediately starts a plugin.
  ///
  /// [pluginOrFactory] may be a [Plugin] instance, or a [PluginFactory] when a
  /// configuration is supplied. The returned [Fiber] can be awaited with
  /// [Fiber.whenReady] and torn down with [Fiber.dispose].
  Fiber plugin(Object pluginOrFactory, [dynamic config]) {
    _fiber.assertCanEffect();

    late final Plugin plugin;
    late final PluginFactory factory;
    late final Object key;
    String? name;

    if (pluginOrFactory is Plugin) {
      if (config != null) {
        throw ArgumentError(
          'Config is only supported when registering a PluginFactory',
        );
      }
      plugin = pluginOrFactory;
      factory = (_) => pluginOrFactory;
      key = pluginOrFactory;
      name = plugin.name;
    } else if (pluginOrFactory is PluginFactory) {
      factory = pluginOrFactory;
      plugin = factory(config);
      key = pluginOrFactory;
      name = plugin.name;
    } else {
      throw CordisError(
        CordisError.invalidPlugin,
        'invalid plugin, expected a Plugin or PluginFactory, received '
        '${pluginOrFactory.runtimeType}',
      );
    }

    final runtime = _state.registry.obtainRuntime(key, factory, name);
    final child = Fiber.pluginInternal(this, plugin, config, runtime);
    _state.events.emit('internal/config', [child, config]);
    child.registerInternal();
    return child;
  }

  /// Registers a plugin that waits for [deps] before running [callback].
  Fiber inject(
    List<String> deps,
    FutureOr<void> Function(Context ctx) callback, {
    String? name,
  }) {
    return plugin(FunctionalPlugin(deps, callback, name));
  }

  /// Registers an event listener. Returns an idempotent disposer.
  Disposer on(
    String event,
    EventCallback callback, {
    bool prepend = false,
    bool global = false,
  }) {
    return _state.events.on(
      this,
      event,
      callback,
      prepend: prepend,
      global: global,
    );
  }

  /// Registers a listener that can continue a waterfall pipeline.
  Disposer onWaterfall(
    String event,
    WaterfallCallback callback, {
    bool prepend = false,
    bool global = false,
  }) {
    return _state.events.on(
      this,
      event,
      callback,
      prepend: prepend,
      global: global,
      waterfall: true,
    );
  }

  /// Registers a one-shot event listener.
  Disposer once(
    String event,
    EventCallback callback, {
    bool prepend = false,
    bool global = false,
  }) {
    late final Disposer dispose;
    dispose = on(
      event,
      (args) {
        dispose();
        return callback(args);
      },
      prepend: prepend,
      global: global,
    );
    return dispose;
  }

  /// Registers a one-shot waterfall listener.
  Disposer onceWaterfall(
    String event,
    WaterfallCallback callback, {
    bool prepend = false,
    bool global = false,
  }) {
    late final Disposer dispose;
    dispose = onWaterfall(
      event,
      (args, next) {
        dispose();
        return callback(args, next);
      },
      prepend: prepend,
      global: global,
    );
    return dispose;
  }

  /// Synchronously invokes every listener. Returned futures are not awaited.
  void emit(String event, [List<dynamic> args = const []]) {
    _state.events.emit(event, args);
  }

  /// Invokes every listener concurrently and awaits all of them.
  Future<void> parallel(String event, [List<dynamic> args = const []]) {
    return _state.events.parallel(event, args);
  }

  /// Invokes listeners in order and returns the first non-null, non-false
  /// result.
  Future<dynamic> bail(String event, [List<dynamic> args = const []]) {
    return _state.events.serial(event, args);
  }

  /// Invokes listeners in order, awaiting each one, and returns the first
  /// non-null, non-false result.
  Future<dynamic> serial(String event, [List<dynamic> args = const []]) {
    return _state.events.serial(event, args);
  }

  /// Invokes listeners as a middleware pipeline. Each listener receives the
  /// current argument list and a `next` function.
  Future<dynamic> waterfall(String event, [List<dynamic> args = const []]) {
    return _state.events.waterfall(event, args);
  }

  /// Disposes this context's fiber.
  ///
  /// On the root context this disposes every registered plugin first, then the
  /// root effects.
  Future<void> dispose() => _fiber.dispose();

  Object _isolateKey(String name) {
    for (Context? ctx = this; ctx != null; ctx = ctx._parent) {
      final key = ctx._isolateOverride[name];
      if (key != null) return key;
    }
    return _state.defaultIsolateKeys.putIfAbsent(name, () => Object());
  }

  ServiceBinding? _getImpl(
    String name, {
    bool strict = true,
    bool enforceInject = true,
  }) {
    final impl = _state.store[_isolateKey(name)];
    if (impl == null) return null;
    if (strict &&
        !identical(impl.ctx._fiber, _fiber) &&
        impl.ctx._fiber.state != FiberState.active) {
      return null;
    }
    if (enforceInject && _fiber.runtime != null) {
      final owns = identical(impl.ctx._fiber, _fiber);
      final injected = _fiber.inject.contains(name) ||
          _fiber.committedInternal.containsKey(name);
      if (!owns && !injected) {
        throw CordisError(
          CordisError.missingInject,
          'cannot get service "$name" without inject',
        );
      }
    }
    return impl;
  }
}

/// Typed service access without code generation.
extension TypedServiceContext on Context {
  /// Looks up a typed service.
  T? service<T>(ServiceKey<T> key, {bool strict = true}) =>
      get<T>(key.name, strict: strict);

  /// Looks up a typed service or throws when it is unavailable.
  T requireService<T>(ServiceKey<T> key, {bool strict = true}) =>
      require<T>(key.name, strict: strict);

  /// Provides a typed service.
  FutureOr<Disposer> provideService<T>(
    ServiceKey<T> key,
    T value, {
    bool Function()? check,
  }) =>
      provide(key.name, value, check);

  /// Whether the typed service is declared.
  bool hasService<T>(ServiceKey<T> key) => has(key.name);
}

/// Typed event helpers without code generation.
extension TypedEventContext on Context {
  /// Registers a listener for a typed event.
  Disposer onEvent<T>(
    EventKey<T> key,
    FutureOr<void> Function(T value) callback, {
    bool prepend = false,
  }) {
    return on(key.name, (args) => callback(args[0] as T), prepend: prepend);
  }

  /// Registers a one-shot listener for a typed event.
  Disposer onceEvent<T>(
    EventKey<T> key,
    FutureOr<void> Function(T value) callback, {
    bool prepend = false,
  }) {
    return once(key.name, (args) => callback(args[0] as T), prepend: prepend);
  }

  /// Registers a typed waterfall listener.
  ///
  /// The listener receives the current value and should return `next(...)` (or
  /// call it) to continue the pipeline. Not calling `next` short-circuits it.
  Disposer onWaterfallEvent<T>(
    EventKey<T> key,
    FutureOr<T> Function(T value, EventWaterfallNext<T> next) callback, {
    bool prepend = false,
  }) {
    return onWaterfall(
      key.name,
      (args, next) async {
        final current = args[0] as T;
        final typedNext =
            ([T? value]) async => await next(<dynamic>[value ?? current]) as T;
        return await callback(current, typedNext);
      },
      prepend: prepend,
    );
  }

  /// Synchronously emits a typed event.
  void emitEvent<T>(EventKey<T> key, T value) =>
      emit(key.name, <dynamic>[value]);

  /// Dispatches a typed event to all listeners concurrently.
  Future<void> parallelEvent<T>(EventKey<T> key, T value) =>
      parallel(key.name, <dynamic>[value]);

  /// Returns the first non-null listener result for a typed event.
  Future<T?> bailEvent<T>(EventKey<T> key, T value) async =>
      await bail(key.name, <dynamic>[value]) as T?;

  /// Runs typed listeners in order and returns the first non-null result.
  Future<T?> serialEvent<T>(EventKey<T> key, T value) async =>
      await serial(key.name, <dynamic>[value]) as T?;

  /// Runs a typed waterfall and returns its final value.
  Future<T> waterfallEvent<T>(EventKey<T> key, T value) async =>
      await waterfall(key.name, <dynamic>[value]) as T;
}
