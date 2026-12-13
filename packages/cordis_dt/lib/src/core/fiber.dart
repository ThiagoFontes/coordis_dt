import 'dart:async';
import 'package:meta/meta.dart';

import 'context.dart';
import 'internal.dart';
import 'lifecycle.dart';
import 'plugin.dart';
import 'registry.dart';
import 'types.dart';

/// A plugin execution instance.
///
/// A fiber owns the effects, services, listeners and nested plugins created by
/// a plugin. It is created in the `pending` state and becomes `active` once all
/// services declared in [inject] are available.
class Fiber {
  /// Creates the root fiber for [context].
  @internal
  Fiber.rootInternal(Context context)
      : parent = context,
        ctx = context,
        plugin = null,
        config = null,
        runtime = null,
        inject = <String>{},
        uid = 0,
        state = FiberState.active {
    _applied = _epoch = '0';
  }

  /// Creates a fiber for [plugin] using [runtime].
  @internal
  Fiber.pluginInternal(
    Context parent,
    Plugin plugin,
    dynamic config,
    PluginRuntime runtime,
  )   : parent = parent,
        ctx = Context.internal(
          parent,
          parent.stateInternal,
          <String, Object>{},
          <String, Object?>{},
        ),
        plugin = plugin,
        config = config,
        runtime = runtime,
        inject = plugin.inject.toSet(),
        uid = null,
        state = FiberState.pending {
    ctx.attachFiber(this);
  }

  static const String _inactive = '__inactive__';

  /// The context from which this fiber was created.
  final Context parent;

  /// The plugin context owned by this fiber.
  final Context ctx;

  /// Registry runtime backing this fiber, or `null` for the root fiber.
  final PluginRuntime? runtime;

  /// Service names required before the plugin is applied.
  final Set<String> inject;

  /// Current plugin instance. Replaced by [update] when using a factory.
  Plugin? plugin;

  /// Currently configured plugin value.
  dynamic config;

  /// Unique registration id; `null` once the fiber is disposing.
  int? uid;

  /// Current lifecycle state.
  FiberState state;

  /// Services provided by this fiber's plugin.
  final Set<ServiceBinding> provisions = <ServiceBinding>{};
  final Map<String, ServiceBinding> _store = <String, ServiceBinding>{};
  final Map<String, ServiceBinding> _committed = <String, ServiceBinding>{};
  final List<EffectRecord> _disposables = <EffectRecord>[];

  Disposer? _disposeRegistration;
  String _epoch = _inactive;
  String _applied = _inactive;
  int _revision = 0;
  bool _processing = false;
  Future<void>? _stopFuture;
  Object? _error;
  StackTrace? _errorStack;

  ContextState get _state => ctx.stateInternal;

  /// Human-readable fiber name, inherited from ancestors when unnamed.
  String get name {
    Fiber fiber = this;
    while (true) {
      final runtimeName = fiber.runtime?.name ?? fiber.plugin?.name;
      if (runtimeName != null) return runtimeName;
      final parentFiber = fiber.parent.fiber;
      if (identical(parentFiber, fiber)) return 'root';
      fiber = parentFiber;
    }
  }

  /// The error thrown while loading, if the fiber is [FiberState.failed].
  Object? get error => _error;

  /// Throws when this fiber can no longer create effects.
  void assertCanEffect() {
    if (uid == null ||
        state == FiberState.disposed ||
        state == FiberState.unloading) {
      throw const CordisError(
        CordisError.inactiveEffect,
        'cannot create effect on an inactive context',
      );
    }
  }

  void _addDisposable(Disposer disposer, [String label = 'anonymous']) {
    _disposables.add(EffectRecord(label, disposer));
  }

  /// Adds an effect owned by this fiber.
  @internal
  void addDisposableInternal(
    Disposer disposer, [
    String label = 'anonymous',
  ]) =>
      _addDisposable(disposer, label);

  /// Services this fiber depends on for the current plugin run.
  @internal
  Map<String, ServiceBinding> get committedInternal => _committed;

  /// Registers this fiber in the parent's effect scope.
  @internal
  void registerInternal() => _register();

  /// Diagnostic view of the currently registered effects.
  List<EffectMeta> getEffects() => _disposables.reversed
      .map((record) => EffectMeta(record.label))
      .toList(growable: false);

  /// Registers an effect owned by this fiber.
  ///
  /// This is a convenience alias for `ctx.effect`; labels are visible through
  /// [getEffects].
  FutureOr<Disposer> effect(
    FutureOr<Disposer> Function() execute, [
    String label = 'anonymous',
  ]) {
    return ctx.effect(execute, label);
  }

  void _register() {
    final result = parent.fiber.effect(() {
      runtime!.addFiber(this);
      uid = _state.registry.nextUid();
      _state.events.emit('internal/plugin', [this]);

      for (final name in inject) {
        _checkImpl(name);
      }
      _refresh();

      return () async {
        if (state == FiberState.disposed) return;
        _state.events.emit('internal/plugin', [this]);
        uid = null;
        runtime!.removeFiber(this);
        if (runtime!.fibers.isEmpty) {
          _state.registry.removeRuntime(runtime!);
        }
        _epoch = _inactive;
        _schedule();
        await _waitIdle();
        _committed.clear();
        _setState(FiberState.disposed);
      };
    }, 'ctx.plugin()');

    if (result is Future) {
      throw StateError('plugin registration effect must be synchronous');
    }
    _disposeRegistration = result;
  }

  /// Tears down this fiber. Safe to call multiple times.
  Future<void> dispose() async {
    if (runtime == null) {
      final fibers = <Fiber>[];
      for (final runtime in _state.registry.runtimesInternal.toList()) {
        fibers.addAll(runtime.fibers.toList());
      }
      for (final fiber in fibers.reversed.toList()) {
        await fiber.dispose();
      }
      try {
        await _disposeAll();
      } catch (error, stack) {
        _error ??= error;
        _errorStack ??= stack;
        ctx.logger.error(error, [stack]);
      }
      _setState(FiberState.disposed);
      return;
    }

    final disposer = _disposeRegistration;
    if (disposer != null) await disposer();
  }

  /// Waits until the fiber settles, then rethrows any load error.
  Future<Fiber> whenReady() async {
    await _waitIdle();
    final error = _error;
    if (error != null) {
      Error.throwWithStackTrace(error, _errorStack ?? StackTrace.current);
    }
    return this;
  }

  /// Re-applies the plugin with its current configuration.
  Future<void> restart() async {
    _revision++;
    _error = null;
    _errorStack = null;
    _refresh();
    await _waitIdle();
  }

  /// Updates the configuration and rebuilds the plugin through its factory.
  Future<void> update(dynamic newConfig) async {
    final runtime = this.runtime;
    if (runtime == null) {
      throw const CordisError(
        CordisError.rootUpdate,
        'cannot update the root fiber',
      );
    }

    _state.events.emit('internal/commit', [this, newConfig]);
    final nextPlugin = runtime.factory(newConfig);
    _state.events.emit('internal/config', [this, newConfig]);
    config = newConfig;
    plugin = nextPlugin;
    inject
      ..clear()
      ..addAll(nextPlugin.inject);
    _store.clear();
    for (final name in inject) {
      _checkImpl(name);
    }
    _revision++;
    _error = null;
    _errorStack = null;
    _refresh();
    _state.events.emit('internal/update', [this, newConfig]);
    await _waitIdle();
    final error = _error;
    if (error != null) {
      Error.throwWithStackTrace(error, _errorStack ?? StackTrace.current);
    }
  }

  /// Re-evaluates whether [name] is still available for this fiber.
  @internal
  void checkImplInternal(String name) => _checkImpl(name);

  /// Recomputes and schedules the plugin when its dependencies change.
  @internal
  void refreshInternal() => _refresh();

  void _checkImpl(String name) {
    final impl = ctx.getImplInternal(name, strict: false, enforceInject: false);
    if (impl == null) {
      _store.remove(name);
      return;
    }
    final check = impl.check;
    if (check != null) {
      try {
        if (!check()) {
          _store.remove(name);
          return;
        }
      } catch (_) {
        _store.remove(name);
        return;
      }
    }
    _store[name] = impl;
  }

  void _refresh() {
    if (uid == null) return;
    final epoch = _computeEpoch();
    if (epoch == _epoch) return;
    _epoch = epoch;
    _schedule();
  }

  String _computeEpoch() {
    if (uid == null || _error != null) return _inactive;
    var epoch = '$_revision';
    for (final name in inject) {
      final impl = _store[name];
      if (impl == null) return _inactive;
      if (!identical(impl.ctx.fiber, this) &&
          impl.ctx.fiber.state != FiberState.active) {
        return _inactive;
      }
      epoch += ':${impl.uid}';
    }
    return epoch;
  }

  void _schedule() {
    if (_processing || state == FiberState.disposed) return;
    _processing = true;
    final task = _drain();
    _stopFuture = task;
    task.whenComplete(() {
      if (identical(_stopFuture, task)) _stopFuture = null;
      _processing = false;
    });
  }

  Future<void> _drain() async {
    try {
      while (_applied != _epoch) {
        final target = _epoch;

        if (target == _inactive) {
          await _unload();
          _applied = _inactive;
          continue;
        }

        if (_applied != _inactive) {
          await _unload();
          _applied = _inactive;
          if (_epoch != target) continue;
        }

        await _reload(target);

        if (_error != null) {
          _applied = _inactive;
          continue;
        }

        if (_epoch == target) {
          _applied = target;
        } else {
          await _unload();
          _applied = _inactive;
        }
      }
    } catch (error, stack) {
      _error ??= error;
      _errorStack ??= stack;
      ctx.logger.error(error, [stack]);
      _epoch = _inactive;
      _setState(FiberState.failed);
    }
  }

  Future<void> _reload(String target) async {
    _committed
      ..clear()
      ..addAll(_store);

    for (final impl in _committed.values) {
      if (identical(impl.ctx.fiber, this)) continue;
      impl.dependents.add(this);
    }

    _setState(FiberState.loading);

    try {
      final result = plugin!.apply(ctx);
      if (result is Future) await result;

      if (_epoch != target || uid == null) return;

      _error = null;
      _errorStack = null;
      _setState(FiberState.active);
      _state.events.emit('ready', [this]);

      for (final impl in provisions.toList()) {
        if (!identical(impl.ctx.fiber, this)) continue;
        _state.notify(
          [impl.name],
          filter: (ctx, name) =>
              identical(ctx.isolateKeyInternal(name), impl.isolate),
        );
      }
    } catch (error, stack) {
      _error = error;
      _errorStack = stack;
      _epoch = _inactive;
      await _disposeAll();
      _releaseDependencies();
      _committed.clear();
      _setState(FiberState.failed);
    }
  }

  Future<void> _unload() async {
    if (_committed.isEmpty && _disposables.isEmpty) {
      if (state != FiberState.disposed) _setState(FiberState.pending);
      return;
    }

    _setState(FiberState.unloading);
    try {
      while (true) {
        final blocking =
            provisions.where((impl) => impl.dependents.isNotEmpty).toList();
        if (blocking.isEmpty) break;

        final releases = <Future<void>>[];
        for (final impl in blocking) {
          impl.release ??= Completer<void>();
          releases.add(impl.release!.future);
        }
        await Future.wait(releases);
      }

      await _disposeAll();
    } finally {
      _releaseDependencies();
      _committed.clear();
      if (state != FiberState.disposed) {
        _setState(_error == null ? FiberState.pending : FiberState.failed);
      }
    }
  }

  void _releaseDependencies() {
    for (final impl in _committed.values) {
      if (identical(impl.ctx.fiber, this)) continue;
      if (!impl.dependents.remove(this)) continue;
      if (impl.dependents.isNotEmpty) continue;
      final release = impl.release;
      impl.release = null;
      release?.complete();
    }
  }

  Future<void> _disposeAll() async {
    final snapshot =
        _disposables.reversed.map((record) => record.dispose).toList();
    _disposables.clear();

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

  Future<void> _waitIdle() async {
    while (true) {
      final task = _stopFuture;
      if (task == null) break;
      try {
        await task;
      } catch (_) {
        // The error is stored on the fiber and rethrown by whenReady().
      }
    }
  }

  void _setState(FiberState next) {
    if (state == next) return;
    if (state == FiberState.disposed) return;
    final old = state;
    state = next;
    if (old == FiberState.active && next != FiberState.active) {
      for (final impl in provisions.toList()) {
        if (!identical(impl.ctx.fiber, this)) continue;
        _state.notify(
          [impl.name],
          filter: (ctx, name) =>
              identical(ctx.isolateKeyInternal(name), impl.isolate),
        );
      }
    }
    _state.events.emit('internal/status', [this, old]);
  }
}
