# cordis_dt_timer

Timers with automatic cleanup for
[`cordis_dt`](https://pub.dev/packages/cordis_dt).

An independent adaptation of `@cordisjs/plugin-timer`, not affiliated with the
official Cordis project.

## Installation

```yaml
dependencies:
  cordis_dt: ^0.9.0
  cordis_dt_timer: ^0.9.0
```

```dart
import 'package:cordis_dt_timer/cordis_dt_timer.dart';
```

In the monorepo, the workspace already resolves the package. Outside it, use
the hosted versions above, or `dependency_overrides` with `path:` while
developing.

## Usage

```dart
import 'package:cordis_dt/cordis_dt.dart';
import 'package:cordis_dt_timer/cordis_dt_timer.dart';

final root = Context();
await root.useTimer().whenReady();

final cancel = root.timeout(() => print('later'), const Duration(seconds: 1));
cancel(); // optional: cancel before it fires

await root.sleep(const Duration(milliseconds: 200));

final debounced = root.debounce(
  () => print('stable'),
  const Duration(milliseconds: 200),
);
debounced();

final throttled = root.throttle(
  () => print('at most once per second'),
  const Duration(seconds: 1),
);
throttled();
```

## API

- `TimerPlugin` installs the `TimerService`.
- `root.useTimer()` installs the plugin and returns the `Fiber`.
- `root.timeout(callback, delay)` runs once.
- `root.interval(callback, delay)` runs periodically.
- `root.sleep(delay)` waits for the duration.
- `root.debounce(callback, delay)` runs only the latest call.
- `root.throttle(callback, delay, trailing: true)` limits the frequency.
- `timerServiceKey` looks up the service by typed key.

All timers are registered as effects. Disposing the owning `Context` cancels
pending timers. `sleep` throws a `StateError` if the context is disposed before
the delay elapses.

You can also use `TimerService` directly and pass `owner` to choose the
`Context` that controls cleanup.

## Coverage

<!-- coverage:start -->
![cordis_dt_timer coverage](coverage/coverage.svg)
<!-- coverage:end -->

## License

MIT. See [LICENSE](LICENSE).

The original Cordis copyright notice is preserved in the license file.
