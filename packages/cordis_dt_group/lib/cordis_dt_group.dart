/// Grouped plugin registration, adapted from `@cordisjs/plugin-group`.
library;

import 'package:cordis_dt/cordis_dt.dart';

/// One plugin inside a [GroupPlugin].
class GroupEntry {
  /// Creates a plugin entry.
  const GroupEntry({
    required this.plugin,
    this.config,
    this.disabled = false,
    this.id,
  });

  /// A [Plugin] instance or a [PluginFactory].
  final Object plugin;

  /// Configuration passed to [plugin] when it is a [PluginFactory].
  final dynamic config;

  /// Disabled entries are skipped without being registered.
  final bool disabled;

  /// Optional identifier for diagnostics.
  final String? id;
}

/// Registers a list of plugins as one unit.
///
/// Every child is owned by the group fiber, so disposing the group disposes all
/// children in reverse order. Entries may be nested groups.
class GroupPlugin extends Plugin {
  /// Creates a group with an optional [name] and the plugins to load.
  GroupPlugin({this.name, required List<GroupEntry> entries})
      : entries = List<GroupEntry>.unmodifiable(entries);

  /// Optional group name used by diagnostics.
  @override
  final String? name;

  /// Entries loaded when the group is applied.
  final List<GroupEntry> entries;

  @override
  void apply(Context ctx) {
    for (final entry in entries) {
      if (entry.disabled) continue;
      ctx.plugin(entry.plugin, entry.config);
    }
  }
}

/// Shortcuts for grouping plugins.
extension GroupContext on Context {
  /// Registers [entries] under one group fiber.
  Fiber group(List<GroupEntry> entries, {String? name}) =>
      plugin(GroupPlugin(name: name, entries: entries));
}
