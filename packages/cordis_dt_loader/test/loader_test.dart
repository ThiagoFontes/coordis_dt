import 'package:cordis_dt/cordis_dt.dart';
import 'package:cordis_dt_loader/cordis_dt_loader.dart';
import 'package:test/test.dart';

class _ServicePlugin extends Plugin {
  _ServicePlugin(this.service, this.value, this.log);

  final String service;
  final Object? value;
  final List<String> log;

  @override
  void apply(Context ctx) {
    ctx.provide(service, value);
    ctx.onDispose(() => log.add('dispose $service=$value'));
  }
}

PluginFactory _serviceFactory(String service, List<String> log) =>
    (config) => _ServicePlugin(service, config, log);

class _LoaderConsumer extends Plugin {
  LoaderService? seen;

  @override
  List<String> get inject => ['loader'];

  @override
  void apply(Context ctx) {
    seen = ctx.require<LoaderService>('loader');
  }
}

void main() {
  group('loader', () {
    test('loads a nested tree and exposes loaded entries', () async {
      final root = Context();
      final log = <String>[];
      final fiber = root.load([
        LoaderEntry(
          id: 'a',
          plugin: _serviceFactory('a', log),
          config: 1,
          children: [
            LoaderEntry(
              id: 'b',
              plugin: _serviceFactory('b', log),
              config: 2,
            ),
          ],
        ),
        LoaderEntry(
          id: 'c',
          plugin: _serviceFactory('c', log),
          config: 3,
          disabled: true,
        ),
        LoaderEntry(id: 'consumer', plugin: _LoaderConsumer(), config: null),
      ]);

      await fiber.whenReady();

      final loader = root.loader;
      expect(root.get<int>('a'), 1);
      expect(root.get<int>('b'), 2);
      expect(root.get<int>('c'), isNull);
      expect(loader.loaded.keys, containsAll(['a', 'b', 'consumer']));
      expect(loader['b']!.parentId, 'a');
      expect(loader.fiberFor('a'), isNotNull);
      expect(loader.entries, hasLength(3));
      expect(root.require<LoaderService>('loader'), same(loader));
      expect(root.loader['consumer']!.entry.plugin, isA<_LoaderConsumer>());

      await root.dispose();
      expect(root.get<int>('a'), isNull);
      expect(log, containsAll(['dispose b=2', 'dispose a=1']));
    });

    test('applies diffs by id and recreates changed subtrees', () async {
      final root = Context();
      final log = <String>[];
      final fiber = root.load([
        LoaderEntry(
          id: 'a',
          plugin: _serviceFactory('a', log),
          config: 1,
          children: [
            LoaderEntry(
              id: 'b',
              plugin: _serviceFactory('b', log),
              config: 2,
            ),
          ],
        ),
        LoaderEntry(id: 'c', plugin: _serviceFactory('c', log), config: 3),
      ]);
      await fiber.whenReady();
      final firstA = root.loader['a']!.fiber;
      final firstB = root.loader['b']!.fiber;

      await root.loader.apply([
        LoaderEntry(
          id: 'a',
          plugin: _serviceFactory('a', log),
          config: 10,
          children: [
            LoaderEntry(
              id: 'b',
              plugin: _serviceFactory('b', log),
              config: 20,
            ),
          ],
        ),
      ]);

      expect(root.get<int>('a'), 10);
      expect(root.get<int>('b'), 20);
      expect(root.get<int>('c'), isNull);
      expect(root.loader['a']!.fiber, isNot(same(firstA)));
      expect(root.loader['b']!.fiber, isNot(same(firstB)));
      expect(log, containsAll(['dispose b=2', 'dispose a=1', 'dispose c=3']));

      await root.dispose();
    });

    test('unchanged entries keep their fibers', () async {
      final root = Context();
      final log = <String>[];
      final factoryA = _serviceFactory('a', log);
      final factoryB = _serviceFactory('b', log);
      List<LoaderEntry> tree() => [
            LoaderEntry(
              id: 'a',
              plugin: factoryA,
              config: 1,
              children: [
                LoaderEntry(id: 'b', plugin: factoryB, config: 2),
              ],
            ),
          ];

      final fiber = root.load(tree());
      await fiber.whenReady();
      final firstA = root.loader['a']!.fiber;
      final firstB = root.loader['b']!.fiber;

      await root.loader.apply(tree());

      expect(root.loader['a']!.fiber, same(firstA));
      expect(root.loader['b']!.fiber, same(firstB));
      expect(root.get<int>('a'), 1);
      expect(root.get<int>('b'), 2);
      expect(log, isEmpty);

      await root.dispose();
    });

    test('disabling a parent unloads its whole subtree', () async {
      final root = Context();
      final log = <String>[];
      final factoryA = _serviceFactory('a', log);
      final factoryB = _serviceFactory('b', log);
      final child = LoaderEntry(id: 'b', plugin: factoryB, config: 2);

      await root.load([
        LoaderEntry(
          id: 'a',
          plugin: factoryA,
          config: 1,
          children: [child],
        ),
      ]).whenReady();

      await root.loader.apply([
        LoaderEntry(
          id: 'a',
          plugin: factoryA,
          config: 1,
          disabled: true,
          children: [child],
        ),
      ]);

      expect(root.get<int>('a'), isNull);
      expect(root.get<int>('b'), isNull);
      expect(root.loader.loaded, isEmpty);
      expect(log, containsAll(['dispose b=2', 'dispose a=1']));

      await root.dispose();
    });

    test('unload and reload update the tree', () async {
      final root = Context();
      final log = <String>[];
      final fiber = root.load([
        LoaderEntry(id: 'a', plugin: _serviceFactory('a', log), config: 1),
      ]);
      await fiber.whenReady();

      await root.loader.unload('a');
      expect(root.get<int>('a'), isNull);
      expect(root.loader.entries, isEmpty);
      expect(log, ['dispose a=1']);

      await root.loader.apply([
        LoaderEntry(id: 'a', plugin: _serviceFactory('a', log), config: 2),
      ]);
      expect(root.get<int>('a'), 2);

      await root.loader.reload();
      expect(root.get<int>('a'), 2);
      expect(log.where((line) => line == 'dispose a=2'), hasLength(1));

      await root.dispose();
    });

    test('rejects duplicate ids', () async {
      final root = Context();
      final fiber = root.load([
        LoaderEntry(id: 'same', plugin: _serviceFactory('a', [])),
        LoaderEntry(id: 'same', plugin: _serviceFactory('b', [])),
      ]);

      await expectLater(fiber.whenReady(), throwsArgumentError);
      await root.dispose();
    });
  });
}
