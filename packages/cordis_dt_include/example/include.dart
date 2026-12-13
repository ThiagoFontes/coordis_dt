import 'dart:io';

import 'package:cordis_dt/cordis_dt.dart';
import 'package:cordis_dt_include/cordis_dt_include.dart';
import 'package:cordis_dt_loader/cordis_dt_loader.dart';

class GreeterPlugin extends Plugin {
  GreeterPlugin(this.greeting);

  final String greeting;

  @override
  String get name => 'greeter';

  @override
  void apply(Context ctx) {
    print('$greeting from plugin "${ctx.fiber.name}"');
    ctx.onDispose(() => print('greeter stopped'));
  }
}

class AuditPlugin extends Plugin {
  @override
  String get name => 'audit';

  @override
  void apply(Context ctx) {
    print('audit connected to parent');
    ctx.onDispose(() => print('audit stopped'));
  }
}

Plugin greeterFactory(dynamic config) {
  final values = config is Map ? config : const <String, Object?>{};
  return GreeterPlugin('${values['greeting'] ?? 'Hello'}');
}

Future<void> main() async {
  final root = Context();
  final config = File.fromUri(Platform.script.resolve('cordis.yaml'));

  await root.plugin(LoaderPlugin()).whenReady();

  final include = root.plugin(
    IncludePlugin(
      path: config.path,
      plugins: {
        'greeter': greeterFactory,
        'audit': AuditPlugin(),
      },
    ),
  );
  await include.whenReady();

  print('loaded: ${root.loader.loaded.keys.join(', ')}');
  print('entries: ${root.includeService.entries.length}');

  // The file did not change, so the diff keeps the same fibers.
  await root.includeService.reload();
  print('after reload: ${root.loader.loaded.keys.join(', ')}');

  await root.dispose();
}
