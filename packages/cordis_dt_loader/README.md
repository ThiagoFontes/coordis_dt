# cordis_dt_loader

Programmatic plugin loading with ids, groups and diff-based updates for
[`cordis_dt`](https://pub.dev/packages/cordis_dt).

An independent adaptation of `@cordisjs/plugin-loader`, not affiliated with the
official Cordis project.

## Installation

```yaml
dependencies:
  cordis_dt: ^0.9.1
  cordis_dt_loader: ^0.9.1
```

```dart
import 'package:cordis_dt_loader/cordis_dt_loader.dart';
```

## Usage

```dart
import 'package:cordis_dt/cordis_dt.dart';
import 'package:cordis_dt_loader/cordis_dt_loader.dart';

final root = Context();
await root.plugin(LoaderPlugin()).whenReady();

await root.loader.apply([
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
```

There is also a shortcut that installs the loader with an initial tree:

```dart
final fiber = root.load([
  LoaderEntry(id: 'http', plugin: httpFactory, config: {'port': 8080}),
]);
await fiber.whenReady();
```

## API

- `LoaderEntry`: `id`, `plugin`, `config`, `disabled` and `children`.
- `LoadedEntry`: the loaded entry, its `Fiber` and `parentId`.
- `LoaderPlugin`: installs the `LoaderService`.
- `LoaderService.apply(entries)`: applies the tree.
- `LoaderService.reload()`: disposes and reapplies the last tree.
- `LoaderService.unload(id)`: unloads an entry and its children.
- `LoaderService.loaded` / `operator []`: query loaded entries.
- `root.load(entries)`: installs the loader with an initial tree.

`apply` diffs by `id`:

- removed or disabled entries are disposed recursively;
- changed plugins/configs are recreated recursively;
- unchanged entries keep the same `Fiber`.

Calls to `apply` are serialized. If an entry fails, its fiber remains in the
`failed` state and the returned `Future` throws the error.

Dart has no dynamic imports: entries reference `Plugin` or `PluginFactory`
objects directly, not module names. Use `config` only with factories.

## Example

An executable example is available at
[`example/advanced.dart`](example/advanced.dart), combining the loader and the
timer package.

## Coverage

<!-- coverage:start -->
![cordis_dt_loader coverage](coverage/coverage.svg)
<!-- coverage:end -->

## License

MIT. See [LICENSE](LICENSE).

The original Cordis copyright notice is preserved in the license file.
