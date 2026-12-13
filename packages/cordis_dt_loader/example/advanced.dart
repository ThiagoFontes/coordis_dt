import 'package:cordis_dt/cordis_dt.dart';
import 'package:cordis_dt_loader/cordis_dt_loader.dart';
import 'package:cordis_dt_timer/cordis_dt_timer.dart';

/// Application service provided by the HTTP plugin.
class HttpServer {
  HttpServer(this.port);

  final int port;
  int requests = 0;

  void handle(String path) {
    requests++;
    print('-> :$port$path');
  }
}

const httpServerKey = ServiceKey<HttpServer>('http');

extension HttpContext on Context {
  HttpServer get http => requireService(httpServerKey);
}

class HttpPlugin extends Plugin {
  HttpPlugin(this.port);

  final int port;

  @override
  String get name => 'http:$port';

  @override
  List<String> get inject => ['timer'];

  @override
  void apply(Context ctx) {
    final server = HttpServer(port);
    ctx.provideService(httpServerKey, server);

    ctx.logger.info('server started on port $port');
    ctx.interval(() {
      if (server.requests == 0) return;
      ctx.logger.debug('${server.requests} request(s) in this window');
      server.requests = 0;
    }, const Duration(milliseconds: 200));
    ctx.onDispose(() => ctx.logger.info('server :$port stopped'));
  }
}

/// Factory without codegen: explicit configuration and manual validation.
Plugin httpFactory(dynamic config) {
  if (config is! Map || config['port'] is! int) {
    throw const CordisError(
      CordisError.invalidPlugin,
      'http config requires an integer "port"',
    );
  }
  return HttpPlugin(config['port'] as int);
}

Future<void> main() async {
  final root = Context()..logger.level = LoggerLevel.debug;
  root.logger.exporter(FunctionLogExporter(print));

  final timerPlugin = TimerPlugin();

  // The loader diffs by id: changing only the port recreates only HTTP.
  final loader = root.load([
    LoaderEntry(id: 'timer', plugin: timerPlugin),
    LoaderEntry(
      id: 'http',
      plugin: httpFactory,
      config: {'port': 8080},
    ),
  ]);

  try {
    await loader.whenReady();

    root.http.handle('/health');
    await root.sleep(const Duration(milliseconds: 250));

    await root.loader.apply([
      LoaderEntry(id: 'timer', plugin: timerPlugin),
      LoaderEntry(
        id: 'http',
        plugin: httpFactory,
        config: {'port': 9090},
      ),
    ]);

    root.http.handle('/v2');
    await root.sleep(const Duration(milliseconds: 250));

    await root.loader.unload('http');
  } finally {
    await root.dispose();
  }
}
