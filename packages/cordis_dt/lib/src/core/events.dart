import 'dart:async';

import 'package:meta/meta.dart';

import 'context.dart';
import 'lifecycle.dart';
import 'types.dart';

@internal

/// A registered event listener.
class EventHook {
  /// Creates a hook owned by [ctx].
  EventHook(this.ctx, this.callback, this.global, this.waterfall);

  /// Context that owns the listener.
  final Context ctx;

  /// Listener implementation.
  final Function callback;

  /// Whether the listener survives across plugin reloads.
  final bool global;

  /// Whether the listener participates in waterfall dispatch.
  final bool waterfall;
}

@internal

/// Event bus shared by a context tree.
class EventsService {
  final Map<String, List<EventHook>> _hooks = <String, List<EventHook>>{};

  /// Registers an event listener and returns its disposer.
  Disposer on(
    Context owner,
    String name,
    Function callback, {
    bool prepend = false,
    bool global = false,
    bool waterfall = false,
  }) {
    final hook = EventHook(owner, callback, global, waterfall);
    final result = owner.effect(() {
      final hooks = _hooks.putIfAbsent(name, () => <EventHook>[]);
      if (prepend) {
        hooks.insert(0, hook);
      } else {
        hooks.add(hook);
      }
      return () {
        final list = _hooks[name];
        if (list == null) return;
        list.remove(hook);
        if (list.isEmpty) _hooks.remove(name);
      };
    }, 'ctx.on("$name")');

    if (!name.startsWith('internal/')) {
      for (final listener
          in _hooks['internal/listener']?.toList() ?? const <EventHook>[]) {
        _invoke(listener, <dynamic>[name, callback, prepend]);
      }
    }
    return result as Disposer;
  }

  List<EventHook> _select(String name) =>
      _hooks[name]?.toList() ?? const <EventHook>[];

  void _dispatchInternal(String mode, String name, List<dynamic> args) {
    if (name.startsWith('internal/')) return;
    for (final hook
        in _hooks['internal/dispatch']?.toList() ?? const <EventHook>[]) {
      final result = _invoke(hook, <dynamic>[mode, name, args]);
      if (result is Future) {
        _ignoreErrors(result);
      }
    }
  }

  FutureOr<dynamic> _invoke(
    EventHook hook,
    List<dynamic> args, [
    WaterfallNext? next,
  ]) {
    if (hook.waterfall) {
      return Function.apply(
        hook.callback,
        <dynamic>[args, next ?? _noopNext],
      ) as FutureOr<dynamic>;
    }
    return Function.apply(hook.callback, <dynamic>[args]) as FutureOr<dynamic>;
  }

  /// Emits [name] without waiting for listeners.
  void emit(String name, List<dynamic> args) {
    _dispatchInternal('emit', name, args);
    for (final hook in _select(name)) {
      final result = _invoke(hook, args);
      if (result is Future) {
        _ignoreErrors(result);
      }
    }
  }

  /// Emits [name] and waits for every listener.
  Future<void> parallel(String name, List<dynamic> args) async {
    _dispatchInternal('parallel', name, args);
    final errors = <Object>[];
    final futures = <Future<void>>[];
    for (final hook in _select(name)) {
      futures.add(
        Future<void>(() async {
          await _invoke(hook, args);
        }).catchError((Object error) {
          errors.add(error);
        }),
      );
    }
    await Future.wait(futures);
    if (errors.isNotEmpty) throw ParallelEventError(name, errors);
  }

  /// Emits [name] sequentially until a listener bails.
  Future<dynamic> serial(String name, List<dynamic> args) async {
    _dispatchInternal('serial', name, args);
    for (final hook in _select(name)) {
      final result = await _invoke(hook, args);
      if (_isBailed(result)) return result;
    }
    return null;
  }

  /// Emits [name] through a waterfall pipeline.
  Future<dynamic> waterfall(String name, List<dynamic> args) {
    _dispatchInternal('waterfall', name, args);
    final hooks = _select(name);

    Future<dynamic> dispatch(int index, List<dynamic> current) async {
      if (index >= hooks.length) {
        return current.length == 1 ? current.first : current;
      }
      final hook = hooks[index];

      if (!hook.waterfall) {
        return await _invoke(hook, current);
      }

      var called = false;
      final next = ([List<dynamic>? nextArgs]) async {
        if (called) {
          throw CordisError(
            CordisError.nextCalledMultipleTimes,
            'next() called multiple times',
          );
        }
        called = true;
        return await dispatch(index + 1, nextArgs ?? current);
      };

      return await (hook.callback as WaterfallCallback)(current, next);
    }

    return dispatch(0, args);
  }
}

dynamic _noopNext([List<dynamic>? args]) {}

void _ignoreErrors(Future<dynamic> result) {
  unawaited(result.then<void>((_) {}, onError: (Object _) {}));
}

bool _isBailed(Object? value) => value != null && value != false;
