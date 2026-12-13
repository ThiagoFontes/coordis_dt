import 'package:cordis_dt/cordis_dt.dart';
import 'package:test/test.dart';

class _ExplodingConfig extends Config<int> {
  const _ExplodingConfig();

  @override
  int parse(Object? input) => throw StateError('boom');
}

void main() {
  group('logger extras', () {
    test('named loggers honor level, buffer size and formatting', () async {
      final root = Context();
      root.logger
        ..clear()
        ..bufferSize = 2
        ..level = LoggerLevel.debug;

      root.logger('api').warn('warned', [1]);
      root.logger('api').debug('debugged');
      root.logger.error(StateError('boom'));

      expect(root.logger.level, LoggerLevel.debug);
      expect(root.logger.bufferSize, 2);
      expect(root.logger.buffer, hasLength(2));
      expect(root.logger.buffer.first.toString(), contains('debugged'));
      expect(root.logger.buffer.last.toString(), contains('boom'));

      await root.dispose();
    });

    test('logs warnings through the root logger shortcut', () async {
      final root = Context();
      root.logger.warn('direct warning', [1]);

      expect(root.logger.buffer.single.toString(), contains('direct warning'));
      await root.dispose();
    });

    test('failing exporters do not break logging', () async {
      final root = Context();
      final dispose = root.logger.exporter(
        FunctionLogExporter((_) => throw StateError('exporter failed')),
      );

      root.logger.info('still logged');
      expect(root.logger.buffer.single.args.first, 'still logged');

      dispose();
      await root.dispose();
    });
  });

  group('reflection extras', () {
    test('covers typed access, provide, accessor, props and trace', () async {
      final root = Context();
      root.provide('answer', 42);

      expect(root.reflect.get('answer'), 42);
      expect(root.reflect.getTyped<int>('answer'), 42);
      expect(root.reflect.has('answer'), isTrue);
      expect(root.reflect.set('answer', 43), isTrue);
      expect(root.reflect.getTyped<int>('answer'), 43);
      expect(root.reflect.trace('same'), 'same');

      final dispose = root.reflect.provide('extra', 7) as Disposer;
      root.reflect.accessor(
        'computed',
        get: (ctx) => (ctx.get<int>('answer') ?? 0) * 2,
      );

      expect(root.reflect.props, containsAll(['answer', 'extra', 'computed']));
      expect(root.reflect.getTyped<int>('computed'), 86);

      dispose();
      expect(root.reflect.has('extra'), isFalse);

      await root.dispose();
    });
  });

  group('config extras', () {
    test('formats validation issues and wraps unexpected errors', () {
      expect(ConfigError(['first', 'second']).toString(), contains('- first'));
      expect(
        () => parseConfig(const _ExplodingConfig(), null),
        throwsA(isA<ConfigError>()),
      );
    });
  });
}
