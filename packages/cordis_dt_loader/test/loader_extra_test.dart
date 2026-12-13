import 'package:cordis_dt/cordis_dt.dart';
import 'package:cordis_dt_loader/cordis_dt_loader.dart';
import 'package:test/test.dart';

class _ProbePlugin extends Plugin {
  _ProbePlugin(this.log);

  final List<String> log;

  @override
  void apply(Context ctx) {
    ctx.onDispose(() => log.add('dispose'));
  }
}

PluginFactory _probeFactory(List<String> log) => (_) => _ProbePlugin(log);

void main() {
  group('loader extras', () {
    test('include updates the tree and LoaderPlugin exposes its service',
        () async {
      final root = Context();
      final log = <String>[];
      final factory = _probeFactory(log);
      final plugin = LoaderPlugin(
        entries: [
          LoaderEntry(id: 'a', plugin: factory, config: 1),
        ],
      );

      final fiber = root.plugin(plugin);
      await fiber.whenReady();

      expect(plugin.service, same(root.loader));
      expect(root.loader.loaded.keys, ['a']);

      await root.include([
        LoaderEntry(id: 'b', plugin: factory, config: 2),
      ]);

      expect(root.loader.loaded.keys, ['b']);
      expect(root.loader.entries.single.id, 'b');
      expect(log, ['dispose']);

      await root.dispose();
    });

    test('deep equality keeps configs stable and detects nested changes',
        () async {
      final root = Context();
      final log = <String>[];
      final factory = _probeFactory(log);

      Map<String, Object?> config(List<int> list) => {
            'list': list,
            'set': {1, 2},
            'nested': {'a': 1},
          };

      await root.load([
        LoaderEntry(id: 'x', plugin: factory, config: config([1, 2])),
      ]).whenReady();
      final first = root.loader['x']!.fiber;

      await root.loader.apply([
        LoaderEntry(id: 'x', plugin: factory, config: config([1, 2])),
      ]);
      expect(root.loader['x']!.fiber, same(first));

      await root.loader.apply([
        LoaderEntry(id: 'x', plugin: factory, config: config([1, 3])),
      ]);
      final listChanged = root.loader['x']!.fiber;
      expect(listChanged, isNot(same(first)));

      await root.loader.apply([
        LoaderEntry(
          id: 'x',
          plugin: factory,
          config: {
            'list': [1, 3],
            'set': {1, 2}
          },
        ),
      ]);
      final keyRemoved = root.loader['x']!.fiber;
      expect(keyRemoved, isNot(same(listChanged)));

      await root.loader.apply([
        LoaderEntry(
          id: 'x',
          plugin: factory,
          config: {
            'list': [1, 3],
            'set': {2, 3},
            'nested': {'a': 1}
          },
        ),
      ]);
      final setChanged = root.loader['x']!.fiber;
      expect(setChanged, isNot(same(keyRemoved)));

      await root.dispose();
    });

    test('unload removes one nested child and preserves its siblings',
        () async {
      final root = Context();
      final log = <String>[];
      final factory = _probeFactory(log);

      await root.load([
        LoaderEntry(
          id: 'parent',
          plugin: factory,
          config: 1,
          children: [
            LoaderEntry(id: 'first', plugin: factory, config: 2),
            LoaderEntry(id: 'second', plugin: factory, config: 3),
          ],
        ),
      ]).whenReady();

      await root.loader.unload('first');
      expect(root.loader.loaded.keys, ['parent', 'second']);
      expect(root.loader['first'], isNull);
      expect(root.loader['second'], isNotNull);
      expect(
        root.loader.entries.single.children.map((entry) => entry.id),
        ['second'],
      );
      expect(log, ['dispose']);

      await root.dispose();
    });

    test('unload removes nested entries and closed loader rejects apply',
        () async {
      final root = Context();
      final log = <String>[];
      final factory = _probeFactory(log);

      await root.load([
        LoaderEntry(
          id: 'parent',
          plugin: factory,
          config: 1,
          children: [
            LoaderEntry(id: 'child', plugin: factory, config: 2),
          ],
        ),
      ]).whenReady();

      await root.loader.unload('parent');
      expect(root.loader.loaded, isEmpty);
      expect(root.loader.entries, isEmpty);
      expect(log, ['dispose', 'dispose']);

      final loader = root.loader;
      await root.dispose();
      expect(
        () => loader.apply(const []),
        throwsA(
          isA<CordisError>().having(
            (error) => error.code,
            'code',
            CordisError.inactiveEffect,
          ),
        ),
      );
    });
  });
}
