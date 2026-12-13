import 'dart:async';

import 'package:test/test.dart';

import 'package:cordis_dt/cordis_dt.dart';

class _ValueService extends Service {
  _ValueService(Context ctx) : super(ctx, 'value');
}

class _Provider extends Plugin {
  _Provider(this.name, this.value);

  final String name;
  final Object? value;

  @override
  void apply(Context ctx) {
    ctx.provide(name, value);
  }
}

class _LazyProvider extends Plugin {
  _LazyProvider(this.gate, this.value);

  final Completer<void> gate;
  final Object? value;

  @override
  Future<void> apply(Context ctx) async {
    await gate.future;
    ctx.provide('value', value);
  }
}

class _Consumer extends Plugin {
  _Consumer(this.service);

  final String service;
  Object? value;

  @override
  List<String> get inject => [service];

  @override
  void apply(Context ctx) {
    value = ctx.get(service);
  }
}

class _CleanupPlugin extends Plugin {
  _CleanupPlugin(this.log);

  final List<String> log;

  @override
  void apply(Context ctx) {
    ctx.provide('cleanup', true);
    ctx.on('ping', (args) => log.add('ping'));
    ctx.onDispose(() => log.add('sync'));
    ctx.onDispose(() async {
      await Future<void>.delayed(const Duration(milliseconds: 5));
      log.add('async');
    });
  }
}

class _ThrowingPlugin extends Plugin {
  @override
  void apply(Context ctx) {
    throw StateError('boom');
  }
}

class _ValuePlugin extends Plugin {
  _ValuePlugin(this.value);

  final int value;

  @override
  void apply(Context ctx) {
    ctx.provide('value', value);
  }
}

class _InterceptorPlugin extends Plugin {
  @override
  void apply(Context ctx) {
    ctx.provide('value', 1);
    ctx.onGet((ctx, name, next) => next());
    ctx.onSet((ctx, name, value, next) => false);
  }
}

Plugin _valueFactory(dynamic config) => _ValuePlugin(config as int);

void main() {
  group('services', () {
    test('provide/get/set and LIFO disposal', () async {
      final ctx = Context();
      final log = <String>[];

      ctx.onDispose(() => log.add('first'));
      ctx.onDispose(() async {
        await Future<void>.delayed(const Duration(milliseconds: 5));
        log.add('second');
      });
      ctx.provide('answer', 42);

      expect(ctx.get<int>('answer'), 42);
      ctx.set('answer', 43);
      expect(ctx.get<int>('answer'), 43);

      await ctx.dispose();

      expect(ctx.get<int>('answer'), isNull);
      expect(log, ['second', 'first']);
    });

    test('Service registers itself', () async {
      final ctx = Context();
      final service = _ValueService(ctx);

      expect(ctx.get<_ValueService>('value'), same(service));

      await ctx.dispose();
      expect(ctx.get<_ValueService>('value'), isNull);
    });

    test('isolated contexts override services without leaking', () async {
      final ctx = Context();
      ctx.provide('value', 'root');

      final isolated = ctx.isolate('value');
      isolated.provide('value', 'child');

      expect(ctx.get<String>('value'), 'root');
      expect(isolated.get<String>('value'), 'child');
      expect(ctx.get<String>('value'), 'root');
    });

    test('onGet and onSet intercept service access', () async {
      final ctx = Context();
      ctx.provide('value', 1);
      final log = <String>[];

      final offGet = ctx.onGet((ctx, name, next) {
        final value = next();
        log.add('get $name=$value');
        return name == 'virtual' ? 'generated' : value;
      });
      final offSet = ctx.onSet((ctx, name, value, next) {
        if (name == 'value' && value == 0) return false;
        log.add('set $name=$value');
        return next();
      });

      expect(ctx.get<String>('virtual'), 'generated');
      expect(ctx.get<int>('value'), 1);
      expect(ctx.set('value', 2), isTrue);
      expect(log, ['get virtual=null', 'get value=1', 'set value=2']);
      expect(ctx.get<int>('value'), 2);
      expect(ctx.set('value', 0), isFalse);
      expect(ctx.get<int>('value'), 2);

      offGet();
      offSet();
      expect(ctx.get<String>('virtual'), isNull);

      await ctx.dispose();
    });

    test('onGet prepends and rejects multiple next calls', () async {
      final ctx = Context();
      ctx.provide('value', 1);
      final order = <String>[];

      final off = ctx.onGet((ctx, name, next) {
        order.add('first');
        return next();
      });
      final offPrepend = ctx.onGet((ctx, name, next) {
        order.add('prepend');
        return next();
      }, prepend: true);

      expect(ctx.get<int>('value'), 1);
      expect(order, ['prepend', 'first']);
      off();
      offPrepend();

      final offBad = ctx.onGet((ctx, name, next) {
        next();
        return next();
      });
      expect(
        () => ctx.get<int>('value'),
        throwsA(
          isA<CordisError>().having(
            (error) => error.code,
            'code',
            CordisError.nextCalledMultipleTimes,
          ),
        ),
      );
      offBad();

      await ctx.dispose();
    });

    test('service interceptors are disposed with their fiber', () async {
      final root = Context();
      final fiber = root.plugin(_InterceptorPlugin());

      await fiber.whenReady();
      expect(root.set('value', 9), isFalse);
      expect(root.get<int>('value'), 1);

      await fiber.dispose();
      root.provide('value', 1);
      expect(root.set('value', 9), isTrue);
      expect(root.get<int>('value'), 9);
    });
  });

  group('plugins and fibers', () {
    test('a fiber waits for its injected service', () async {
      final root = Context();
      final gate = Completer<void>();
      final provider = root.plugin(_LazyProvider(gate, 7));
      final consumerPlugin = _Consumer('value');
      final consumer = root.plugin(consumerPlugin);

      await Future<void>.delayed(Duration.zero);
      expect(consumer.state, isIn([FiberState.pending, FiberState.loading]));
      expect(consumerPlugin.value, isNull);

      gate.complete();
      await provider.whenReady();
      await consumer.whenReady();

      expect(provider.state, FiberState.active);
      expect(consumer.state, FiberState.active);
      expect(consumerPlugin.value, 7);

      await provider.dispose();
      await consumer.whenReady();

      expect(consumer.state, FiberState.pending);
      expect(consumerPlugin.value, 7);
    });

    test('disposal removes services, listeners and effects in reverse order',
        () async {
      final root = Context();
      final log = <String>[];
      final fiber = root.plugin(_CleanupPlugin(log));

      await fiber.whenReady();
      expect(root.get<bool>('cleanup'), isTrue);

      root.emit('ping');
      expect(log, ['ping']);

      await fiber.dispose();

      expect(root.get<bool>('cleanup'), isNull);
      root.emit('ping');
      expect(log, ['ping', 'async', 'sync']);
      expect(fiber.state, FiberState.disposed);
    });

    test('an inject access without declaration fails', () async {
      final root = Context();
      root.provide('secret', 1);

      final fiber = root.plugin(
        _ConsumerOfUndeclared(),
      );

      await expectLater(fiber.whenReady(), throwsA(isA<CordisError>()));
      expect(fiber.state, FiberState.failed);
      expect(fiber.error, isA<CordisError>());
    });

    test('load errors mark the fiber as failed', () async {
      final root = Context();
      final fiber = root.plugin(_ThrowingPlugin());

      await expectLater(fiber.whenReady(), throwsStateError);
      expect(fiber.state, FiberState.failed);
    });

    test('nested plugins are disposed with their parent', () async {
      final root = Context();
      final plugin = _ParentPlugin();
      final parent = root.plugin(plugin);

      await parent.whenReady();
      final child = plugin.child;
      expect(child, isNotNull);
      expect(child!.state, FiberState.active);

      await parent.dispose();
      expect(child.state, FiberState.disposed);
    });

    test('update rebuilds a factory plugin with new config', () async {
      final root = Context();
      final fiber = root.plugin(_valueFactory, 1);

      await fiber.whenReady();
      expect(root.get<int>('value'), 1);

      await fiber.update(2);
      expect(root.get<int>('value'), 2);
    });

    test('plugins can isolate a service from the root context', () async {
      final root = Context();
      root.provide('name', 'root');

      final plugin = _IsolatedPlugin();
      final fiber = root.plugin(plugin);

      await fiber.whenReady();
      expect(plugin.value, 'isolated');
      expect(root.get<String>('name'), 'root');

      await fiber.dispose();
      expect(root.get<String>('name'), 'root');
    });

    test('providers outlive their dependents during disposal', () async {
      final root = Context();
      final log = <String>[];

      final provider = root.plugin(_LogProvider(log));
      final consumer = root.plugin(_LogConsumer('resource', log));

      await provider.whenReady();
      await consumer.whenReady();

      await provider.dispose();
      await consumer.whenReady();

      expect(log, ['consumer', 'provider']);
      expect(consumer.state, FiberState.pending);
    });

    test('root disposal tears down every plugin', () async {
      final root = Context();
      final a = root.plugin(_Provider('a', 1));
      final b = root.plugin(_Provider('b', 2));

      await a.whenReady();
      await b.whenReady();
      expect(root.get<int>('a'), 1);
      expect(root.get<int>('b'), 2);

      await root.dispose();
      expect(a.state, FiberState.disposed);
      expect(b.state, FiberState.disposed);
      expect(root.get<int>('a'), isNull);
      expect(root.get<int>('b'), isNull);
    });
  });

  group('events', () {
    test('emit, prepend and once', () async {
      final ctx = Context();
      final log = <String>[];

      ctx.on('event', (args) => log.add('normal:${args[0]}'));
      ctx.on('event', (args) => log.add('prepend:${args[0]}'), prepend: true);
      ctx.once('event', (args) => log.add('once:${args[0]}'));

      ctx.emit('event', [1]);
      ctx.emit('event', [2]);

      expect(log, [
        'prepend:1',
        'normal:1',
        'once:1',
        'prepend:2',
        'normal:2',
      ]);
    });

    test('bail and serial return the first non-null result', () async {
      final ctx = Context();
      final log = <String>[];

      ctx.on('serial', (args) async {
        await Future<void>.delayed(const Duration(milliseconds: 2));
        log.add('first');
        return null;
      });
      ctx.on('serial', (args) {
        log.add('second');
        return 'answer';
      });
      ctx.on('serial', (args) {
        log.add('third');
        return 'ignored';
      });

      expect(await ctx.serial('serial'), 'answer');
      expect(await ctx.bail('serial'), 'answer');
      expect(log, ['first', 'second', 'first', 'second']);
    });

    test('parallel runs every listener and aggregates errors', () async {
      final ctx = Context();
      var completed = 0;

      ctx.on('parallel', (args) async {
        await Future<void>.delayed(const Duration(milliseconds: 2));
        completed++;
      });
      ctx.on('parallel', (args) {
        completed++;
        throw StateError('listener failed');
      });

      await expectLater(
        ctx.parallel('parallel'),
        throwsA(isA<ParallelEventError>()),
      );
      expect(completed, 2);
    });

    test('waterfall propagates arguments and supports short-circuiting',
        () async {
      final ctx = Context();
      final log = <String>[];

      ctx.onWaterfall('pipeline', (args, next) async {
        log.add('a:${args[0]}');
        final result = await next([args[0] + 1]);
        log.add('a:after');
        return result;
      });
      ctx.onWaterfall('pipeline', (args, next) {
        log.add('b:${args[0]}');
        return next([args[0] * 10]);
      });
      ctx.onWaterfall('pipeline', (args, next) {
        log.add('c:${args[0]}');
        return args[0];
      });
      ctx.on('pipeline', (args) => log.add('never'));

      expect(await ctx.waterfall('pipeline', [1]), 20);
      expect(log, ['a:1', 'b:2', 'c:20', 'a:after']);
    });

    test('a listener that does not call next stops the waterfall', () async {
      final ctx = Context();
      final log = <String>[];

      ctx.onWaterfall('stop', (args, next) => 'stopped');
      ctx.on('stop', (args) => log.add('not reached'));

      expect(await ctx.waterfall('stop', [1]), 'stopped');
      expect(log, isEmpty);
    });
  });

  group('typed API', () {
    test('ServiceKey and extensions provide static typing', () async {
      final root = Context();
      const valueKey = ServiceKey<int>('value');
      final fiber = root.plugin(_Provider('value', 1));

      await fiber.whenReady();

      expect(root.service(valueKey), 1);
      expect(root.requireService(valueKey), 1);
      expect(root.hasService(valueKey), isTrue);
      expect(root.service(const ServiceKey<String>('other')), isNull);
    });

    test('EventKey and extensions dispatch typed payloads', () async {
      final root = Context();
      const pingKey = EventKey<String>('ping');
      const numberKey = EventKey<int>('number');
      final received = <String>[];

      root.onEvent(pingKey, received.add);
      root.emitEvent(pingKey, 'hello');
      expect(received, ['hello']);

      root.onWaterfallEvent(
          numberKey, (value, next) async => await next(value + 1));
      root.onWaterfallEvent(numberKey, (value, next) => value * 2);
      expect(await root.waterfallEvent(numberKey, 1), 4);
      expect(await root.waterfallEvent(const EventKey<int>('empty'), 3), 3);
    });
  });

  group('logger', () {
    test('buffers, filters and exports messages', () async {
      final root = Context();
      final exported = <LogMessage>[];
      final dispose = root.logger.exporter(
        FunctionLogExporter(exported.add),
      );

      root.logger.level = LoggerLevel.debug;
      root.logger('test').info('hello', ['world']);
      root.logger.debug('debug message');

      expect(root.logger.buffer, hasLength(2));
      expect(exported, hasLength(2));
      expect(exported.first.name, 'test');
      expect(exported.first.args, ['hello', 'world']);

      root.logger.level = LoggerLevel.error;
      root.logger.info('ignored');
      expect(root.logger.buffer, hasLength(2));

      dispose();
      root.logger.error('still buffered');
      expect(root.logger.buffer, hasLength(3));
      expect(exported, hasLength(2));
    });
  });

  group('registry and reflection', () {
    test('exposes runtimes and can delete plugins', () async {
      final root = Context();
      final plugin = _Provider('value', 1);
      final fiber = root.plugin(plugin);

      await fiber.whenReady();

      expect(root.registry.size, 1);
      expect(root.registry.has(plugin), isTrue);
      expect(root.registry.get(plugin)!.fibers, [fiber]);
      expect(root.registry.keys, contains(plugin));

      expect(root.reflect.get('value'), 1);
      expect(root.reflect.props, contains('value'));

      fiber.ctx.reflect.set('value', 2);
      expect(root.reflect.get('value'), 2);

      await root.registry.delete(plugin);
      expect(root.registry.size, 0);
      expect(root.get('value'), isNull);
      expect(fiber.state, FiberState.disposed);
    });
  });

  group('intercept and config', () {
    test('intercepts are ordered from root to leaf', () {
      final root = Context();
      final first = root.intercept('db', {'host': 'a'});
      final second = first.intercept('db', {'port': 1});

      expect(second.intercepts<Map<String, Object?>>('db'), [
        {'host': 'a'},
        {'port': 1},
      ]);
      expect(second.interceptOf<Map<String, Object?>>('db'), {'port': 1});
      expect(root.interceptOf<Map<String, Object?>>('db'), isNull);
      expect(
        second.interceptMerged<Map<String, Object?>>(
          'db',
          (values) => values.fold(<String, Object?>{}, (a, b) => {...a, ...b}),
        ),
        {'host': 'a', 'port': 1},
      );
    });

    test('manual config schemas validate without code generation', () {
      expect(
          parseConfig(const _ServerConfig(), {'port': 8080}), {'port': 8080});
      expect(
        () => parseConfig(const _ServerConfig(), {'port': 'nope'}),
        throwsA(isA<ConfigError>()),
      );
      expect(
        () => parseConfig(const _ServerConfig(), 'nope'),
        throwsA(isA<ConfigError>()),
      );
    });
  });

  group('diagnostics', () {
    test('exposes effect labels', () async {
      final root = Context();
      final fiber = root.plugin(_EffectsPlugin());

      await fiber.whenReady();
      expect(
        fiber.getEffects().map((effect) => effect.label),
        containsAll(['service', 'timer']),
      );
    });

    test('emits internal config, commit and update events', () async {
      final root = Context();
      final events = <String>[];

      root.on('internal/config', (args) => events.add('config'));
      root.on('internal/commit', (args) => events.add('commit'));
      root.on('internal/update', (args) => events.add('update'));

      final fiber = root.plugin(_valueFactory, 1);
      await fiber.whenReady();
      await fiber.update(2);

      expect(events, containsAll(['config', 'commit', 'update']));
    });

    test('emits internal lifecycle and dispatch events', () async {
      final root = Context();
      final events = <String>[];

      root.on('internal/plugin', (args) => events.add('plugin'));
      root.on('internal/status', (args) => events.add('status'));
      root.on('internal/service', (args) => events.add('service:${args[0]}'));
      root.on('internal/listener', (args) => events.add('listener:${args[0]}'));
      root.on('internal/dispatch', (args) => events.add('dispatch:${args[1]}'));

      final fiber = root.plugin(_Provider('value', 1));
      await fiber.whenReady();
      root.on('custom', (args) {});
      root.emit('custom');

      expect(
        events,
        containsAll([
          'plugin',
          'status',
          'service:value',
          'listener:custom',
          'dispatch:custom',
        ]),
      );
    });
  });
}

class _ConsumerOfUndeclared extends Plugin {
  @override
  void apply(Context ctx) {
    ctx.get('secret');
  }
}

class _ChildPlugin extends Plugin {
  @override
  void apply(Context ctx) {}
}

class _ParentPlugin extends Plugin {
  Fiber? child;

  @override
  void apply(Context ctx) {
    child = ctx.plugin(_ChildPlugin());
  }
}

class _IsolatedPlugin extends Plugin {
  Object? value;

  @override
  void apply(Context ctx) {
    final isolated = ctx.isolate('name');
    isolated.provide('name', 'isolated');
    value = isolated.get<String>('name');
  }
}

class _LogProvider extends Plugin {
  _LogProvider(this.log);

  final List<String> log;

  @override
  void apply(Context ctx) {
    ctx.provide('resource', true);
    ctx.onDispose(() => log.add('provider'));
  }
}

class _LogConsumer extends Plugin {
  _LogConsumer(this.service, this.log);

  final String service;
  final List<String> log;

  @override
  List<String> get inject => [service];

  @override
  void apply(Context ctx) {
    ctx.onDispose(() => log.add('consumer'));
  }
}

class _ServerConfig extends Config<Map<String, Object?>> {
  const _ServerConfig();

  @override
  Map<String, Object?> parse(Object? input) {
    if (input is! Map) {
      throw ConfigError(['expected an object']);
    }
    final port = input['port'];
    if (port is! int) {
      throw ConfigError(['port must be an int']);
    }
    return {'port': port};
  }
}

class _EffectsPlugin extends Plugin {
  @override
  void apply(Context ctx) {
    ctx.effect(() => () {}, 'service');
    ctx.effect(() => () {}, 'timer');
  }
}
