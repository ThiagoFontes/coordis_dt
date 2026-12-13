# cordis_dt_hmr

File watchers and reload notifications for
[`cordis_dt`](https://pub.dev/packages/cordis_dt).

An independent adaptation of `@cordisjs/plugin-hmr`, not affiliated with the
official Cordis project.

## Installation

```yaml
dependencies:
  cordis_dt: ^0.9.0
  cordis_dt_hmr: ^0.9.0
```

```dart
import 'package:cordis_dt_hmr/cordis_dt_hmr.dart';
```

## Usage

```dart
import 'package:cordis_dt/cordis_dt.dart';
import 'package:cordis_dt_hmr/cordis_dt_hmr.dart';

final root = Context();
await root.useHmr().whenReady();

final dispose = root.watchFile(
  'lib',
  (paths) async {
    root.logger.info('changed: ${paths.join(', ')}');
    // await root.loader.reload();
  },
  recursive: true,
);

// ...

dispose(); // also removed when the context is disposed
```

`HmrService.notify` triggers callbacks without relying on the file system,
which is useful in tests:

```dart
await root.hmr.notify(['lib/main.dart']);
```

## API

- `HmrPlugin`: installs the `HmrService`.
- `root.useHmr()`: installs the plugin and returns the `Fiber`.
- `root.watchFile(path, callback)`: shortcut for the watcher.
- `HmrService.watch(path, callback)`: watches a file or directory.
- `HmrService.notify(paths)`: triggers watchers manually.
- `HmrService.paths`: watched paths.

`watch` options:

- `recursive`: watches subdirectories when `path` is a directory.
- `debounce`: groups events; defaults to 100 ms.

The return value is a `Disposer`. The watcher is also removed automatically when
the owning fiber is disposed.

## Limitation

Dart cannot swap compiled code at runtime. This package provides the change
signal and watcher management; combine it with `LoaderService.reload`,
`Fiber.restart` or the Dart VM/Flutter hot reload to decide what to re-run.

## Coverage

<!-- coverage:start -->
![cordis_dt_hmr coverage](coverage/coverage.svg)
<!-- coverage:end -->

## License

MIT. See [LICENSE](LICENSE).

The original Cordis copyright notice is preserved in the license file.
