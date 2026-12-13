import 'package:cordis_dt/cordis_dt.dart';
import 'package:test/test.dart';

class _ProvidesValue extends Plugin {
  @override
  void apply(Context ctx) => ctx.provide('value', 1);
}

class _ApplyCounter extends Plugin {
  _ApplyCounter(this.log);

  final List<String> log;

  @override
  void apply(Context ctx) {
    log.add('apply');
    ctx.provide('applications', log.length);
  }
}

class _GateProvider extends Plugin {
  _GateProvider(this.check);

  final bool Function() check;

  @override
  void apply(Context ctx) => ctx.provide('gate', true, check);
}

class _NoopPlugin extends Plugin {
  @override
  void apply(Context ctx) {}
}

class _GateConsumer extends Plugin {
  bool applied = false;

  @override
  List<String> get inject => ['gate'];

  @override
  void apply(Context ctx) {
    applied = true;
  }
}

class _AsyncEffectPlugin extends Plugin {
  _AsyncEffectPlugin(this.log);

  final List<String> log;

  @override
  void apply(Context ctx) {
    ctx.effect(() async {
      await Future<void>.delayed(Duration.zero);
      log.add('registered');
      return () async {
        await Future<void>.delayed(Duration.zero);
        log.add('cleanup');
      };
    }, 'async effect');
  }
}

class _ThrowingCleanupPlugin extends Plugin {
  @override
  void apply(Context ctx) {
    ctx.onDispose(() => throw StateError('cleanup failed'));
  }
}

class _InstanceUpdatePlugin extends Plugin {
  _InstanceUpdatePlugin(this.log);

  final List<String> log;
  int applications = 0;

  @override
  List<String> get inject => ['dependency'];

  @override
  void apply(Context ctx) {
    applications++;
    log.add('apply');
  }
}

class _ConditionalPlugin extends Plugin {
  _ConditionalPlugin(this.value);

  final int value;

  @override
  void apply(Context ctx) {
    if (value == 2) throw StateError('update failed');
    ctx.provide('conditional', value);
  }
}

Plugin _conditionalFactory(dynamic config) => _ConditionalPlugin(config as int);

class _DependentPlugin extends Plugin {
  _DependentPlugin(this.log);

  final List<String> log;

  @override
  List<String> get inject => ['resource'];

  @override
  void apply(Context ctx) {
    ctx.onDispose(() => log.add('dependent'));
  }
}

void main() {
  group('service error paths', () {
    test('requires existing services and rejects duplicate providers',
        () async {
      final root = Context();

      expect(
        () => root.require('missing'),
        throwsA(
          isA<CordisError>().having(
            (error) => error.code,
            'code',
            CordisError.serviceNotProvided,
          ),
        ),
      );

      root.provide('value', 1);
      expect(
        () => root.provide('value', 2),
        throwsA(
          isA<CordisError>().having(
            (error) => error.code,
            'code',
            CordisError.serviceExists,
          ),
        ),
      );
      expect(
        () => root.set('missing', 2),
        throwsA(
          isA<CordisError>().having(
            (error) => error.code,
            'code',
            CordisError.serviceNotProvided,
          ),
        ),
      );

      await root.dispose();
    });

    test('rejects foreign writes and read-only accessors', () async {
      final root = Context();
      final provider = root.plugin(_ProvidesValue());
      await provider.whenReady();

      expect(
        () => root.set('value', 2),
        throwsA(
          isA<CordisError>().having(
            (error) => error.code,
            'code',
            CordisError.foreignService,
          ),
        ),
      );

      var current = 1;
      root.accessor(
        'computed',
        get: (_) => current,
        set: (_, value) {
          current = value as int;
          return true;
        },
      );
      root.accessor('readonly', get: (_) => 1);

      expect(root.get<int>('computed'), 1);
      expect(root.set('computed', 2), isTrue);
      expect(root.get<int>('computed'), 2);
      expect(
        () => root.set('readonly', 2),
        throwsA(
          isA<CordisError>().having(
            (error) => error.code,
            'code',
            CordisError.readonlyService,
          ),
        ),
      );

      await root.dispose();
      expect(root.get<int>('computed'), isNull);
    });

    test('unavailable check predicates keep consumers pending', () async {
      for (final check in <bool Function()>[
        () => false,
        () => throw StateError('check failed'),
      ]) {
        final root = Context();
        final provider = root.plugin(_GateProvider(check));
        await provider.whenReady();

        final consumerPlugin = _GateConsumer();
        final consumer = root.plugin(consumerPlugin);
        await Future<void>.delayed(Duration.zero);

        expect(consumer.state, FiberState.pending);
        expect(consumerPlugin.applied, isFalse);

        await root.dispose();
      }
    });
  });

  group('context helpers', () {
    test('extend shares the store and inject waits for dependencies', () async {
      final root = Context();
      final child = root.extend();

      expect(child.root, same(root));
      expect(root.isRoot, isTrue);
      expect(child.isRoot, isFalse);
      expect(child.state, FiberState.active);

      child.provide('shared', 1);
      expect(root.get<int>('shared'), 1);

      var called = false;
      final fiber = root.inject(['shared'], (ctx) {
        called = true;
        expect(ctx.get<int>('shared'), 1);
      });
      await fiber.whenReady();

      expect(called, isTrue);
      await root.dispose();
    });

    test('restart reapplies a plugin and root cannot be updated', () async {
      final root = Context();
      final log = <String>[];
      final fiber = root.plugin(_ApplyCounter(log));

      await fiber.whenReady();
      expect(root.get<int>('applications'), 1);
      expect(log, ['apply']);

      await fiber.restart();
      expect(root.get<int>('applications'), 2);
      expect(log, ['apply', 'apply']);

      await expectLater(
        root.fiber.update(1),
        throwsA(
          isA<CordisError>().having(
            (error) => error.code,
            'code',
            CordisError.rootUpdate,
          ),
        ),
      );
      await root.dispose();
    });

    test('rejects invalid plugin arguments', () async {
      final root = Context();

      expect(
        () => root.plugin(42),
        throwsA(
          isA<CordisError>().having(
            (error) => error.code,
            'code',
            CordisError.invalidPlugin,
          ),
        ),
      );
      expect(
        () => root.plugin(_ProvidesValue(), {'invalid': true}),
        throwsArgumentError,
      );

      await root.dispose();
    });
  });

  group('effect and update paths', () {
    test('supports async effects and their async cleanup', () async {
      final root = Context();
      final log = <String>[];
      final fiber = root.plugin(_AsyncEffectPlugin(log));

      await fiber.whenReady();
      await fiber.dispose();

      expect(log, ['registered', 'cleanup']);
      await root.dispose();
    });

    test('records cleanup failures during fiber disposal', () async {
      final root = Context();
      final fiber = root.plugin(_ThrowingCleanupPlugin());
      await fiber.whenReady();

      await fiber.dispose();
      expect(fiber.state, FiberState.disposed);
      expect(fiber.error, isA<StateError>());
      expect(
        root.logger.buffer.any(
          (record) =>
              record.level == LoggerLevel.error &&
              record.toString().contains('cleanup failed'),
        ),
        isTrue,
      );
      await root.dispose();
    });

    test('updates plugin instances and revalidates inject', () async {
      final root = Context();
      final log = <String>[];
      final plugin = _InstanceUpdatePlugin(log);
      root.provide('dependency', true);

      final fiber = root.plugin(plugin);
      await fiber.whenReady();
      expect(plugin.applications, 1);

      await fiber.update(null);
      expect(plugin.applications, 2);
      expect(log, ['apply', 'apply']);

      await root.dispose();
    });

    test('update rethrows plugin load errors', () async {
      final root = Context();
      final fiber = root.plugin(_conditionalFactory, 1);

      await fiber.whenReady();
      expect(root.get<int>('conditional'), 1);

      await expectLater(fiber.update(2), throwsStateError);
      expect(fiber.state, FiberState.failed);

      await root.dispose();
    });

    test('a direct provider disposer waits for active dependents', () async {
      final root = Context();
      final log = <String>[];
      final dispose = root.provide('resource', true) as Disposer;

      final fiber = root.plugin(_DependentPlugin(log));
      await fiber.whenReady();

      await dispose();
      expect(log, ['dependent']);

      await root.dispose();
    });

    test('root disposal logs cleanup failures and completes', () async {
      final root = Context();
      root.onDispose(() => throw StateError('root cleanup failed'));

      await root.dispose();
      expect(root.state, FiberState.disposed);
      expect(
        root.logger.buffer.any(
          (record) =>
              record.level == LoggerLevel.error &&
              record.toString().contains('root cleanup failed'),
        ),
        isTrue,
      );
    });

    test('onSet prepend changes interceptor order', () async {
      final root = Context();
      final order = <String>[];
      root.provide('value', 1);

      root.onSet((ctx, name, value, next) {
        order.add('first');
        return next();
      });
      root.onSet((ctx, name, value, next) {
        order.add('prepend');
        return next();
      }, prepend: true);

      root.set('value', 2);
      expect(order, ['prepend', 'first']);

      await root.dispose();
    });
  });

  group('registry extras', () {
    test('exposes counters and tracks active runtimes', () async {
      final root = Context();
      final plugin = _NoopPlugin();
      final first = root.plugin(plugin);
      final second = root.plugin(plugin);

      await Future.wait([first.whenReady(), second.whenReady()]);

      final runtime = root.registry.get(plugin)!;
      expect(root.registry.size, 1);
      expect(root.registry.values, [runtime]);
      expect(root.registry.entries.single.key, same(plugin));
      expect(root.registry.counter, greaterThanOrEqualTo(2));
      expect(runtime.size, 2);
      expect(runtime.isActive, isTrue);

      await first.dispose();
      expect(runtime.size, 1);
      expect(runtime.isActive, isTrue);

      await second.dispose();
      expect(runtime.isActive, isFalse);
      expect(root.registry.has(plugin), isFalse);

      await root.dispose();
    });
  });

  group('diagnostic formatting', () {
    test('formats errors and nested effect metadata', () {
      expect(
        const CordisError('E_TEST', 'message').toString(),
        'CordisError(E_TEST): message',
      );
      expect(
        ParallelEventError('custom', [StateError('a'), StateError('b')])
            .toString(),
        'ParallelEventError("custom"): 2 listener(s) failed',
      );
      expect(
        const EffectMeta('root', [EffectMeta('child')]).toString(),
        'root(child)',
      );
      expect(const EffectMeta('leaf').toString(), 'leaf');
    });
  });
}
