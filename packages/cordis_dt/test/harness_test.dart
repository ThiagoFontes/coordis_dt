import 'dart:async';

import 'package:cordis_dt/cordis_dt.dart';
import 'package:test/test.dart';

typedef _Request = Map<String, Object?>;

const _requestKey = EventKey<_Request>('harness/request');

class _MiddlewarePlugin extends Plugin {
  _MiddlewarePlugin(this.name, this.log);

  @override
  final String name;
  final List<String> log;

  @override
  void apply(Context ctx) {
    ctx.onWaterfallEvent(_requestKey, (request, next) {
      log.add(name);
      final steps = (request['steps'] as List<String>?) ?? <String>[];
      request['steps'] = <String>[...steps, name];
      return next(request);
    });
  }
}

class _TerminalPlugin extends Plugin {
  _TerminalPlugin(this.log);

  final List<String> log;

  @override
  void apply(Context ctx) {
    ctx.onWaterfallEvent(_requestKey, (request, next) {
      log.add('terminal');
      request['done'] = true;
      return request;
    });
  }
}

class _OrderedPlugin extends Plugin {
  _OrderedPlugin(this.name, this.log);

  @override
  final String name;
  final List<String> log;

  @override
  void apply(Context ctx) {
    log.add(name);
  }
}

class _MutablePlugin extends Plugin {
  _MutablePlugin(this.log);

  final List<String> log;
  String model = 'base';

  @override
  List<String> get inject => ['bootstrap'];

  @override
  void apply(Context ctx) {
    log.add('apply:$model');
    ctx.provide('targetModel', model);
  }
}

class _BootstrapPlugin extends Plugin {
  _BootstrapPlugin(this.target);

  final _MutablePlugin target;

  @override
  void apply(Context ctx) {
    // Runs before the target, which is pending on "bootstrap".
    target.model = 'patched';
    ctx.provide('bootstrap', true);
  }
}

void main() {
  group('plugin harness', () {
    test('orders waterfall plugins and removes one cleanly', () async {
      final root = Context();
      final log = <String>[];

      final system = root.plugin(_MiddlewarePlugin('system', log));
      final tools = root.plugin(_MiddlewarePlugin('tools', log));
      final trace = root.plugin(_MiddlewarePlugin('trace', log));
      final terminal = root.plugin(_TerminalPlugin(log));

      await Future.wait([
        system.whenReady(),
        tools.whenReady(),
        trace.whenReady(),
        terminal.whenReady(),
      ]);

      final first = await root.waterfallEvent(_requestKey, <String, Object?>{
        'steps': <String>[],
      });
      expect(log, ['system', 'tools', 'trace', 'terminal']);
      expect(first['steps'], ['system', 'tools', 'trace']);
      expect(first['done'], isTrue);

      await trace.dispose();

      final second = await root.waterfallEvent(_requestKey, <String, Object?>{
        'steps': <String>[],
      });
      expect(log, [
        'system',
        'tools',
        'trace',
        'terminal',
        'system',
        'tools',
        'terminal'
      ]);
      expect(second['steps'], ['system', 'tools']);
      expect(second['done'], isTrue);

      await root.dispose();
    });

    test('applies independent plugins in registration order', () async {
      final root = Context();
      final log = <String>[];

      final first = root.plugin(_OrderedPlugin('first', log));
      final second = root.plugin(_OrderedPlugin('second', log));
      final third = root.plugin(_OrderedPlugin('third', log));

      await Future.wait([
        first.whenReady(),
        second.whenReady(),
        third.whenReady(),
      ]);

      expect(log, ['first', 'second', 'third']);
      await root.dispose();
    });

    test('one plugin mutates another before it runs', () async {
      final root = Context();
      final log = <String>[];
      final target = _MutablePlugin(log);

      final targetFiber = root.plugin(target);
      await Future<void>.delayed(Duration.zero);

      expect(targetFiber.state, FiberState.pending);
      expect(log, isEmpty);

      final bootstrap = root.plugin(_BootstrapPlugin(target));
      await bootstrap.whenReady();
      await targetFiber.whenReady();

      expect(target.model, 'patched');
      expect(log, ['apply:patched']);
      expect(root.get<String>('targetModel'), 'patched');

      await root.dispose();
    });
  });
}
