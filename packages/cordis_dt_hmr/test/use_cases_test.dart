import 'dart:async';
import 'dart:io';

import 'package:cordis_dt/cordis_dt.dart';
import 'package:cordis_dt_hmr/cordis_dt_hmr.dart';
import 'package:test/test.dart';

class _SlowStartupPlugin extends Plugin {
  final started = Completer<void>();
  final release = Completer<void>();
  int cleanups = 0;

  @override
  Future<void> apply(Context ctx) async {
    ctx.onDispose(() => cleanups++);
    started.complete();
    await release.future;
  }
}

void main() {
  test('shutdown while an async plugin is still starting', () async {
    final root = Context();
    addTearDown(root.dispose);

    final plugin = _SlowStartupPlugin();
    final fiber = root.plugin(plugin);

    await plugin.started.future.timeout(const Duration(seconds: 2));
    final disposing = fiber.dispose();
    await Future<void>.delayed(Duration.zero);
    plugin.release.complete();
    await disposing.timeout(const Duration(seconds: 2));

    expect(plugin.cleanups, 1);
    expect(fiber.state, FiberState.disposed);
  });

  test('rebuilds again when files change during a slow rebuild', () async {
    final temp = await Directory.systemTemp.createTemp('cordis_dt_use_case_');
    final root = Context();
    addTearDown(() async {
      await root.dispose();
      await temp.delete(recursive: true);
    });
    await root.useHmr().whenReady();

    final file = File('${temp.path}/config.json')..writeAsStringSync('{}');
    final firstStarted = Completer<void>();
    final release = Completer<void>();
    final batches = <Set<String>>[];
    var calls = 0;

    final dispose = root.hmr.watch(
      temp.path,
      (paths) async {
        batches.add(paths);
        calls++;
        if (calls == 1) {
          firstStarted.complete();
          await release.future;
        }
      },
      debounce: const Duration(milliseconds: 10),
    );

    file.writeAsStringSync('{"value": 1}');
    await firstStarted.future.timeout(const Duration(seconds: 3));

    file.writeAsStringSync('{"value": 2}');
    await Future<void>.delayed(const Duration(milliseconds: 300));
    release.complete();

    final deadline = DateTime.now().add(const Duration(seconds: 3));
    while (batches.length < 2 && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }

    expect(batches.length, greaterThanOrEqualTo(2));
    expect(batches.last.any((path) => path.contains('config.json')), isTrue);

    await dispose();
  });
}
