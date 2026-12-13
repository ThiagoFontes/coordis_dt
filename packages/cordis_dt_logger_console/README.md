# cordis_dt_logger_console

Console exporter for the [`cordis_dt`](https://pub.dev/packages/cordis_dt)
logger.

An independent adaptation of `@cordisjs/plugin-logger-console`, not affiliated
with the official Cordis project.

## Installation

```yaml
dependencies:
  cordis_dt: ^0.9.0
  cordis_dt_logger_console: ^0.9.0
```

```dart
import 'package:cordis_dt_logger_console/cordis_dt_logger_console.dart';
```

## Usage

```dart
import 'dart:io';

import 'package:cordis_dt/cordis_dt.dart';
import 'package:cordis_dt_logger_console/cordis_dt_logger_console.dart';

final root = Context();

final dispose = root.logger.exporter(
  ConsoleLogExporter(
    colors: stdout.supportsAnsiEscapes,
    showTimestamp: true,
  ),
);

root.logger('app').info('started');
root.logger.warn('cache miss');
root.logger.error(StateError('failure'));

dispose(); // also removed when the context is disposed
```

## Output

- `error` is written to `errorOutput`.
- `warn`, `info` and `debug` are written to `output`.
- By default, `output` is `stdout` and `errorOutput` is `stderr`.
- If only `output` is provided, it also receives errors.
- `colors` uses ANSI only when the standard output supports it, or when forced.
- `showTimestamp` adds `yyyy-MM-dd HH:mm:ss.SSS`.

## Tests and integrations

You can inject `StringSink`s and disable colors/timestamps:

```dart
final output = StringBuffer();
final errors = StringBuffer();

final exporter = ConsoleLogExporter(
  output: output,
  errorOutput: errors,
  colors: false,
  showTimestamp: false,
);
```

Explicit stacks are kept, and `Error` stacks are not duplicated when they appear
more than once in the arguments.

## Platform

This package imports `dart:io` and targets native Dart/Flutter environments,
not the web.

## Coverage

<!-- coverage:start -->
![cordis_dt_logger_console coverage](coverage/coverage.svg)
<!-- coverage:end -->

## License

MIT. See [LICENSE](LICENSE).

The original Cordis copyright notice is preserved in the license file.
