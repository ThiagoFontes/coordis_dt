import 'dart:io';

import 'package:cordis_dt/cordis_dt.dart';
import 'package:cordis_dt_hmr/cordis_dt_hmr.dart';
import 'package:cordis_dt_include/cordis_dt_include.dart';
import 'package:cordis_dt_loader/cordis_dt_loader.dart';
import 'package:test/test.dart';

class _RecordingPlugin extends Plugin {
  _RecordingPlugin(this.label, this.log);

  final String label;
  final List<String> log;

  @override
  void apply(Context ctx) {
    log.add(label);
    ctx.onDispose(() => log.add('dispose:$label'));
  }
}

PluginFactory _factory(List<String> log) => (config) {
      final value = config is Map ? config['value'] : config;
      return _RecordingPlugin('factory:$value', log);
    };

Future<Fiber> _install(
  Context root, {
  required String path,
  required Map<String, Object> plugins,
  bool autoReload = false,
  bool hmr = false,
}) async {
  await root.plugin(LoaderPlugin()).whenReady();
  if (hmr) await root.useHmr().whenReady();
  return root.plugin(
    IncludePlugin(path: path, plugins: plugins, autoReload: autoReload),
  );
}

void main() {
  group('include', () {
    late Directory temp;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('cordis_dt_include_');
    });

    tearDown(() async {
      await temp.delete(recursive: true);
    });

    test('loads YAML entries with factories, instances and disabled trees',
        () async {
      final root = Context();
      addTearDown(root.dispose);
      final log = <String>[];
      final instance = _RecordingPlugin('instance', log);
      final file = File('${temp.path}/cordis.yaml')..writeAsStringSync('''
- id: first
  plugin: factory
  config:
    value: 1
  children:
    - id: child
      plugin: instance
- id: skipped
  plugin: instance
  disabled: true
''');

      final fiber = await _install(
        root,
        path: file.path,
        plugins: {'factory': _factory(log), 'instance': instance},
      );
      await fiber.whenReady();

      expect(root.loader.loaded.keys, ['first', 'child']);
      expect(log, ['factory:1', 'instance']);
      expect(root.includeService.path, file.path);
      expect(root.includeService.entries.map((entry) => entry.id), [
        'first',
        'skipped',
      ]);
    });

    test('loads JSON and reloads changed entries by id', () async {
      final root = Context();
      addTearDown(root.dispose);
      final log = <String>[];
      final file = File('${temp.path}/cordis.json')..writeAsStringSync('''
{"entries": [
  {"id": "a", "plugin": "factory", "config": {"value": 1}},
  {"id": "b", "plugin": "factory", "config": {"value": 2}}
]}
''');

      final fiber = await _install(
        root,
        path: file.path,
        plugins: {'factory': _factory(log)},
      );
      await fiber.whenReady();

      final previousA = root.loader['a']!.fiber;
      final previousB = root.loader['b']!.fiber;

      file.writeAsStringSync('''
{"entries": [
  {"id": "a", "plugin": "factory", "config": {"value": 3}},
  {"id": "b", "plugin": "factory", "config": {"value": 2}}
]}
''');
      await root.includeService.reload();

      expect(root.loader['a']!.fiber, isNot(same(previousA)));
      expect(root.loader['b']!.fiber, same(previousB));
      expect(log, contains('factory:3'));
    });

    test('accepts a single entry object and exposes the service getter',
        () async {
      final root = Context();
      addTearDown(root.dispose);
      final file = File('${temp.path}/cordis.yaml')..writeAsStringSync('''
id: a
plugin: factory
config: {value: 1}
''');

      await root.plugin(LoaderPlugin()).whenReady();
      final plugin = IncludePlugin(
        path: file.path,
        plugins: {'factory': _factory([])},
      );
      final fiber = root.useInclude(plugin);
      await fiber.whenReady();

      expect(plugin.service, same(root.includeService));
      expect(root.loader.loaded.keys, ['a']);
    });

    test('disposal unloads the applied tree', () async {
      final root = Context();
      addTearDown(root.dispose);
      final log = <String>[];
      final file = File('${temp.path}/cordis.yaml')..writeAsStringSync('''
- id: a
  plugin: factory
  config: {value: 1}
''');

      final fiber = await _install(
        root,
        path: file.path,
        plugins: {'factory': _factory(log)},
      );
      await fiber.whenReady();
      expect(root.loader.loaded.keys, ['a']);

      await fiber.dispose();
      expect(root.loader.loaded, isEmpty);
      expect(log, ['factory:1', 'dispose:factory:1']);
    });

    test('autoReload reacts to HMR notifications', () async {
      final root = Context();
      addTearDown(root.dispose);
      final log = <String>[];
      final file = File('${temp.path}/cordis.yaml')..writeAsStringSync('''
- id: a
  plugin: factory
  config: {value: 1}
''');

      final fiber = await _install(
        root,
        path: file.path,
        plugins: {'factory': _factory(log)},
        autoReload: true,
        hmr: true,
      );
      await fiber.whenReady();

      file.writeAsStringSync('''
- id: a
  plugin: factory
  config: {value: 2}
''');
      await root.hmr.notify([file.path]);

      expect(log.last, 'factory:2');
      expect(root.loader['a']!.entry.config, {'value': 2});

      file.writeAsStringSync('{not json');
      await root.hmr.notify([file.path]);
      expect(root.loader['a']!.entry.config, {'value': 2});
      expect(
        root.logger.buffer.any(
          (record) => record.toString().contains('IncludeFormatException'),
        ),
        isTrue,
      );
    });

    test('rejects missing plugins', () async {
      final root = Context();
      addTearDown(root.dispose);
      final file = File('${temp.path}/cordis.yaml')..writeAsStringSync('''
- id: a
  plugin: missing
''');

      final missing = await _install(
        root,
        path: file.path,
        plugins: const {},
      );
      await expectLater(
        missing.whenReady(),
        throwsA(
          isA<IncludeFormatException>().having(
            (error) => error.message,
            'message',
            contains('unregistered plugin "missing"'),
          ),
        ),
      );
    });

    test('rejects malformed files', () async {
      final root = Context();
      addTearDown(root.dispose);
      final file = File('${temp.path}/cordis.yaml')
        ..writeAsStringSync('{not json');

      final malformed = await _install(
        root,
        path: file.path,
        plugins: const {},
      );
      await expectLater(
        malformed.whenReady(),
        throwsA(isA<IncludeFormatException>()),
      );
    });

    test('validates entry shapes and plugin catalogs', () async {
      final cases = <String, (String, Map<String, Object>)>{
        'top-level shape': ('foo: bar', {'factory': _factory([])}),
        'entry is not an object': ('- 42', {'factory': _factory([])}),
        'missing plugin': ('- id: a', {'factory': _factory([])}),
        'invalid id': (
          '- id: 1\n  plugin: instance',
          {'instance': _RecordingPlugin('instance', [])},
        ),
        'invalid disabled': (
          '- id: a\n  plugin: factory\n  disabled: nope',
          {'factory': _factory([])},
        ),
        'invalid children': (
          '- id: a\n  plugin: factory\n  children: nope',
          {'factory': _factory([])},
        ),
        'invalid plugin value': (
          '- id: a\n  plugin: bad',
          {'bad': 42},
        ),
        'config on instance': (
          '- id: a\n  plugin: instance\n  config: {value: 1}',
          {'instance': _RecordingPlugin('instance', [])},
        ),
      };

      for (final entry in cases.entries) {
        final root = Context();
        final file = File('${temp.path}/${entry.key}.yaml')
          ..writeAsStringSync(entry.value.$1);
        await root.plugin(LoaderPlugin()).whenReady();
        final fiber = root.useInclude(
          IncludePlugin(path: file.path, plugins: entry.value.$2),
        );

        await expectLater(
          fiber.whenReady(),
          throwsA(isA<IncludeFormatException>()),
          reason: entry.key,
        );
        await root.dispose();
      }
    });

    test('autoReload requires HMR', () async {
      final root = Context();
      addTearDown(root.dispose);
      final file = File('${temp.path}/cordis.yaml')
        ..writeAsStringSync('- id: a\n  plugin: factory\n');

      final fiber = await _install(
        root,
        path: file.path,
        plugins: {'factory': _factory([])},
        autoReload: true,
      );
      await expectLater(
        fiber.whenReady(),
        throwsA(
          isA<CordisError>().having(
            (error) => error.code,
            'code',
            'HMR_REQUIRED',
          ),
        ),
      );
    });
  });
}
