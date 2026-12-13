# cordis_dt

A Cordis-style plugin framework for Dart with scoped services, managed
lifecycles and reversible effects. Inspired by
[Cordis](https://github.com/cordiverse/cordis), it is an independent adaptation
and is not affiliated with the official Cordis project.

## Installation

```yaml
dependencies:
  cordis_dt: ^0.9.1
```

```dart
import 'package:cordis_dt/cordis_dt.dart';
```

When developing inside the monorepo, use a path override instead:

```yaml
dependency_overrides:
  cordis_dt:
    path: ../cordis_dt/packages/cordis_dt
```

## Usage

```dart
import 'package:cordis_dt/cordis_dt.dart';

class Greeter extends Plugin {
  @override
  String get name => 'greeter';

  @override
  void apply(Context ctx) {
    ctx.logger('greeter').info('loaded');
    ctx.onDispose(() => ctx.logger('greeter').info('disposed'));
  }
}

Future<void> main() async {
  final root = Context();
  final fiber = root.plugin(Greeter());

  await fiber.whenReady();
  await root.dispose();
}
```

## What is included

- `Context` and `Fiber`, with lifecycle states and asynchronous teardown.
- Typed services with `ServiceKey<T>`, `provide`, `get`, `require` and `inject`.
- Context isolation.
- `effect` and `onDispose`, reverted in reverse order.
- Events: `emit`, `parallel`, `serial`, `bail`, `once` and `waterfall`.
- `EventKey<T>` for typed dispatch.
- `LoggerService` with levels, an in-memory buffer and exporters.
- `Registry` and `ReflectService`.
- `Config<T>` / `parseConfig` validation without code generation.
- `onGet` and `onSet` service interceptors.
- Internal lifecycle and diagnostic events.

## Companion packages

Features that depend on `dart:io`, `yaml` or optional integrations live in
separate packages:

- [`cordis_dt_timer`](https://pub.dev/packages/cordis_dt_timer)
- [`cordis_dt_group`](https://pub.dev/packages/cordis_dt_group)
- [`cordis_dt_loader`](https://pub.dev/packages/cordis_dt_loader)
- [`cordis_dt_hmr`](https://pub.dev/packages/cordis_dt_hmr)
- [`cordis_dt_include`](https://pub.dev/packages/cordis_dt_include)
- [`cordis_dt_logger_console`](https://pub.dev/packages/cordis_dt_logger_console)

The core package does not import `dart:io` or `yaml`.

## Commands

From the monorepo root:

```bash
dart pub get
dart analyze
```

Run this package's tests with:

```bash
cd packages/cordis_dt
dart test
```

## Coverage

<!-- coverage:start -->
![cordis_dt coverage](coverage/coverage.svg)
<!-- coverage:end -->

## License

MIT. See [LICENSE](LICENSE).

Parts of the code are adapted from Cordis, Copyright (c) 2021-present Shigma,
also licensed under MIT. The original copyright notice is preserved in the
license file.
