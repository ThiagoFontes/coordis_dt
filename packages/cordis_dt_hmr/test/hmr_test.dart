import 'dart:async';
import 'dart:io';

import 'package:cordis_dt/cordis_dt.dart';
import 'package:cordis_dt_hmr/cordis_dt_hmr.dart';
import 'package:test/test.dart';

void main() {
  group('hmr', () {
    late Directory temp;
    late Context root;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('cordis_dt_hmr_');
      root = Context();
      final fiber = root.useHmr();
      await fiber.whenReady();
    });

    tearDown(() async {
      await root.dispose();
      await temp.delete(recursive: true);
    });

    test('manual notify reaches every watcher', () async {
      final batches = <Set<String>>[];
      root.hmr.watch('/a', (paths) => batches.add(paths));
      root.hmr.watch('/b', (paths) => batches.add(paths));

      await root.hmr.notify(['/a/file.dart']);

      expect(batches, [
        {'/a/file.dart'},
        {'/a/file.dart'},
      ]);
      expect(root.hmr.paths, ['/a', '/b']);
    });

    test('watches a directory and can stop watching', () async {
      final file = File('${temp.path}/config.json')..writeAsStringSync('{}');
      final changes = <Set<String>>[];
      final dispose = root.hmr.watch(
        temp.path,
        (paths) => changes.add(paths),
        debounce: const Duration(milliseconds: 10),
      );

      file.writeAsStringSync('{"value": 1}');
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(changes, isNotEmpty);

      dispose();
      final count = changes.length;
      file.writeAsStringSync('{"value": 2}');
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(changes.length, count);
    });

    test('notifies the path when the watcher fails', () async {
      final file = File('${temp.path}/config.json')..writeAsStringSync('{}');
      final batches = <Set<String>>[];

      final dispose = IOOverrides.runZoned(
        () => root.hmr.watch(
          file.path,
          batches.add,
          debounce: const Duration(milliseconds: 10),
        ),
        fsWatch: (path, events, recursive) => Stream<FileSystemEvent>.error(
          FileSystemException('watcher failed', path),
        ),
      );

      await Future<void>.delayed(const Duration(milliseconds: 100));

      expect(batches, [
        {file.path},
      ]);
      dispose();
    });

    test('notify after disposal is a no-op', () async {
      var calls = 0;
      final dispose = root.hmr.watch('/x', (_) => calls++);
      dispose();

      await root.hmr.notify(['/x']);
      expect(calls, 0);
    });

    test('watchFile shortcut delegates and removes its watcher', () async {
      final batches = <Set<String>>[];
      final path = '${temp.path}/virtual.dart';
      final dispose = root.watchFile(path, batches.add);

      await root.hmr.notify(['$path/changed']);
      expect(batches, [
        {'$path/changed'},
      ]);
      expect(root.hmr.paths, [path]);

      dispose();
      await root.hmr.notify(['$path/ignored']);
      expect(batches, hasLength(1));
      expect(root.hmr.paths, isEmpty);
    });
  });
}
