/// Dependency injection, events, plugins and lifecycle-managed effects
/// inspired by Cordis.
///
/// Prefer importing `package:cordis_dt/cordis_dt.dart`; this library exposes
/// the public core API.
library cordis;

export 'src/core/config.dart';
export 'src/core/context.dart';
export 'src/core/fiber.dart';
export 'src/core/keys.dart';
export 'src/core/lifecycle.dart';
export 'src/core/logger.dart' hide LoggerBackend;
export 'src/core/plugin.dart' show Plugin, PluginFactory, Service;
export 'src/core/reflect.dart';
export 'src/core/registry.dart';
export 'src/core/types.dart';
