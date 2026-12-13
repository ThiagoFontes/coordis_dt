import 'dart:async';

/// A statically typed handle for a service.
///
/// The service store is still keyed by [name]; [T] only exists at compile time.
/// Extensions such as `Context.service(key)` provide the ergonomic API.
class ServiceKey<T> {
  /// Creates a typed key for the service stored under [name].
  const ServiceKey(this.name);

  /// The runtime name used by the service store.
  final String name;
}

/// A statically typed handle for an event.
///
/// [T] is the event payload. Multi-argument events can use a Dart record, for
/// example `EventKey<(String, int)>('message')`.
class EventKey<T> {
  /// Creates a typed key for the event stored under [name].
  const EventKey(this.name);

  /// The runtime name used by the event bus.
  final String name;
}

/// A typed continuation for [EventKey] waterfalls.
typedef EventWaterfallNext<T> = FutureOr<T> Function([T? value]);
