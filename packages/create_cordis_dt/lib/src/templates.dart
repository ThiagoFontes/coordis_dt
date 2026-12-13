// ignore_for_file: public_member_api_docs

const pubspecTemplate = '''name: {{name}}
description: {{description}}
version: 0.1.0
publish_to: none

environment:
  sdk: ^3.6.0

dependencies:
{{dependencies}}
{{overrides}}''';

const analysisOptionsTemplate = '''
analyzer:
  language:
    strict-casts: true
    strict-inference: true
    strict-raw-types: true
''';

const gitignoreTemplate = '''
.dart_tool/
build/
coverage/
.packages
.idea/
.DS_Store
''';

const cordisConfigTemplate = r'''
- id: greeter
  plugin: greeter
  config:
    greeting: Hello
  children:
    - id: audit
      plugin: audit

- id: silent
  plugin: greeter
  config:
    greeting: Never
  disabled: true
''';

const mainTemplate = r'''
import 'dart:async';
import 'dart:io';

import 'package:cordis_dt/cordis_dt.dart';
import 'package:cordis_dt_hmr/cordis_dt_hmr.dart';
import 'package:cordis_dt_include/cordis_dt_include.dart';
import 'package:cordis_dt_loader/cordis_dt_loader.dart';
import 'package:cordis_dt_logger_console/cordis_dt_logger_console.dart';
import 'package:{{name}}/plugins/audit.dart';
import 'package:{{name}}/plugins/greeter.dart';

Future<void> main() async {
  final root = Context();

  root.logger.exporter(
    ConsoleLogExporter(
      colors: stdout.supportsAnsiEscapes,
      showTimestamp: true,
    ),
  );

  await root.plugin(LoaderPlugin()).whenReady();
  await root.useHmr().whenReady();

  final include = root.plugin(
    IncludePlugin(
      path: 'cordis.yaml',
      plugins: {
        'greeter': greeterFactory,
        'audit': AuditPlugin(),
      },
      autoReload: true,
    ),
  );
  await include.whenReady();

  root.logger('app').info('cordis_dt started');
  root.logger('app').info('press Ctrl+C to stop');

  final shutdown = Completer<void>();
  final subscription = ProcessSignal.sigint.watch().listen((_) {
    if (!shutdown.isCompleted) shutdown.complete();
  });

  await shutdown.future;
  await subscription.cancel();
  await root.dispose();
}
''';

const greeterTemplate = r'''
import 'package:cordis_dt/cordis_dt.dart';

class GreeterPlugin extends Plugin {
  GreeterPlugin(this.greeting);

  final String greeting;

  @override
  String get name => 'greeter';

  @override
  void apply(Context ctx) {
    ctx.logger('greeter').info('$greeting from plugin "${ctx.fiber.name}"');
    ctx.onDispose(() => ctx.logger('greeter').info('greeter stopped'));
  }
}

Plugin greeterFactory(dynamic config) {
  final values = config is Map ? config : const <String, Object?>{};
  return GreeterPlugin('${values['greeting'] ?? 'Hello'}');
}
''';

const auditTemplate = r'''
import 'package:cordis_dt/cordis_dt.dart';

class AuditPlugin extends Plugin {
  @override
  String get name => 'audit';

  @override
  void apply(Context ctx) {
    ctx.logger('audit').info('audit connected to parent plugin');
    ctx.onDispose(() => ctx.logger('audit').info('audit stopped'));
  }
}
''';

const readmeTemplate = '''
# {{name}}

An application created with `cordis_dt`.

## Run

```sh
dart pub get
dart run
```

Press `Ctrl+C` to stop.

## Structure

```text
bin/{{name}}.dart      initializes the context, loader and include
cordis.yaml            plugin configuration
lib/plugins/           application plugins
pubspec.yaml           dependencies
```

## Configuration

`cordis.yaml` is loaded by `cordis_dt_include` and reloaded when the file
changes. The `greeter` plugin reads the `greeting` option; the `audit` plugin
runs as its child.

```yaml
- id: greeter
  plugin: greeter
  config:
    greeting: Hello
```

To add another plugin, create the class under `lib/plugins`, register the
factory in the `IncludePlugin` map in `bin/{{name}}.dart`, and add the entry to
`cordis.yaml`.
''';
