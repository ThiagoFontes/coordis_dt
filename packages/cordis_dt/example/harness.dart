import 'package:cordis_dt/cordis_dt.dart';

/// Shared payload for the plugin pipeline.
typedef HarnessRequest = Map<String, Object?>;

const requestKey = EventKey<HarnessRequest>('harness/request');

void mark(HarnessRequest request, String step) {
  final steps = (request['steps'] as List<String>?) ?? <String>[];
  request['steps'] = <String>[...steps, step];
}

/// First plugin in the pipeline: prepares the system prompt.
class SystemPlugin extends Plugin {
  @override
  String get name => 'system';

  @override
  void apply(Context ctx) {
    ctx.onWaterfallEvent(requestKey, (request, next) {
      ctx.logger.debug('preparing system prompt');
      request['system'] = 'You are a concise assistant.';
      mark(request, name);
      return next(request);
    });
  }
}

/// Second plugin: adds the retry policy.
class RetryPlugin extends Plugin {
  @override
  String get name => 'retry';

  @override
  void apply(Context ctx) {
    ctx.onWaterfallEvent(requestKey, (request, next) {
      request['retry'] = 2;
      mark(request, name);
      return next(request);
    });
  }
}

/// Third plugin: telemetry; can be removed at runtime.
class TracePlugin extends Plugin {
  @override
  String get name => 'trace';

  @override
  void apply(Context ctx) {
    ctx.onWaterfallEvent(requestKey, (request, next) {
      request['traceId'] = 'trace-${DateTime.now().microsecondsSinceEpoch}';
      mark(request, name);
      return next(request);
    });
  }
}

/// Last plugin: only runs after `bootstrap` is available.
class ModelPlugin extends Plugin {
  /// Mutable by another plugin before this plugin runs.
  String configuredModel = 'base';

  @override
  String get name => 'model';

  @override
  List<String> get inject => ['bootstrap'];

  @override
  void apply(Context ctx) {
    ctx.logger.info('configured model: $configuredModel');
    ctx.onWaterfallEvent(requestKey, (request, next) {
      request['model'] = configuredModel;
      request['response'] = 'simulated response from $configuredModel';
      mark(request, name);
      return request;
    });
  }
}

/// Configures the ModelPlugin while it is still pending.
class BootstrapPlugin extends Plugin {
  BootstrapPlugin(this.model);

  final ModelPlugin model;

  @override
  String get name => 'bootstrap';

  @override
  void apply(Context ctx) {
    model.configuredModel = 'deepseek-v4';
    ctx.logger.info('bootstrap set the model to ${model.configuredModel}');
    ctx.provide('bootstrap', true);
  }
}

Future<HarnessRequest> run(Context ctx, String prompt) {
  return ctx.waterfallEvent(requestKey, <String, Object?>{
    'prompt': prompt,
    'steps': <String>[],
  });
}

Future<void> main() async {
  final root = Context()..logger.level = LoggerLevel.debug;
  root.logger.exporter(FunctionLogExporter(print));

  final model = ModelPlugin();

  // Registration order defines the order of waterfall listeners.
  final system = root.plugin(SystemPlugin());
  final retry = root.plugin(RetryPlugin());
  final trace = root.plugin(TracePlugin());
  final modelFiber = root.plugin(model);
  final bootstrap = root.plugin(BootstrapPlugin(model));

  try {
    await Future.wait([
      system.whenReady(),
      retry.whenReady(),
      trace.whenReady(),
      modelFiber.whenReady(),
      bootstrap.whenReady(),
    ]);

    final first = await run(root, 'Explain dependency injection.');
    print('first call: $first');

    // Removing the plugin removes its listener and effects automatically.
    await trace.dispose();

    final second = await run(root, 'And without telemetry?');
    print('second call: $second');
  } finally {
    await root.dispose();
  }
}
