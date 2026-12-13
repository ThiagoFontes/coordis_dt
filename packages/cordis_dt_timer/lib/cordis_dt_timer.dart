/// Timers with automatic cleanup, adapted from `@cordisjs/plugin-timer`.
library;

import 'dart:async';

import 'package:cordis_dt/cordis_dt.dart';

/// A callable scheduled action returned by [TimerService.debounce] and
/// [TimerService.throttle].
class ScheduledAction {
  ScheduledAction._(this._call, this.dispose);

  final void Function() _call;

  /// Stops the action and cancels any pending timer.
  final Disposer dispose;

  /// Schedules or triggers the action.
  void call() => _call();
}

/// Service key for [TimerService].
const timerServiceKey = ServiceKey<TimerService>('timer');

/// Context-bound timer service.
///
/// All timers are effects: they are cancelled automatically when the owning
/// fiber is disposed.
class TimerService extends Service {
  /// Creates the service and registers it as `timer`.
  TimerService(Context ctx) : super(ctx, 'timer');

  /// Runs [callback] once after [delay].
  ///
  /// The timer effect is owned by [owner], or by the service context when it is
  /// omitted. Returns a disposer that cancels the pending callback.
  Disposer timeout(
    void Function() callback,
    Duration delay, {
    Context? owner,
  }) {
    final result = (owner ?? ctx).effect(() {
      final timer = Timer(delay, callback);
      return () => timer.cancel();
    }, 'ctx.timeout()');
    return result as Disposer;
  }

  /// Waits for [delay].
  ///
  /// The timer effect is owned by [owner], or by the service context when it is
  /// omitted. Completes with a [StateError] if the owning fiber is disposed
  /// before the delay elapses.
  Future<void> sleep(Duration delay, {Context? owner}) {
    final completer = Completer<void>();
    late final Disposer dispose;
    dispose = (owner ?? ctx).effect(() {
      final timer = Timer(delay, () {
        if (!completer.isCompleted) completer.complete();
      });
      return () {
        timer.cancel();
        if (!completer.isCompleted) {
          completer.completeError(StateError('timer context disposed'));
        }
      };
    }, 'ctx.sleep()') as Disposer;

    return completer.future.whenComplete(() => dispose());
  }

  /// Runs [callback] every [delay].
  ///
  /// The interval effect is owned by [owner], or by the service context when it
  /// is omitted. Returns a disposer that stops the interval.
  Disposer interval(
    void Function() callback,
    Duration delay, {
    Context? owner,
  }) {
    final result = (owner ?? ctx).effect(() {
      final timer = Timer.periodic(delay, (_) => callback());
      return () => timer.cancel();
    }, 'ctx.interval()');
    return result as Disposer;
  }

  /// Delays [callback] until calls stop for [delay].
  ///
  /// Only the latest call is executed. The effect is owned by [owner], or by the
  /// service context when it is omitted. Use the returned action's [Disposer]
  /// to cancel a pending callback.
  ScheduledAction debounce(
    void Function() callback,
    Duration delay, {
    Context? owner,
  }) {
    Timer? timer;
    var active = true;

    final dispose = (owner ?? ctx).effect(() {
      return () {
        active = false;
        timer?.cancel();
        timer = null;
      };
    }, 'ctx.debounce()') as Disposer;

    void run() {
      if (!active) return;
      timer?.cancel();
      timer = Timer(delay, callback);
    }

    return ScheduledAction._(run, dispose);
  }

  /// Runs [callback] at most once per [delay].
  ///
  /// When calls are dropped, the last one is scheduled after the remaining
  /// window unless [trailing] is false. The effect is owned by [owner], or by
  /// the service context when it is omitted.
  ScheduledAction throttle(
    void Function() callback,
    Duration delay, {
    bool trailing = true,
    Context? owner,
  }) {
    Timer? timer;
    DateTime? last;
    var active = true;

    final dispose = (owner ?? ctx).effect(() {
      return () {
        active = false;
        timer?.cancel();
        timer = null;
      };
    }, 'ctx.throttle()') as Disposer;

    void run() {
      if (!active) return;
      final now = DateTime.now();
      final previous = last;
      if (previous == null || now.difference(previous) >= delay) {
        last = now;
        callback();
        return;
      }
      if (!trailing) return;
      timer?.cancel();
      final remaining = delay - now.difference(previous);
      timer = Timer(remaining, () {
        last = DateTime.now();
        callback();
      });
    }

    return ScheduledAction._(run, dispose);
  }
}

/// Plugin that installs a [TimerService] in the current context.
class TimerPlugin extends Plugin {
  /// Creates a timer plugin.
  TimerPlugin();

  @override
  String get name => 'timer';

  @override
  void apply(Context ctx) {
    TimerService(ctx);
  }
}

/// Timer shortcuts without mixing members into [Context].
extension TimerContext on Context {
  /// The installed timer service.
  TimerService get timer => requireService(timerServiceKey);

  /// Installs a [TimerPlugin] and returns its fiber.
  Fiber useTimer() => plugin(TimerPlugin());

  /// Runs [callback] once after [delay] and owns the timer in this context.
  Disposer timeout(void Function() callback, Duration delay) =>
      timer.timeout(callback, delay, owner: this);

  /// Runs [callback] every [delay] and owns the interval in this context.
  Disposer interval(void Function() callback, Duration delay) =>
      timer.interval(callback, delay, owner: this);

  /// Waits for [delay] and owns the timer in this context.
  Future<void> sleep(Duration delay) => timer.sleep(delay, owner: this);

  /// Delays [callback] until calls stop for [delay], owned by this context.
  ScheduledAction debounce(void Function() callback, Duration delay) =>
      timer.debounce(callback, delay, owner: this);

  /// Runs [callback] at most once per [delay], owned by this context.
  ScheduledAction throttle(
    void Function() callback,
    Duration delay, {
    bool trailing = true,
  }) =>
      timer.throttle(callback, delay, trailing: trailing, owner: this);
}
