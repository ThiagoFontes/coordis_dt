import 'package:meta/meta.dart';

import 'context.dart';
import 'fiber.dart';
import 'types.dart';

/// Log severity, mirroring Cordis' logger levels.
enum LoggerLevel {
  /// Failures that usually require attention.
  error(0),

  /// Recoverable or suspicious conditions.
  warn(1),

  /// Normal operational information.
  info(2),

  /// Verbose diagnostics.
  debug(3);

  const LoggerLevel(this.value);

  /// Numeric severity; lower values are more severe.
  final int value;
}

/// A single log record.
class LogMessage {
  /// Creates a log record.
  LogMessage({
    required this.sn,
    required this.ts,
    required this.name,
    required this.level,
    required this.args,
    this.fiber,
  });

  /// Monotonic sequence number.
  final int sn;

  /// Creation timestamp.
  final DateTime ts;

  /// Logger name, usually derived from the fiber name.
  final String name;

  /// Message severity.
  final LoggerLevel level;

  /// Message plus additional arguments, in the order they were supplied.
  final List<Object?> args;

  /// Fiber that emitted the message, when available.
  final Fiber? fiber;

  @override
  String toString() {
    final stacks = <StackTrace>{};
    final parts = <String>[];
    for (final arg in args) {
      if (arg is StackTrace) {
        if (stacks.add(arg)) parts.add('$arg');
        continue;
      }
      if (arg is Error) {
        final stack = arg.stackTrace;
        if (stack == null) {
          parts.add('$arg');
        } else {
          parts.add(stacks.add(stack) ? '$arg\n$stack' : '$arg');
        }
        continue;
      }
      parts.add('$arg');
    }
    return '[$name] ${level.name}: ${parts.join(' ')}';
  }
}

/// Receives log records produced by a [LoggerService].
abstract class LogExporter {
  /// Consumes a log record. Exporters should not throw.
  void export(LogMessage message);
}

/// Wraps a function as a [LogExporter].
class FunctionLogExporter implements LogExporter {
  /// Wraps the supplied callback as an exporter.
  const FunctionLogExporter(this._callback);

  final void Function(LogMessage message) _callback;

  @override
  void export(LogMessage message) => _callback(message);
}

@internal
class LoggerBackend {
  final List<LogMessage> buffer = <LogMessage>[];
  final Map<int, LogExporter> exporters = <int, LogExporter>{};
  int sn = 0;
  int exporterSn = 0;
  int bufferSize = 1000;
  LoggerLevel level = LoggerLevel.info;
}

/// A named logger produced by [LoggerService.call].
class Logger {
  Logger._(this._service, this.name, this.level);

  final LoggerService _service;

  /// Logger name shown in records.
  final String name;

  /// Minimum severity accepted by this logger.
  final LoggerLevel level;

  /// Emits an [LoggerLevel.error] record.
  void error(Object? message, [List<Object?> args = const []]) =>
      _service._log(this, LoggerLevel.error, message, args);

  /// Emits a [LoggerLevel.warn] record.
  void warn(Object? message, [List<Object?> args = const []]) =>
      _service._log(this, LoggerLevel.warn, message, args);

  /// Emits an [LoggerLevel.info] record.
  void info(Object? message, [List<Object?> args = const []]) =>
      _service._log(this, LoggerLevel.info, message, args);

  /// Emits a [LoggerLevel.debug] record.
  void debug(Object? message, [List<Object?> args = const []]) =>
      _service._log(this, LoggerLevel.debug, message, args);
}

/// Shared, context-bound logger service.
///
/// The service is callable: `ctx.logger('name').info('message')`. Shortcuts
/// such as `ctx.logger.info('message')` use the current fiber's name.
class LoggerService {
  /// Creates a logger view bound to [ctx].
  @internal
  LoggerService.internal(this._ctx)
      : _backend = _ctx.stateInternal.loggerBackend;

  final Context _ctx;
  final LoggerBackend _backend;

  /// Creates a named logger, defaulting to the current fiber name.
  Logger call([String? name]) =>
      Logger._(this, name ?? _ctx.fiber.name, _backend.level);

  /// Emits an error using the current fiber name.
  void error(Object? message, [List<Object?> args = const []]) =>
      call().error(message, args);

  /// Emits a warning using the current fiber name.
  void warn(Object? message, [List<Object?> args = const []]) =>
      call().warn(message, args);

  /// Emits an info record using the current fiber name.
  void info(Object? message, [List<Object?> args = const []]) =>
      call().info(message, args);

  /// Emits a debug record using the current fiber name.
  void debug(Object? message, [List<Object?> args = const []]) =>
      call().debug(message, args);

  /// Default minimum severity for newly created [Logger]s.
  LoggerLevel get level => _backend.level;
  set level(LoggerLevel value) => _backend.level = value;

  /// Maximum number of records retained in [buffer].
  int get bufferSize => _backend.bufferSize;
  set bufferSize(int value) => _backend.bufferSize = value;

  /// Immutable snapshot of buffered records, oldest first.
  List<LogMessage> get buffer => List<LogMessage>.unmodifiable(_backend.buffer);

  /// Clears the in-memory buffer.
  void clear() => _backend.buffer.clear();

  /// Registers an exporter tied to this context's fiber.
  Disposer exporter(LogExporter exporter) {
    final result = _ctx.effect(() {
      final id = ++_backend.exporterSn;
      _backend.exporters[id] = exporter;
      return () => _backend.exporters.remove(id);
    }, 'ctx.logger.exporter()');
    return result as Disposer;
  }

  void _log(
    Logger logger,
    LoggerLevel level,
    Object? message,
    List<Object?> args,
  ) {
    if (level.value > logger.level.value) return;

    final record = LogMessage(
      sn: ++_backend.sn,
      ts: DateTime.now(),
      name: logger.name,
      level: level,
      args: <Object?>[message, ...args],
      fiber: _ctx.fiber,
    );
    _backend.buffer.add(record);

    final overflow = _backend.buffer.length - _backend.bufferSize;
    if (overflow > 0) _backend.buffer.removeRange(0, overflow);

    for (final exporter in _backend.exporters.values.toList()) {
      try {
        exporter.export(record);
      } catch (_) {
        // Exporters must not break the caller's logging path.
      }
    }
  }
}
