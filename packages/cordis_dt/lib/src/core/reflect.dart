import 'dart:async';

import 'package:meta/meta.dart';

import 'context.dart';
import 'types.dart';

/// Low-level, explicit replacement for Cordis' reflection proxy.
class ReflectService {
  /// Creates a reflection view bound to [ctx].
  @internal
  ReflectService.internal(this._ctx);

  final Context _ctx;

  /// Reads a service value by name.
  Object? get(String name, {bool strict = true}) =>
      _ctx.get(name, strict: strict);

  /// Reads and casts a service value by name.
  T? getTyped<T>(String name, {bool strict = true}) =>
      _ctx.get<T>(name, strict: strict);

  /// Whether a service is declared under [name].
  bool has(String name) => _ctx.has(name);

  /// Writes a service owned by the current fiber. Returns `true` on success.
  bool set(String name, Object? value) => _ctx.set(name, value);

  /// Provides a service from the current fiber.
  FutureOr<Disposer> provide(
    String name, [
    Object? value,
    bool Function()? check,
  ]) =>
      _ctx.provide(name, value, check);

  /// Registers a computed property.
  void accessor(
    String name, {
    required Object? Function(Context ctx) get,
    bool Function(Context ctx, Object? value)? set,
  }) {
    _ctx.accessor(name, get: get, set: set);
  }

  /// Declared service and accessor names visible from this context.
  List<String> get props {
    final names = <String>{
      ..._ctx.stateInternal.store.values.map((impl) => impl.name),
      ..._ctx.stateInternal.accessors.keys,
    };
    return names.toList();
  }

  /// In Dart values are already strongly typed; this is an identity helper.
  T trace<T>(T value) => value;
}
