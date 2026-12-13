import 'dart:async';

import 'package:cordis_dt/cordis_dt.dart';
import 'package:test/test.dart';

void main() {
  group('typed API extras', () {
    test('provides typed services and supports persistent accessors', () async {
      final root = Context();
      const valueKey = ServiceKey<String>('typed/value');

      final dispose = root.provideService(valueKey, 'hello');
      expect(root.requireService(valueKey), 'hello');

      root.accessor(
        'typed/accessor',
        get: (ctx) => '${ctx.require<String>('typed/value')}!',
      );
      expect(root.get<String>('typed/accessor'), 'hello!');

      if (dispose is Disposer) dispose();
      expect(root.hasService(valueKey), isFalse);
      await root.dispose();
    });

    test('onceEvent, onceWaterfall and typed dispatch modes', () async {
      final root = Context();

      const pingKey = EventKey<String>('typed/ping');
      const numberKey = EventKey<int>('typed/number');
      const queryKey = EventKey<String>('typed/query');
      const waterfallKey = EventKey<int>('typed/waterfall');

      var onceCalls = 0;
      root.onceEvent(pingKey, (_) => onceCalls++);
      root.emitEvent(pingKey, 'first');
      root.emitEvent(pingKey, 'second');
      expect(onceCalls, 1);

      root.onceWaterfall(waterfallKey.name, (args, next) {
        return next(<dynamic>[(args[0] as int) + 1]);
      });
      expect(await root.waterfallEvent(waterfallKey, 1), 2);
      expect(await root.waterfallEvent(waterfallKey, 1), 1);

      final parallelSeen = <int>[];
      root.onEvent(numberKey, (value) async {
        await Future<void>.delayed(Duration.zero);
        parallelSeen.add(value);
      });
      root.onEvent(numberKey, (value) async {
        await Future<void>.delayed(Duration.zero);
        parallelSeen.add(value + 1);
      });
      await root.parallelEvent(numberKey, 10);
      expect(parallelSeen.toSet(), {10, 11});

      root.on(queryKey.name, (args) {
        return switch (args[0]) {
          'bail' => 'bailed',
          'serial' => 'serialized',
          _ => null,
        };
      });
      expect(await root.bailEvent(queryKey, 'bail'), 'bailed');
      expect(await root.serialEvent(queryKey, 'serial'), 'serialized');
      expect(await root.serialEvent(queryKey, 'none'), isNull);

      await root.dispose();
    });
  });
}
