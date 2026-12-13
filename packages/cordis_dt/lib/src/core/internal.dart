import 'dart:async';
import 'package:meta/meta.dart';

import 'context.dart';
import 'events.dart';
import 'fiber.dart';
import 'logger.dart';
import 'registry.dart';
import 'types.dart';

@internal
class ContextState {
  final Map<Object, ServiceBinding> store = <Object, ServiceBinding>{};
  final Map<String, ServiceAccessor> accessors = <String, ServiceAccessor>{};
  final Map<String, Object> defaultIsolateKeys = <String, Object>{};
  final List<GetHook> getHooks = <GetHook>[];
  final List<SetHook> setHooks = <SetHook>[];
  final EventsService events = EventsService();
  final Registry registry = Registry();
  final LoggerBackend loggerBackend = LoggerBackend();

  late Context root;
  int implCounter = 0;

  void notify(
    List<String> names, {
    bool Function(Context ctx, String name)? filter,
  }) {
    for (final runtime in registry.runtimesInternal.toList()) {
      for (final fiber in runtime.fibers.toList()) {
        var hasUpdate = false;
        for (final name in names) {
          if (!fiber.inject.contains(name)) continue;
          if (filter != null && !filter(fiber.ctx, name)) continue;
          fiber.checkImplInternal(name);
          hasUpdate = true;
        }
        if (hasUpdate) fiber.refreshInternal();
      }
    }

    for (final name in names) {
      final impl =
          root.getImplInternal(name, strict: false, enforceInject: false);
      events.emit('internal/service', [name, impl?.value]);
    }
  }
}

@internal
class ServiceAccessor {
  ServiceAccessor(this.get, this.set);

  final Object? Function(Context ctx) get;
  final bool Function(Context ctx, Object? value)? set;
}

@internal
class GetHook {
  GetHook(this.ctx, this.callback);

  final Context ctx;
  final GetInterceptor callback;
}

@internal
class SetHook {
  SetHook(this.ctx, this.callback);

  final Context ctx;
  final SetInterceptor callback;
}

@internal
class ServiceBinding {
  ServiceBinding({
    required this.uid,
    required this.name,
    required this.ctx,
    required this.value,
    required this.check,
    required this.isolate,
  });

  final int uid;
  final String name;
  final Context ctx;
  final Object? isolate;
  final bool Function()? check;
  final Set<Fiber> dependents = <Fiber>{};

  Object? value;
  Completer<void>? release;
}

@internal
class EffectRecord {
  EffectRecord(this.label, this.dispose);

  final String label;
  final Disposer dispose;
}
