import 'package:cordis_dt/cordis_dt.dart';

/// A plain service that does not extend [Service].
class Counter {
  Counter(this.label);

  final String label;
  int _value = 0;

  int get value => _value;

  int next() => ++_value;
}

/// Typed key: the type exists at compile time, the name at runtime.
const counterKey = ServiceKey<Counter>('counter');

/// Typed replacement for Cordis/JS `ctx.counter`.
extension CounterContext on Context {
  Counter get counter => requireService(counterKey);
}

class CounterPlugin extends Plugin {
  @override
  String get name => 'counter';

  @override
  void apply(Context ctx) {
    final counter = Counter('visits');
    ctx.provideService(counterKey, counter);

    // Effects are torn down in reverse order when the fiber is discarded.
    ctx.effect(() {
      ctx.logger.debug('counter ready');
      return () => ctx.logger.info(
            'counter disposed with ${counter.value} ${counter.label}',
          );
    }, 'counter.lifecycle');
  }
}

class Greeting {
  Greeting(this.message);

  final String message;
}

const greetingKey = EventKey<Greeting>('greeting');

class GreeterPlugin extends Plugin {
  @override
  String get name => 'greeter';

  @override
  List<String> get inject => ['counter'];

  @override
  void apply(Context ctx) {
    ctx.onEvent(greetingKey, (event) {
      ctx.logger.info('${event.message} #${ctx.counter.next()}');
    });
  }
}

Future<void> main() async {
  final root = Context()..logger.level = LoggerLevel.debug;

  // Exporters receive logs in real time, including during disposal.
  root.logger.exporter(FunctionLogExporter(print));

  final counter = root.plugin(CounterPlugin());
  final greeter = root.plugin(GreeterPlugin());

  try {
    // Wait for plugins to load and rethrow load errors.
    await Future.wait([counter.whenReady(), greeter.whenReady()]);

    root.emitEvent(greetingKey, Greeting('hello'));
    root.emitEvent(greetingKey, Greeting('good morning'));

    final effects = counter.getEffects().map((effect) => effect.label);
    print('active effects on counter: ${effects.join(', ')}');
  } finally {
    await root.dispose();
    print('final state: ${counter.state.name}');
  }
}
