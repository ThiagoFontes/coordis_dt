import 'dart:io';

import 'package:cordis_dt/cordis_dt.dart';
import 'package:cordis_dt_logger_console/cordis_dt_logger_console.dart';

Future<void> main() async {
  final root = Context();
  final dispose = root.logger.exporter(
    ConsoleLogExporter(
      colors: stdout.supportsAnsiEscapes,
      showTimestamp: true,
    ),
  );

  root.logger.level = LoggerLevel.debug;

  root.logger('app').info('started', ['0.9.2']);
  root.logger('cache').warn('miss', ['user:42']);
  root.logger.debug('diagnostic detail');

  try {
    throw StateError('simulated failure');
  } catch (error, stack) {
    root.logger.error(error, [stack]);
  }

  dispose();
  await root.dispose();
}
