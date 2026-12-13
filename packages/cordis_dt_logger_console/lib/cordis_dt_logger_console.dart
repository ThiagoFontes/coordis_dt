/// Console output for the Cordis logger.
///
/// This is a Dart adaptation of `@cordisjs/plugin-logger-console`. Import it
/// separately from the core to keep console concerns out of `cordis_dt.dart`.
library;

import 'dart:io';

import 'package:cordis_dt/cordis_dt.dart';

/// A [LogExporter] that writes formatted records to the console.
///
/// Errors go to [errorOutput]; all other levels go to [output]. Both sinks
/// default to the process streams. Passing a custom [output] keeps records
/// deterministic in tests and inside embeddings.
class ConsoleLogExporter extends LogExporter {
  /// Creates a console exporter.
  ConsoleLogExporter({
    StringSink? output,
    StringSink? errorOutput,
    bool? colors,
    this.showTimestamp = true,
  })  : _output = output ?? stdout,
        _errorOutput = errorOutput ?? (output == null ? stderr : output),
        _colors = colors ?? (output == null && stdout.supportsAnsiEscapes);

  final StringSink _output;
  final StringSink _errorOutput;
  final bool _colors;

  /// Whether records include a `yyyy-MM-dd HH:mm:ss.SSS` timestamp.
  final bool showTimestamp;

  @override
  void export(LogMessage message) {
    final sink = message.level == LoggerLevel.error ? _errorOutput : _output;
    sink.writeln(_format(message));
  }

  String _format(LogMessage message) {
    final label = message.level.name.toUpperCase().padRight(5);
    final level = _colors ? '${_color(message.level)}$label${_reset}' : label;
    final parts = <String>[
      if (showTimestamp) _formatTimestamp(message.ts),
      '[$level]',
      '[${message.name}]',
      ..._formatArgs(message.args),
    ];
    return parts.join(' ');
  }

  Iterable<String> _formatArgs(List<Object?> args) sync* {
    final stacks = <StackTrace>{};
    for (final arg in args) {
      if (arg is StackTrace) {
        if (stacks.add(arg)) yield '$arg';
        continue;
      }
      if (arg is Error) {
        final stack = arg.stackTrace;
        if (stack == null) {
          yield '$arg';
        } else {
          yield stacks.add(stack) ? '$arg\n$stack' : '$arg';
        }
        continue;
      }
      yield '$arg';
    }
  }

  String _color(LoggerLevel level) => switch (level) {
        LoggerLevel.error => '\x1b[31m',
        LoggerLevel.warn => '\x1b[33m',
        LoggerLevel.info => '\x1b[36m',
        LoggerLevel.debug => '\x1b[90m',
      };

  static const _reset = '\x1b[0m';

  String _formatTimestamp(DateTime ts) {
    String two(int value) => value.toString().padLeft(2, '0');
    return '${ts.year}-${two(ts.month)}-${two(ts.day)} '
        '${two(ts.hour)}:${two(ts.minute)}:${two(ts.second)}.'
        '${ts.millisecond.toString().padLeft(3, '0')}';
  }
}
