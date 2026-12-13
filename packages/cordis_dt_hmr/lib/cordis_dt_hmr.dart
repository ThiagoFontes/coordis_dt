/// File watching and reload notifications for development.
///
/// Dart cannot hot-swap compiled code. This service watches paths and invokes
/// reload callbacks; pair it with [LoaderService.reload] or `Fiber.restart` to
/// re-run your own factories.
library;

import 'dart:async';
import 'dart:io';

import 'package:cordis_dt/cordis_dt.dart';

/// Receives the paths that changed in one debounced batch.
typedef HmrCallback = FutureOr<void> Function(Set<String> paths);

/// Service key for [HmrService].
const hmrServiceKey = ServiceKey<HmrService>('hmr');

/// Watches files/directories and notifies reload callbacks.
class HmrService extends Service {
  /// Creates the service and registers it as `hmr`.
  HmrService(Context ctx) : super(ctx, 'hmr');

  final List<_HmrWatch> _watches = <_HmrWatch>[];

  /// Watched paths.
  List<String> get paths =>
      _watches.map((watch) => watch.path).toList(growable: false);

  /// Watches [path] and calls [callback] after changes settle for [debounce].
  ///
  /// [path] may be a file or a directory. The returned disposer stops watching
  /// and is also invoked when the owning fiber is disposed.
  Disposer watch(
    String path,
    HmrCallback callback, {
    bool recursive = false,
    Duration debounce = const Duration(milliseconds: 100),
  }) {
    final result = ctx.effect(() {
      final watch = _HmrWatch(path, callback, recursive, debounce);
      watch.start();
      _watches.add(watch);
      return () async {
        _watches.remove(watch);
        await watch.dispose();
      };
    }, 'ctx.hmr.watch("$path")');
    return result as Disposer;
  }

  /// Invokes every watcher with [paths], bypassing the file system.
  ///
  /// Useful for tests and for integrations that already have a change signal.
  Future<void> notify([Iterable<String> paths = const []]) async {
    final changed = paths.toSet();
    for (final watch in _watches.toList()) {
      await watch.notify(changed);
    }
  }
}

class _HmrWatch {
  _HmrWatch(this.path, this.callback, this.recursive, this.debounce);

  final String path;
  final HmrCallback callback;
  final bool recursive;
  final Duration debounce;

  StreamSubscription<FileSystemEvent>? _subscription;
  Timer? _timer;
  final Set<String> _pending = <String>{};
  bool _disposed = false;
  bool _running = false;

  void start() {
    final type = FileSystemEntity.typeSync(path);
    final entity = switch (type) {
      FileSystemEntityType.directory => Directory(path),
      FileSystemEntityType.file => File(path),
      _ =>
        FileSystemEntity.isDirectorySync(path) ? Directory(path) : File(path),
    };

    _subscription =
        entity.watch(recursive: recursive && entity is Directory).listen(
      (event) {
        if (_disposed) return;
        _pending.add(event.path);
        _timer?.cancel();
        _timer = Timer(debounce, _flush);
      },
      onError: (Object _) {
        if (_disposed) return;
        _pending.add(path);
        _timer?.cancel();
        _timer = Timer(debounce, _flush);
      },
    );
  }

  void _flush() {
    if (_disposed || _running) return;
    final changed = _pending.toList(growable: false);
    _pending.clear();
    if (changed.isEmpty) return;
    _running = true;
    Future<void>.sync(() => callback(changed.toSet())).whenComplete(() {
      _running = false;
      if (_pending.isNotEmpty && !_disposed) {
        _timer?.cancel();
        _timer = Timer(debounce, _flush);
      }
    }).catchError((Object _) {});
  }

  Future<void> notify(Set<String> paths) async {
    if (_disposed) return;
    await callback(paths.isEmpty ? <String>{path} : paths);
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    _pending.clear();
    await _subscription?.cancel();
    _subscription = null;
  }
}

/// Plugin that installs an [HmrService].
class HmrPlugin extends Plugin {
  /// Creates an HMR plugin.
  HmrPlugin();

  @override
  String get name => 'hmr';

  @override
  void apply(Context ctx) {
    HmrService(ctx);
  }
}

/// HMR shortcuts without mixing members into [Context].
extension HmrContext on Context {
  /// The installed HMR service.
  HmrService get hmr => requireService(hmrServiceKey);

  /// Installs an [HmrPlugin] and returns its fiber.
  Fiber useHmr() => plugin(HmrPlugin());

  /// Watches [path] with the installed HMR service.
  Disposer watchFile(
    String path,
    HmrCallback callback, {
    bool recursive = false,
    Duration debounce = const Duration(milliseconds: 100),
  }) =>
      hmr.watch(path, callback, recursive: recursive, debounce: debounce);
}
