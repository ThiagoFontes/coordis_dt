/// Manual configuration schema. Cordis validates config with Standard Schema;
/// Dart adapters can implement the same idea without code generation.
abstract class Config<T> {
  /// Const constructor for schema implementations.
  const Config();

  /// Validates and converts [input], throwing [ConfigError] on invalid input.
  T parse(Object? input);
}

/// Thrown when a [Config] rejects its input.
class ConfigError implements Exception {
  /// Creates an error from one or more validation [issues].
  ConfigError(this.issues);

  /// Human-readable validation issues.
  final List<String> issues;

  @override
  String toString() =>
      'ConfigError:\n${issues.map((e) => '  - $e').join('\n')}';
}

/// Parses [input] with [schema], normalizing unexpected errors.
T parseConfig<T>(Config<T> schema, Object? input) {
  try {
    return schema.parse(input);
  } on ConfigError {
    rethrow;
  } catch (error) {
    throw ConfigError([error.toString()]);
  }
}
