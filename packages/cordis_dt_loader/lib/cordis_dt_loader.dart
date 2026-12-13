/// Programmatic plugin loading with ids, groups and diff-based updates.
///
/// This is a Dart adaptation of the Cordis loader. Dart has no runtime module
/// imports, so entries reference plugin instances or factories directly instead
/// of module names.
library;

import 'dart:async';

import 'package:cordis_dt/cordis_dt.dart';

/// One entry in a [LoaderService] tree.
class LoaderEntry {
  /// Creates a loader entry.
  LoaderEntry({
    required this.id,
    required this.plugin,
    this.config,
    this.disabled = false,
    List<LoaderEntry> children = const [],
  }) : children = List<LoaderEntry>.unmodifiable(children);

  /// Stable identifier used for diffing and lookup.
  final String id;

  /// A [Plugin] instance or a [PluginFactory].
  final Object plugin;

  /// Configuration passed to [plugin] when it is a [PluginFactory].
  final dynamic config;

  /// Disabled entries and their children are not loaded.
  final bool disabled;

  /// Child entries loaded under this entry's fiber.
  final List<LoaderEntry> children;
}

/// A loaded [LoaderEntry] and its fiber.
class LoadedEntry {
  LoadedEntry._({
    required this.id,
    required this.entry,
    required this.fiber,
    required this.parentId,
  });

  /// Stable entry identifier.
  final String id;

  /// The source entry.
  final LoaderEntry entry;

  /// Fiber running the entry's plugin.
  final Fiber fiber;

  /// Parent entry id, or `null` for top-level entries.
  final String? parentId;
}

/// Service key for [LoaderService].
const loaderServiceKey = ServiceKey<LoaderService>('loader');

/// Applies, updates and unloads trees of [LoaderEntry].
///
/// [apply] diffs against the previous tree by [LoaderEntry.id]:
/// - removed or disabled entries are disposed recursively;
/// - changed plugin/config values are recreated recursively;
/// - unchanged entries keep their fibers.
class LoaderService extends Service {
  /// Creates the service and registers it as `loader`.
  LoaderService(Context ctx) : super(ctx, 'loader') {
    ctx.onDispose(() {
      _closed = true;
      _loaded.clear();
    });
  }

  final Map<String, LoadedEntry> _loaded = <String, LoadedEntry>{};
  Future<void> _queue = Future<void>.value();
  List<LoaderEntry> _tree = const <LoaderEntry>[];
  bool _closed = false;

  /// The last successfully applied tree.
  List<LoaderEntry> get entries => _tree;

  /// Loaded entries by id.
  Map<String, LoadedEntry> get loaded =>
      Map<String, LoadedEntry>.unmodifiable(_loaded);

  /// Returns the loaded entry for [id], if any.
  LoadedEntry? operator [](String id) => _loaded[id];

  /// Applies [entries], waiting for every changed entry to become ready.
  ///
  /// Calls are serialized. If an entry fails to load, its fiber remains in the
  /// failed state and the returned future throws.
  Future<void> apply(List<LoaderEntry> entries) {
    if (_closed) {
      throw const CordisError(
        CordisError.inactiveEffect,
        'cannot apply loader entries after disposal',
      );
    }
    final task = _queue.then((_) => _apply(entries));
    _queue = task.then<void>((_) {}, onError: (Object _) {});
    return task;
  }

  /// Reloads the last successfully applied tree.
  ///
  /// All entries are disposed and registered again. Factories run again, so
  /// this is the hook to call after configuration or source changes.
  Future<void> reload() {
    final tree = _tree;
    return _queue.then((_) async {
      await _disposeAll();
      await _apply(tree);
    });
  }

  /// Disposes the loaded entry [id] and all of its children.
  Future<void> unload(String id) async {
    final loaded = _loaded[id];
    if (loaded == null) return;
    await _disposeLoaded(loaded);
    _tree = _without(_tree, id);
  }

  /// Returns the fiber for [id], if loaded.
  Fiber? fiberFor(String id) => _loaded[id]?.fiber;

  Future<void> _apply(List<LoaderEntry> entries) async {
    final next = <String, _EntryParent>{};
    void collect(List<LoaderEntry> list, String? parentId) {
      for (final entry in list) {
        if (entry.disabled) continue;
        if (next.containsKey(entry.id)) {
          throw ArgumentError('duplicate loader entry id "${entry.id}"');
        }
        next[entry.id] = _EntryParent(entry, parentId);
        collect(entry.children, entry.id);
      }
    }

    collect(entries, null);

    for (final loaded in _loaded.values.toList()) {
      if (!_loaded.containsKey(loaded.id)) continue;
      if (next.containsKey(loaded.id)) continue;
      final parentId = loaded.parentId;
      if (parentId != null &&
          _loaded.containsKey(parentId) &&
          !next.containsKey(parentId)) {
        continue;
      }
      await _disposeLoaded(loaded);
    }

    Future<void> visit(
      List<LoaderEntry> list,
      Context parentCtx,
      String? parentId,
    ) async {
      for (final entry in list) {
        if (entry.disabled) continue;

        var ctx = parentCtx;
        var loaded = _loaded[entry.id];
        final current = next[entry.id]!;
        final unchanged = loaded != null &&
            loaded.parentId == parentId &&
            identical(loaded.entry.plugin, entry.plugin) &&
            _deepEquals(loaded.entry.config, entry.config);

        if (unchanged) {
          ctx = loaded.fiber.ctx;
        } else {
          if (loaded != null) {
            await _disposeLoaded(loaded);
          }
          final fiber = parentCtx.plugin(entry.plugin, entry.config);
          loaded = LoadedEntry._(
            id: entry.id,
            entry: entry,
            fiber: fiber,
            parentId: parentId,
          );
          _loaded[entry.id] = loaded;
          await fiber.whenReady();
          ctx = fiber.ctx;
        }

        await visit(entry.children, ctx, current.entry.id);
      }
    }

    await visit(entries, ctx, null);
    _tree = List<LoaderEntry>.unmodifiable(entries);
  }

  Future<void> _disposeLoaded(LoadedEntry loaded) async {
    if (!_loaded.containsKey(loaded.id)) return;
    _forgetSubtree(loaded.id);
    await loaded.fiber.dispose();
  }

  void _forgetSubtree(String id) {
    final removed = <String>{id};
    var changed = true;
    while (changed) {
      changed = false;
      for (final loaded in _loaded.values.toList()) {
        final parentId = loaded.parentId;
        if (parentId != null &&
            removed.contains(parentId) &&
            removed.add(loaded.id)) {
          changed = true;
        }
      }
    }
    for (final key in removed) {
      _loaded.remove(key);
    }
  }

  Future<void> _disposeAll() async {
    final roots = _loaded.values
        .where((loaded) => loaded.parentId == null)
        .toList()
        .reversed;
    for (final loaded in roots) {
      await loaded.fiber.dispose();
    }
    _loaded.clear();
  }

  List<LoaderEntry> _without(List<LoaderEntry> entries, String id) {
    final result = <LoaderEntry>[];
    for (final entry in entries) {
      if (entry.id == id) continue;
      result.add(
        LoaderEntry(
          id: entry.id,
          plugin: entry.plugin,
          config: entry.config,
          disabled: entry.disabled,
          children: _without(entry.children, id),
        ),
      );
    }
    return result;
  }
}

class _EntryParent {
  _EntryParent(this.entry, this.parentId);

  final LoaderEntry entry;
  final String? parentId;
}

bool _deepEquals(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final key in a.keys) {
      if (!b.containsKey(key) || !_deepEquals(a[key], b[key])) return false;
    }
    return true;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_deepEquals(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is Set && b is Set) {
    if (a.length != b.length) return false;
    for (final value in a) {
      if (!b.contains(value)) return false;
    }
    return true;
  }
  return a == b;
}

/// Plugin that installs a [LoaderService] and applies an initial tree.
class LoaderPlugin extends Plugin {
  /// Creates a loader plugin with an optional initial [entries] tree.
  LoaderPlugin({List<LoaderEntry> entries = const []})
      : entries = List<LoaderEntry>.unmodifiable(entries);

  /// Tree applied when the loader starts.
  final List<LoaderEntry> entries;

  @override
  String get name => 'loader';

  @override
  Future<void> apply(Context ctx) async {
    final servicePlugin = _LoaderServicePlugin();
    final fiber = ctx.plugin(servicePlugin);
    await fiber.whenReady();
    final service = servicePlugin.service!;
    _service = service;
    await service.apply(entries);
  }

  LoaderService? _service;

  /// The service created by this plugin instance.
  LoaderService? get service => _service;
}

class _LoaderServicePlugin extends Plugin {
  LoaderService? service;

  @override
  String get name => 'loader';

  @override
  void apply(Context ctx) {
    service = LoaderService(ctx);
  }
}

/// Loader shortcuts without mixing members into [Context].
extension LoaderContext on Context {
  /// The installed loader service.
  LoaderService get loader => requireService(loaderServiceKey);

  /// Installs a [LoaderPlugin] with an initial tree and returns its fiber.
  Fiber load(List<LoaderEntry> entries) =>
      plugin(LoaderPlugin(entries: entries));

  /// Applies [entries] to the installed loader.
  Future<void> include(List<LoaderEntry> entries) => loader.apply(entries);
}
