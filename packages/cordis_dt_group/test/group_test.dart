import 'package:cordis_dt/cordis_dt.dart';
import 'package:cordis_dt_group/cordis_dt_group.dart';
import 'package:test/test.dart';

class _VisitedPlugin extends Plugin {
  _VisitedPlugin(this.name, this.log);

  final String name;
  final List<String> log;

  @override
  void apply(Context ctx) {
    ctx.provide(name, name);
    ctx.onDispose(() => log.add(name));
  }
}

void main() {
  group('group', () {
    test('loads children and disposes them together', () async {
      final root = Context();
      final log = <String>[];
      final fiber = root.group([
        GroupEntry(plugin: _VisitedPlugin('a', log), id: 'a'),
        GroupEntry(plugin: _VisitedPlugin('b', log), id: 'b'),
        GroupEntry(
          plugin: GroupPlugin(
            name: 'nested',
            entries: [GroupEntry(plugin: _VisitedPlugin('c', log), id: 'c')],
          ),
          id: 'nested',
        ),
        GroupEntry(
            plugin: _VisitedPlugin('off', log), id: 'off', disabled: true),
      ], name: 'group');

      await fiber.whenReady();

      expect(fiber.name, 'group');
      expect(root.get<String>('a'), 'a');
      expect(root.get<String>('b'), 'b');
      expect(root.get<String>('c'), 'c');
      expect(root.get<String>('off'), isNull);

      await fiber.dispose();

      expect(root.get<String>('a'), isNull);
      expect(root.get<String>('b'), isNull);
      expect(root.get<String>('c'), isNull);
      expect(log, containsAll(['a', 'b', 'c']));
      await root.dispose();
    });

    test('a group can carry a factory entry with config', () async {
      final root = Context();
      final fiber = root.group([
        GroupEntry(plugin: _valueFactory, config: 42, id: 'value'),
      ]);

      await fiber.whenReady();
      expect(root.get<int>('value'), 42);
      await root.dispose();
    });
  });
}

class _ValuePlugin extends Plugin {
  _ValuePlugin(this.value);

  final int value;

  @override
  void apply(Context ctx) {
    ctx.provide('value', value);
  }
}

Plugin _valueFactory(dynamic config) => _ValuePlugin(config as int);
