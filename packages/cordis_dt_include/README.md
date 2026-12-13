# cordis_dt_include

YAML/JSON configuration loading for the
[`cordis_dt`](https://pub.dev/packages/cordis_dt) loader.

An independent adaptation of `@cordisjs/plugin-include`, not affiliated with
the official Cordis project.

## Installation

```yaml
dependencies:
  cordis_dt: ^0.9.1
  cordis_dt_loader: ^0.9.1
  cordis_dt_hmr: ^0.9.1
  cordis_dt_include: ^0.9.1
```

```dart
import 'package:cordis_dt_include/cordis_dt_include.dart';
```

## Usage

Dart cannot resolve modules at runtime, so the file references plugins by name
and your code provides a catalog of instances/factories:

```dart
import 'package:cordis_dt/cordis_dt.dart';
import 'package:cordis_dt_include/cordis_dt_include.dart';
import 'package:cordis_dt_loader/cordis_dt_loader.dart';

final root = Context();
await root.plugin(LoaderPlugin()).whenReady();

final include = root.useInclude(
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

## Accepted formats

- A list of entries.
- An object `{entries: [...]}`.
- A single entry object with a `plugin` field.

Each entry accepts:

- `plugin`: required name in the catalog.
- `id`: optional; defaults to the plugin name.
- `config`: only for catalog entries that point to a `PluginFactory`.
- `disabled`: `false` by default.
- `children`: list of child entries.

Content starting with `{` or `[` is parsed as JSON; otherwise it is parsed as
YAML.

## Auto reload

With `autoReload: true`, the file is reloaded when the `HmrService` reports
changes:

```dart
await root.useHmr().whenReady();

root.useInclude(
  IncludePlugin(
    path: 'cordis.yaml',
    plugins: {'database': databaseFactory},
    autoReload: true,
  ),
);
```

Without an installed `HmrService`, the plugin fails with
`CordisError('HMR_REQUIRED')`. Reload errors are logged and do not tear down the
watcher.

## API

- `IncludePlugin`: installs the service and performs the initial load.
- `IncludeService.load()` / `reload()`: rereads and applies the file.
- `IncludeService.entries`: entries from the last successful load.
- `IncludePlugin.service`: access to the service created by the plugin.
- `root.includeService`: shortcut to the installed service.
- `IncludeFormatException`: invalid format, invalid field or missing plugin.

## Limitations

Support is deliberately smaller than `@cordisjs/plugin-include`: there are no
JS expressions, patches/journal, source locations or module-name imports. The
catalog is explicit and typed.

## Coverage

<!-- coverage:start -->
![cordis_dt_include coverage](coverage/coverage.svg)
<!-- coverage:end -->

## License

MIT. See [LICENSE](LICENSE).

The original Cordis copyright notice is preserved in the license file.
