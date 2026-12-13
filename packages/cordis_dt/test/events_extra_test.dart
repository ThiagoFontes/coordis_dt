import 'dart:async';

import 'package:cordis_dt/cordis_dt.dart';
import 'package:test/test.dart';

void main() {
  group('events extras', () {
    test('swallows async failures from emit and internal observers', () async {
      final root = Context();
      root.on('fire-and-forget', (args) async {
        throw StateError('listener failed');
      });
      root.on('internal/dispatch', (args) async {
        throw StateError('observer failed');
      });

      expect(() => root.emit('fire-and-forget', []), returnsNormally);
      await Future<void>.delayed(Duration.zero);
      await root.dispose();
    });

    test('regular listeners participate in a waterfall and stop it', () async {
      final root = Context();
      root.onWaterfall('mixed', (args, next) => next(args));
      root.on('mixed', (args) => 'plain result');

      expect(await root.waterfall('mixed', [1]), 'plain result');
      await root.dispose();
    });

    test('waterfall rejects next called more than once', () async {
      final root = Context();
      root.onWaterfall('twice', (args, next) async {
        await next(args);
        return next(args);
      });

      await expectLater(
        root.waterfall('twice', [1]),
        throwsA(
          isA<CordisError>().having(
            (error) => error.code,
            'code',
            CordisError.nextCalledMultipleTimes,
          ),
        ),
      );
      await root.dispose();
    });

    test('emit invokes waterfall listeners with a noop next', () async {
      final root = Context();
      final seen = <int>[];
      root.onWaterfall('raw', (args, next) {
        seen.add(args[0] as int);
        return next(<dynamic>[(args[0] as int) + 1]);
      });

      root.emit('raw', [1]);
      await Future<void>.delayed(Duration.zero);

      expect(seen, [1]);
      await root.dispose();
    });
  });
}
