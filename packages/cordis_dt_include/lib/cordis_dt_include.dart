/// YAML/JSON configuration loading for the Cordis loader.
///
/// This is a Dart adaptation of `@cordisjs/plugin-include`. Dart has no
/// runtime module resolution, so the file references plugins by name through a
/// small catalog of [Plugin] instances and [PluginFactory] functions.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:yaml/yaml.dart';

import 'package:cordis_dt/cordis_dt.dart';
import 'package:cordis_dt_hmr/cordis_dt_hmr.dart';
import 'package:cordis_dt_loader/cordis_dt_loader.dart';

/// Service key for [IncludeService].
const includeServiceKey = ServiceKey<IncludeService>('include');

/// Thrown when an include file cannot be interpreted as loader entries.
class IncludeFormatException implements Exception {
  /// Creates a formatting error for [path] with a readable [message].
  const IncludeFormatException(this.path, this.message);

  /// File that produced the error.
  final String path;

  /// Human-readable explanation.
  final String message;

  @override
  String toString() => 'IncludeFormatException($path): $message';
}

/// Reads a YAML/JSON file and applies its entries to the installed loader.
class IncludeService extends Service {
  /// Creates the service and registers it as `include`.
  IncludeService(
    Context ctx, {
    required this.path,
    required Map<String, Object> plugins,
  })  : _plugins = Map<String, Object>.unmodifiable(plugins),
        super(ctx, 'include') {
    ctx.onDispose(_unloadApplied);
  }

  /// Configuration file path.
  final String path;

  final Map<String, Object> _plugins;
  List<LoaderEntry> _entries = const <LoaderEntry>[];
  List<String> _topLevelIds = const <String>[];
  Future<void> _queue = Future<void>.value();

  /// Entries produced by the last successful load.
  List<LoaderEntry> get entries => List<LoaderEntry>.unmodifiable(_entries);

  /// Reads the file and applies its tree to [LoaderService].
  ///
  /// Concurrent calls are serialized. Parse failures leave the previously
  /// applied tree untouched; loader errors may leave a partially applied tree.
  Future<void> load() {
    final task = _queue.then((_) => _load());
    _queue = task.then<void>((_) {}, onError: (Object _) {});
    return task;
  }

  /// Reads the file again and applies its current tree.
  Future<void> reload() => load();

  Future<void> _load() async {
    final source = await File(path).readAsString();
    final entries = _parse(source);
    await ctx.loader.apply(entries);
    _entries = entries;
    _topLevelIds = [for (final entry in entries) entry.id];
  }

  Future<void> _reloadFromWatch() async {
    try {
      await load();
    } catch (error, stack) {
      ctx.logger.error(error, [stack]);
    }
  }

  Future<void> _unloadApplied() async {
    for (final id in _topLevelIds) {
      await ctx.loader.unload(id);
    }
    _topLevelIds = const <String>[];
    _entries = const <LoaderEntry>[];
  }

  List<LoaderEntry> _parse(String source) {
    Object? document;
    try {
      final trimmed = source.trimLeft();
      document = trimmed.startsWith('{') || trimmed.startsWith('[')
          ? jsonDecode(source)
          : loadYaml(source);
    } catch (error) {
      throw IncludeFormatException(path, 'failed to parse file: $error');
    }

    final normalized = _normalize(document);
    final List<Object?> rawEntries;
    if (normalized is List) {
      rawEntries = normalized;
    } else if (normalized is Map && normalized['entries'] is List) {
      rawEntries = normalized['entries'] as List;
    } else if (normalized is Map && normalized.containsKey('plugin')) {
      rawEntries = [normalized];
    } else {
      throw IncludeFormatException(
        path,
        'expected a list of entries or an object with an "entries" list',
      );
    }

    return [
      for (var index = 0; index < rawEntries.length; index++)
        _parseEntry(rawEntries[index], 'entry[$index]'),
    ];
  }

  LoaderEntry _parseEntry(Object? raw, String location) {
    if (raw is! Map) {
      throw IncludeFormatException(path, '$location must be an object');
    }

    final pluginName = raw['plugin'];
    if (pluginName is! String || pluginName.isEmpty) {
      throw IncludeFormatException(
        path,
        '$location.plugin must be a non-empty string',
      );
    }

    final id = raw['id'] ?? pluginName;
    if (id is! String || id.isEmpty) {
      throw IncludeFormatException(
        path,
        '$location.id must be a non-empty string',
      );
    }

    final disabled = raw['disabled'] ?? false;
    if (disabled is! bool) {
      throw IncludeFormatException(
        path,
        '$location.disabled must be a boolean',
      );
    }

    final children = raw['children'];
    if (children != null && children is! List) {
      throw IncludeFormatException(
        path,
        '$location.children must be a list',
      );
    }

    final plugin = _plugins[pluginName];
    if (plugin == null) {
      throw IncludeFormatException(
        path,
        '$location references unregistered plugin "$pluginName"',
      );
    }
    if (plugin is! Plugin && plugin is! PluginFactory) {
      throw IncludeFormatException(
        path,
        '$location plugin "$pluginName" must be a Plugin or PluginFactory',
      );
    }

    final config = raw['config'];
    if (plugin is Plugin && config != null) {
      throw IncludeFormatException(
        path,
        '$location config is only supported for PluginFactory entries',
      );
    }

    final childEntries = (children as List?) ?? const <Object?>[];
    return LoaderEntry(
      id: id,
      plugin: plugin,
      config: config,
      disabled: disabled,
      children: [
        for (var index = 0; index < childEntries.length; index++)
          _parseEntry(childEntries[index], '$location.children[$index]'),
      ],
    );
  }

  Object? _normalize(Object? value) {
    if (value is Map) {
      return <String, Object?>{
        for (final entry in value.entries)
          '${entry.key}': _normalize(entry.value),
      };
    }
    if (value is Iterable && value is! String) {
      return [for (final item in value) _normalize(item)];
    }
    return value;
  }
}

/// Plugin that installs [IncludeService] and applies an initial file.
class IncludePlugin extends Plugin {
  /// Creates an include plugin.
  ///
  /// [plugins] maps the `plugin:` names used in the file to plugin instances
  /// or factories. Set [autoReload] to reload when HMR reports a change; that
  /// option requires an installed [HmrService].
  IncludePlugin({
    required this.path,
    required Map<String, Object> plugins,
    this.autoReload = false,
  }) : plugins = Map<String, Object>.unmodifiable(plugins);

  /// Configuration file path.
  final String path;

  /// Plugins addressable by name from the file.
  final Map<String, Object> plugins;

  /// Whether to reload the file when HMR reports a change.
  final bool autoReload;

  IncludeService? _service;

  /// The service created by this plugin instance.
  IncludeService? get service => _service;

  @override
  String get name => 'include';

  @override
  List<String> get inject => const ['loader'];

  @override
  Future<void> apply(Context ctx) async {
    final hmr = autoReload ? ctx.root.get<HmrService>('hmr') : null;
    if (autoReload && hmr == null) {
      throw const CordisError(
        'HMR_REQUIRED',
        'autoReload requires an installed HmrService',
      );
    }

    final service = IncludeService(ctx, path: path, plugins: plugins);
    _service = service;
    await service.load();

    if (autoReload) {
      ctx.effect(
        () => hmr!.watch(path, (_) => service._reloadFromWatch()),
        'include.watch("$path")',
      );
    }
  }
}

/// Include shortcuts without mixing members into [Context].
extension IncludeContext on Context {
  /// The installed include service.
  IncludeService get includeService => requireService(includeServiceKey);

  /// Installs an [IncludePlugin] and returns its fiber.
  Fiber useInclude(IncludePlugin include) => plugin(include);
}
