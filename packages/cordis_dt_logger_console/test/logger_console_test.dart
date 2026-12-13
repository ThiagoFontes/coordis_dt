import 'package:cordis_dt/cordis_dt.dart';
import 'package:cordis_dt_logger_console/cordis_dt_logger_console.dart';
import 'package:test/test.dart';

LogMessage message(
  LoggerLevel level,
  List<Object?> args, {
  String name = 'app',
}) =>
    LogMessage(
      sn: 1,
      ts: DateTime(2026, 10, 22, 14, 5, 6, 7),
      name: name,
      level: level,
      args: args,
    );

void main() {
  group('console logger', () {
    test('writes levels to the correct sink and formats records', () {
      final output = StringBuffer();
      final errors = StringBuffer();
      final exporter = ConsoleLogExporter(
        output: output,
        errorOutput: errors,
        colors: false,
        showTimestamp: false,
      );

      exporter.export(message(LoggerLevel.info, ['started', 42]));
      exporter.export(message(LoggerLevel.warn, ['cache miss']));
      exporter.export(message(LoggerLevel.error, ['failed']));

      expect(
          output.toString(),
          '[INFO ] [app] started 42\n'
          '[WARN ] [app] cache miss\n');
      expect(errors.toString(), '[ERROR] [app] failed\n');
    });

    test('defaults to process streams and timestamps', () {
      final exporter = ConsoleLogExporter();
      expect(exporter.showTimestamp, isTrue);
    });

    test('includes timestamps when enabled', () {
      final output = StringBuffer();
      final exporter = ConsoleLogExporter(
        output: output,
        colors: false,
      );

      exporter.export(message(LoggerLevel.debug, ['tick']));

      expect(
        output.toString(),
        '2026-10-22 14:05:06.007 [DEBUG] [app] tick\n',
      );
    });

    test('colorizes the level label', () {
      final output = StringBuffer();
      final exporter = ConsoleLogExporter(
        output: output,
        colors: true,
        showTimestamp: false,
      );

      exporter.export(message(LoggerLevel.error, ['boom']));
      exporter.export(message(LoggerLevel.warn, ['careful']));
      exporter.export(message(LoggerLevel.info, ['ready']));
      exporter.export(message(LoggerLevel.debug, ['detail']));

      expect(output.toString(), contains('\x1b[31mERROR\x1b[0m'));
      expect(output.toString(), contains('\x1b[33mWARN \x1b[0m'));
      expect(output.toString(), contains('\x1b[36mINFO \x1b[0m'));
      expect(output.toString(), contains('\x1b[90mDEBUG\x1b[0m'));
      expect(output.toString(), contains('[app] boom'));
    });

    test('keeps error messages and stacks together', () {
      final output = StringBuffer();
      final exporter = ConsoleLogExporter(
        output: output,
        colors: false,
        showTimestamp: false,
      );

      try {
        throw StateError('boom');
      } catch (error) {
        exporter.export(message(LoggerLevel.error, [error]));
      }

      expect(output.toString(), contains('Bad state: boom'));
      expect(output.toString(), contains('#0'));

      exporter.export(message(LoggerLevel.error, [StateError('plain')]));
      expect(output.toString(), contains('Bad state: plain'));
    });

    test('does not duplicate an explicit stack trace', () {
      final output = StringBuffer();
      final exporter = ConsoleLogExporter(
        output: output,
        colors: false,
        showTimestamp: false,
      );

      try {
        throw StateError('boom');
      } catch (error, stack) {
        exporter.export(message(LoggerLevel.error, [error, stack]));
      }

      expect('#0'.allMatches(output.toString()), hasLength(1));
    });

    test('integrates with LoggerService exporters', () async {
      final root = Context();
      final output = StringBuffer();
      final dispose = root.logger.exporter(
        ConsoleLogExporter(
          output: output,
          colors: false,
          showTimestamp: false,
        ),
      );

      root.logger('worker').info('ready', [1]);

      expect(output.toString(), '[INFO ] [worker] ready 1\n');

      dispose();
      root.logger('worker').info('ignored');
      expect(output.toString(), '[INFO ] [worker] ready 1\n');

      await root.dispose();
    });
  });
}
