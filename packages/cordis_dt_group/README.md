# cordis_dt_group

Grouped plugin registration for
[`cordis_dt`](https://pub.dev/packages/cordis_dt).

An independent adaptation of `@cordisjs/plugin-group`, not affiliated with the
official Cordis project.

## Installation

```yaml
dependencies:
  cordis_dt: ^0.9.2
  cordis_dt_group: ^0.9.2
```

```dart
import 'package:cordis_dt_group/cordis_dt_group.dart';
```

## Usage

```dart
import 'package:cordis_dt/cordis_dt.dart';
import 'package:cordis_dt_group/cordis_dt_group.dart';

final group = root.group([
  GroupEntry(plugin: DatabasePlugin(), id: 'database'),
  GroupEntry(
    plugin: httpFactory,
    config: {'port': 8080},
    id: 'http',
  ),
  GroupEntry(plugin: DebugPlugin(), id: 'debug', disabled: true),
], name: 'services');

await group.whenReady();
await group.dispose(); // disposes all children together
```

## API

- `GroupEntry`: describes `plugin`, `config`, optional `id` and `disabled`.
- `GroupPlugin`: groups entries under a single fiber.
- `root.group(entries, name: ...)`: shortcut to register a group.
- `config` is passed to the plugin; use factories when configuration is needed.
- Disabled entries are skipped.
- Entries may contain nested groups.

The group owns its children. When the group fiber is disposed, plugins are
unloaded in reverse order.

## Coverage

<!-- coverage:start -->
![cordis_dt_group coverage](coverage/coverage.svg)
<!-- coverage:end -->

## License

MIT. See [LICENSE](LICENSE).

The original Cordis copyright notice is preserved in the license file.
