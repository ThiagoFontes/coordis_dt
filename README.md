# cordis_dt

An idiomatic Dart adaptation of the core of
[Cordis](https://github.com/cordiverse/cordis), focused on scoped services,
plugins with managed lifecycles and reversible effects — **without code
generation**.

> **Independent adaptation, not affiliated with the official Cordis project.**
> Cordis is MIT, Copyright (c) 2021-present Shigma. See [License](#license).

This is an idiomatic adaptation, not a line-by-line translation. Where Cordis
uses `Proxy`, reflection and variadics, `cordis_dt` uses explicit types,
`ServiceKey<T>`, `EventKey<T>` and extension methods.

## A Cordis-like model for Dart

`cordis_dt` recreates the **architecture and semantics** of Cordis in Dart:

- `Context` + `Fiber`, with the same lifecycle states;
- scoped services, `inject` and reverse-order effect teardown;
- plugins with `provide`/`require`, isolation and dependencies;
- events with `emit`, `parallel`, `serial`, `bail` and `waterfall`;
- registry, logger, intercepted configuration and internal hooks.

It is not an API-for-API replica of the JavaScript package. Cordis relies on
features that static Dart does not offer directly — `Proxy` for
`ctx.service`, reflection for `mixin`, dynamic imports and runtime module
swapping. In those areas `cordis_dt` chooses explicit, compile-time-verifiable
equivalents.

The goal is an **idiomatic Cordis for Dart**, not a transpiler of Cordis/JS.
Concepts, lifecycle and the plugin model are the same; the API surface is
designed for Dart, without codegen.

## Features

- `Context` as a service container, event bus and plugin registry
- `Fiber` with `pending`, `loading`, `active`, `failed`, `unloading` and
  `disposed` states
- Declarative injection via `inject`; a plugin only loads when its dependencies
  are active
- `provide` / `get` / `require` / `set` / `has`, with `inject` enforcement
- Per-context service isolation (`ctx.isolate`)
- `effect` and `onDispose` with reverse-order (LIFO) and asynchronous teardown
- Providers wait for dependent fibers before releasing a service
- Nested plugins, factories, `update`, `restart`, `whenReady` and `dispose`
- Events: `emit`, `parallel`, `serial`, `bail`, `once` and `waterfall`
- Typed events with `EventKey<T>`
- `LoggerService` with levels, buffer and exporters
- Explicit `Registry` and `ReflectService`
- Layered `intercept` configuration
- Configuration validation via `Config<T>` / `parseConfig`, without codegen
- Effect metadata via `fiber.getEffects()`
- Internal lifecycle and dispatch events
- Synchronous service interceptors: `onGet` / `onSet`
- Companion packages: timer, group, loader, HMR, include and console logger

## Installation

The packages are published together at **0.9.1**:

```yaml
dependencies:
  cordis_dt: ^0.9.1
  cordis_dt_timer: ^0.9.1
  cordis_dt_group: ^0.9.1
  cordis_dt_loader: ^0.9.1
  cordis_dt_hmr: ^0.9.1
  cordis_dt_include: ^0.9.1
  cordis_dt_logger_console: ^0.9.1
```

Add only the packages you need:

```dart
import 'package:cordis_dt/cordis_dt.dart'; // core
import 'package:cordis_dt_timer/cordis_dt_timer.dart';
import 'package:cordis_dt_group/cordis_dt_group.dart';
import 'package:cordis_dt_loader/cordis_dt_loader.dart';
import 'package:cordis_dt_hmr/cordis_dt_hmr.dart';
import 'package:cordis_dt_include/cordis_dt_include.dart';
import 'package:cordis_dt_logger_console/cordis_dt_logger_console.dart';
```

Inside the monorepo, use `dependency_overrides` with `path:` while developing.

## Create a new project

The `create_cordis_dt` package generates an application with loader, include,
HMR, console logger and example plugins:

```bash
dart pub global activate create_cordis_dt
create_cordis_dt my_app
cd my_app
dart pub get
dart run
```

Names such as `my app` or `my-app` are normalized to `my_app`. See the
[create_cordis_dt README](https://pub.dev/packages/create_cordis_dt).

## Quick start

```dart
import 'package:cordis_dt/cordis_dt.dart';

/// A plain service that does not extend [Service].
class Counter {
  Counter(this.label);

  final String label;
  int _value = 0;

  int get value => _value;

  int next() => ++_value;
}

/// Typed key: the type exists at compile time, the name at runtime.
const counterKey = ServiceKey<Counter>('counter');

/// Typed replacement for Cordis/JS `ctx.counter`.
extension CounterContext on Context {
  Counter get counter => requireService(counterKey);
}

class CounterPlugin extends Plugin {
  @override
  String get name => 'counter';

  @override
  void apply(Context ctx) {
    final counter = Counter('visits');
    ctx.provideService(counterKey, counter);

    // Effects are torn down in reverse order when the fiber is discarded.
    ctx.effect(() {
      ctx.logger.debug('counter ready');
      return () => ctx.logger.info(
            'counter disposed with ${counter.value} ${counter.label}',
          );
    }, 'counter.lifecycle');
  }
}

class Greeting {
  Greeting(this.message);

  final String message;
}

const greetingKey = EventKey<Greeting>('greeting');

class GreeterPlugin extends Plugin {
  @override
  String get name => 'greeter';

  @override
  List<String> get inject => ['counter'];

  @override
  void apply(Context ctx) {
    ctx.onEvent(greetingKey, (event) {
      ctx.logger.info('${event.message} #${ctx.counter.next()}');
    });
  }
}

Future<void> main() async {
  final root = Context()..logger.level = LoggerLevel.debug;

  // Exporters receive logs in real time, including during disposal.
  root.logger.exporter(FunctionLogExporter(print));

  final counter = root.plugin(CounterPlugin());
  final greeter = root.plugin(GreeterPlugin());

  try {
    // Wait for plugins to load and rethrow load errors.
    await Future.wait([counter.whenReady(), greeter.whenReady()]);

    root.emitEvent(greetingKey, Greeting('hello'));
    root.emitEvent(greetingKey, Greeting('good morning'));

    final effects = counter.getEffects().map((effect) => effect.label);
    print('active effects on counter: ${effects.join(', ')}');
  } finally {
    await root.dispose();
    print('final state: ${counter.state.name}');
  }
}
```

For concurrency and companion packages, see
[`advanced.dart`](packages/cordis_dt_loader/example/advanced.dart). For plugin
composition, ordering, removal and mutation before `apply`, see
[`harness.dart`](packages/cordis_dt/example/harness.dart).

## Concepts

### Context and Fiber

`Context` is the API used by plugin code. Every plugin runs in a child
`Context` associated with a `Fiber`.

The `Fiber` tracks everything the plugin created: services, listeners, effects
and child plugins. On unload, everything is torn down in reverse order.

```dart
final root = Context();
final fiber = root.plugin(MyPlugin());

await fiber.whenReady();
print(fiber.state); // FiberState.active

await fiber.dispose();
print(fiber.state); // FiberState.disposed
```

States:

| State | Meaning |
| --- | --- |
| `pending` | Waiting for services declared in `inject` |
| `loading` | `apply` is running |
| `active` | Plugin applied and services available |
| `failed` | `apply` threw; see `fiber.error` |
| `unloading` | Effects are being torn down |
| `disposed` | Terminated |

### Services

Without the typed layer:

```dart
root.provide('answer', 42);
expect(root.get<int>('answer'), 42);
root.set('answer', 43); // only the owning fiber can write
expect(root.has('answer'), isTrue);
```

With the typed layer:

```dart
const answerKey = ServiceKey<int>('answer');

root.provideService(answerKey, 42);
expect(root.service(answerKey), 42);
expect(root.requireService(answerKey), 42);
expect(root.hasService(answerKey), isTrue);
```

To add `ctx.counter` without reflection:

```dart
extension CounterContext on Context {
  Counter get counter => requireService(counterKey);
}
```

Extension methods are resolved statically. There is no dynamic typed access by
string (`ctx['counter']`); use `ctx.get<T>('counter')` or a `ServiceKey<T>`.

### Plugins and injection

```dart
class DatabasePlugin extends Plugin {
  @override
  String get name => 'database';

  @override
  List<String> get inject => ['config'];

  @override
  void apply(Context ctx) {
    final config = ctx.require<Map<String, Object?>>('config');
    ctx.provide('database', Database(config));
  }
}
```

Accessing a service that is not declared in `inject` throws
`CordisError(MISSING_INJECT)`, except when the plugin itself provides it.

Factories enable configuration and rebuilds:

```dart
Plugin counterFactory(dynamic config) => CounterPlugin(config as int);

final fiber = root.plugin(counterFactory, 1);
await fiber.whenReady();

await fiber.update(2); // recreates the plugin through the factory
```

### Events

Plain events deliver arguments as a `List<dynamic>`:

```dart
ctx.on('message', (args) {
  print(args[0]);
});

ctx.emit('message', ['hello']);
```

Typed events avoid casts at the call site:

```dart
const messageKey = EventKey<String>('message');

ctx.onEvent(messageKey, (message) => print(message));
ctx.emitEvent(messageKey, 'hello');
```

Typed waterfall:

```dart
const numberKey = EventKey<int>('number');

ctx.onWaterfallEvent(numberKey, (value, next) async {
  return await next(value + 1);
});

ctx.onWaterfallEvent(numberKey, (value, next) => value * 2);

expect(await ctx.waterfallEvent(numberKey, 1), 4);
```

Dispatch modes:

| Method | Behavior |
| --- | --- |
| `emit` | Synchronous; returned futures are not awaited |
| `parallel` | Awaits all listeners; aggregates failures in `ParallelEventError` |
| `serial` | Awaits in order; stops at the first non-null/non-false result |
| `bail` | Async alias of `serial` (adaptation of JS synchronous bail) |
| `waterfall` | Pipeline; `next` continues, not calling it short-circuits |

### Listener priority

`waterfall` does not define numeric priority: it composes listeners around
`next`. Order is defined by registration plus `prepend`:

```dart
ctx.on('request', audit);                // runs later
ctx.on('request', auth, prepend: true);  // runs first
```

`prepend: true` works on `on`, `once`, `onWaterfall`, `onGet`, `onSet` and the
typed variants (`onEvent`, `onceEvent`, `onWaterfallEvent`). The Cordis core has
no numeric priority.

In Cordis/JS, the third argument can be `true` or an options object:

```ts
ctx.on('request', auth, true)
ctx.once('request', audit, { prepend: true, global: true })
```

Dart uses named arguments instead:

```dart
ctx.on('request', auth, prepend: true);
ctx.once('request', audit, prepend: true, global: true);
```

`global` is accepted for compatibility; the current event bus does not apply a
context filter, so every listener is effectively global.

### Effects and cleanup

```dart
class TimerPlugin extends Plugin {
  @override
  void apply(Context ctx) {
    final timer = Timer.periodic(const Duration(seconds: 1), (_) {});

    ctx.effect(() => timer.cancel, 'timer');
    ctx.onDispose(() async {
      // Also runs on unload, after the effect above (LIFO).
    });
  }
}
```

Important rules:

- Effects are torn down in reverse order.
- The disposer can be synchronous or asynchronous.
- A provider does not release its service while dependent fibers are active.
- New effects cannot be registered while `unloading` or `disposed`.
- Load errors are rethrown by `whenReady()` and `update()`.
- Cleanup errors do not interrupt teardown: every disposer runs, the first
  error is logged as `error` and stored in `fiber.error`; `dispose()` completes
  without rethrowing.
- Calling the `Disposer` returned by `ctx.effect()` directly rethrows the first
  cleanup error.

### Isolation

```dart
root.provide('cache', MemoryCache());

final isolated = root.isolate('cache');
isolated.provide('cache', NullCache());

root.get('cache');     // MemoryCache
isolated.get('cache'); // NullCache
```

### Intercept

`intercept` adapts Cordis' layered configuration without dynamic JS mergers:

```dart
final dev = root.intercept('db', {'host': 'localhost'});
final prod = dev.intercept('db', {'port': 5432});

prod.intercepts<Map<String, Object?>>('db'); // [dev, prod], root -> leaf
prod.interceptOf<Map<String, Object?>>('db'); // last layer
prod.interceptMerged<Map<String, Object?>>(
  'db',
  (values) => values.fold(<String, Object?>{}, (a, b) => {...a, ...b}),
);
```

### Service interceptors

Cordis `internal/get` and `internal/set` are exposed as synchronous
interceptors, because Dart's `get`/`set` are synchronous:

```dart
final offGet = ctx.onGet((ctx, name, next) {
  if (name == 'clock') return DateTime.now();
  return next();
});

final offSet = ctx.onSet((ctx, name, value, next) {
  if (name == 'config' && value == null) return false;
  return next();
});
```

Interceptors are fiber effects and are removed automatically.

## Companion packages

| Package | Purpose |
| --- | --- |
| [`cordis_dt_timer`](packages/cordis_dt_timer) | Timeout, interval, sleep, debounce and throttle with automatic cleanup |
| [`cordis_dt_group`](packages/cordis_dt_group) | Registers a tree of plugins as one unit |
| [`cordis_dt_loader`](packages/cordis_dt_loader) | Diff by `id`, groups, update, unload and reload |
| [`cordis_dt_hmr`](packages/cordis_dt_hmr) | File watchers and reload notifications |
| [`cordis_dt_include`](packages/cordis_dt_include) | YAML/JSON configuration mapped to the loader |
| [`cordis_dt_logger_console`](packages/cordis_dt_logger_console) | Console exporter with levels, colors and timestamps |
| [`create_cordis_dt`](packages/create_cordis_dt) | Scaffolder for new applications |

### Timers

```dart
import 'package:cordis_dt_timer/cordis_dt_timer.dart';

final timer = root.useTimer();
await timer.whenReady();

root.timeout(() => print('later'), const Duration(seconds: 1));
root.interval(() => print('tick'), const Duration(seconds: 1));

final debounce = root.debounce(
  () => print('stable'),
  const Duration(milliseconds: 200),
);
debounce();

await root.sleep(const Duration(milliseconds: 500));
```

All timers are canceled when the owning fiber is discarded. `sleep` throws a
`StateError` if the context is disposed before the delay elapses.

### Groups

```dart
import 'package:cordis_dt_group/cordis_dt_group.dart';

final group = root.group([
  GroupEntry(plugin: DatabasePlugin(), id: 'database'),
  GroupEntry(plugin: httpFactory, config: {'port': 8080}, id: 'http'),
  GroupEntry(plugin: DebugPlugin(), id: 'debug', disabled: true),
], name: 'services');

await group.whenReady();
await group.dispose(); // disposes database and http together
```

### Loader

The loader is programmatic: entries reference plugins/factories directly,
because Dart has no dynamic imports.

```dart
import 'package:cordis_dt_loader/cordis_dt_loader.dart';

final loader = root.load([
  LoaderEntry(
    id: 'database',
    plugin: databaseFactory,
    config: {'url': 'postgres://localhost/app'},
    children: [
      LoaderEntry(id: 'migrations', plugin: MigrationsPlugin()),
    ],
  ),
  LoaderEntry(id: 'http', plugin: httpFactory, config: {'port': 8080}),
]);

await loader.whenReady();

// Diff by id: keep unchanged entries, recreate changed ones, drop removed ones.
await root.loader.apply([
  LoaderEntry(id: 'database', plugin: databaseFactory, config: {'url': 'postgres://localhost/app'}),
  LoaderEntry(id: 'http', plugin: httpFactory, config: {'port': 9090}),
]);

await root.loader.reload(); // reapplies the last tree
await root.loader.unload('http');
```

### Include (YAML/JSON)

`cordis_dt_include` reads a loader tree from a YAML or JSON file. Because Dart
does not resolve modules at runtime, the file references plugins by name and
your code supplies a catalog of instances/factories:

```dart
import 'package:cordis_dt_include/cordis_dt_include.dart';
import 'package:cordis_dt_loader/cordis_dt_loader.dart';

await root.plugin(LoaderPlugin()).whenReady();

final include = root.plugin(
  IncludePlugin(
    path: 'cordis.yaml',
    plugins: {
      'database': databaseFactory,
      'migrations': MigrationsPlugin(),
    },
  ),
);
await include.whenReady();

await root.includeService.reload();
```

```yaml
- id: database
  plugin: database
  config:
    url: postgres://localhost/app
  children:
    - id: migrations
      plugin: migrations

- id: disabled
  plugin: database
  config: {url: sqlite://local}
  disabled: true
```

JSON and the `{entries: [...]}` format are also accepted. `id` is optional and
defaults to the plugin name. Config is only supported for `PluginFactory`
entries.

With `autoReload: true`, changes are applied through `HmrService`:

```dart
await root.useHmr().whenReady();

root.plugin(
  IncludePlugin(
    path: 'cordis.yaml',
    plugins: {'database': databaseFactory},
    autoReload: true,
  ),
);
```

Support is deliberately smaller than `@cordisjs/plugin-include`: there are no
JS expressions, patches/journal, source locations or module-name imports. The
plugin catalog is explicit and typed.

### HMR and watchers

Dart cannot swap compiled code at runtime; `cordis_dt_hmr` provides the change
signal, and you decide what to reload.

```dart
import 'package:cordis_dt_hmr/cordis_dt_hmr.dart';

final hmr = root.useHmr();
await hmr.whenReady();

root.watchFile('lib', (paths) async {
  root.logger.info('changed: $paths');
  await root.loader.reload();
});
```

`HmrService.notify(paths)` triggers watchers manually, which is useful in tests
and integrations with external tools.

### Logger

```dart
root.logger.level = LoggerLevel.debug;

root.logger('app').info('started', [version]);
root.logger.warn('cache miss');

final dispose = root.logger.exporter(
  FunctionLogExporter((message) => print(message)),
);

dispose(); // removes the exporter
```

- The buffer is shared at the root and bounded by `logger.bufferSize`.
- Exporters are registered as effects and removed on fiber disposal.
- The core has no dependency on `dart:developer` or console output by default.

For console output, use the optional exporter:

```dart
import 'dart:io';
import 'package:cordis_dt_logger_console/cordis_dt_logger_console.dart';

final dispose = root.logger.exporter(
  ConsoleLogExporter(
    colors: stdout.supportsAnsiEscapes,
    showTimestamp: true,
  ),
);

root.logger('app').info('started');
root.logger.error(StateError('failure'));

dispose();
```

Errors go to `stderr`; other levels go to `stdout`. You can also inject
`StringSink`s for tests or another destination.

### Registry and Reflect

```dart
root.registry.size;
root.registry.has(myPlugin);
root.registry.get(myPlugin)?.fibers;
await root.registry.delete(myPlugin); // disposes all fibers of the plugin

root.reflect.get('answer');
root.reflect.getTyped<int>('answer');
root.reflect.set('answer', 43);
root.reflect.has('answer');
root.reflect.props;
```

`ReflectService` is an explicit API; there is no magic property proxy.

### Validated configuration

```dart
class ServerConfig extends Config<Map<String, Object?>> {
  const ServerConfig();

  @override
  Map<String, Object?> parse(Object? input) {
    if (input is! Map) {
      throw ConfigError(['expected an object']);
    }
    final port = input['port'];
    if (port is! int) {
      throw ConfigError(['port must be an int']);
    }
    return {'port': port};
  }
}

final config = parseConfig(const ServerConfig(), raw);
```

## Why no codegen?

The Cordis core depends on:

- dynamic property access (`ctx.anyService`);
- reflection/decorators (`@Inject`);
- variadics for events;
- proxies for `mixin`, `trace` and shadow contexts.

In Dart, extension methods, generics and records solve most of this with
advantages:

- type errors at compile time;
- works with Dart AOT and Flutter;
- no build_runner, no generated files;
- explicit imports and better IDE navigation.

What would require codegen — automatic plugin discovery, executable annotations
and generic serialization — is outside the scope of the core.

## Differences from Cordis (JavaScript)

| Cordis/JS | cordis_dt |
| --- | --- |
| `ctx.service` via `Proxy` | extension method + `ServiceKey<T>` |
| Variadic arguments | `List<dynamic>` or `EventKey<T>` with a single payload |
| Synchronous `bail` | Asynchronous `bail` (returns a `Future`) |
| `ctx.on(name, cb, true)` / `{ prepend: true }` | `ctx.on(name, cb, prepend: true)` |
| `on` used for waterfall | separate `onWaterfall` / `onWaterfallEvent` |
| Dynamic `mixin` | extension methods and interface composition |
| `intercept` with dynamic merge | layers + explicit `interceptMerged` |
| Callable `ctx.logger` | `LoggerService.call`, so `ctx.logger('name')` |
| `internal/get` and `internal/set` waterfalls | synchronous `onGet` / `onSet` |
| `internal/update` / `internal/listener` with veto | informational events |
| Loader with YAML/JSON and dynamic imports | programmatic `LoaderService` with ids |
| HMR that replaces modules | watcher + `loader.reload()` (no code swap) |
| Timer/group | `cordis_dt_timer`, `cordis_dt_group` |
| Include with YAML/JSON, patches and journal | `cordis_dt_include` with YAML/JSON and an explicit catalog |
| Rich/inspect console logger | `cordis_dt_logger_console` with levels, colors and stacks |
| Standard Schema | manual `Config<T>` |

## Structure

```text
cordis_dt/
├── packages/
│   ├── cordis_dt/                 # core
│   │   ├── lib/
│   │   │   ├── cordis.dart        # public core barrel
│   │   │   └── cordis_dt.dart     # core entrypoint
│   │   ├── example/
│   │   └── test/
│   ├── cordis_dt_timer/
│   ├── cordis_dt_group/
│   ├── cordis_dt_loader/
│   ├── cordis_dt_hmr/
│   ├── cordis_dt_include/
│   ├── cordis_dt_logger_console/
│   └── create_cordis_dt/
├── analysis_options.yaml          # shared rules
├── coverage/coverage.svg          # aggregate coverage card
├── tool/coverage.dart             # tests + lcov + SVGs + READMEs
├── pubspec.yaml                   # workspace
└── README.md
```

Each package has its own `README.md`, `pubspec.yaml` and `LICENSE`. The core does
not depend on `dart:io` or `yaml`; those dependencies live in the packages that
need them.

API documentation: dartdoc on the public symbols of each package. Generate HTML
inside the desired package:

```bash
cd packages/cordis_dt && dart doc
```

## Coverage

<!-- coverage:start -->
![Workspace coverage](coverage/coverage.svg)
<!-- coverage:end -->

Each package has its own card at `packages/<package>/coverage/coverage.svg`. To
refresh tests, lcov and the images, run:

```bash
dart run tool/coverage.dart
```

## Development

At the workspace root:

```bash
dart pub get
dart analyze
dart test
```

Run a single package's tests with:

```bash
cd packages/cordis_dt
dart test
```

## Roadmap

- 0.9.0 is the first public pre-release. The API is usable, but may change
  before 1.0.
- **1.0 will be inspired by Cordis 4 and incorporate its main changes**,
  including:
  - components/services and the `cascade` dispatch model;
  - in-place updates with an `updating` state instead of full reloads;
  - a real configuration pipeline, including validation and interception;
  - stronger event error isolation and aggregation;
  - task/abort-signal support for long-running work.
- `internal/update` / `internal/listener` with real veto
- `include` with patches, source locations and atomic file updates
- per-entry file watching debounce in the loader
- better diagnostics: effect trees and composed stack traces
- benchmarks and lifecycle concurrency tests

## Fundamental limitations

- Dynamic property access (`ctx.anyService`) does not exist in static Dart; use
  `ServiceKey` + extension methods.
- Dynamic `mixin` cannot add members to a class at runtime; use `accessor` or
  extension methods.
- HMR does not replace compiled code; use VM/Flutter hot reload and the hooks in
  this package to reload plugins/factories.
- Without dynamic imports, the loader takes plugins/factories instead of module
  names.

## Security

See [SECURITY.md](SECURITY.md) for supported versions and private
vulnerability reporting.

## License

MIT. See [LICENSE](LICENSE). Provenance is documented in [NOTICE](NOTICE).

`cordis_dt` is an independent adaptation of
[Cordis](https://github.com/cordiverse/cordis), Copyright (c) 2021-present
Shigma, also licensed under MIT. The original copyright notice is preserved in
the `LICENSE` file. This project is not affiliated with, endorsed by, or
maintained by the official Cordis project.
