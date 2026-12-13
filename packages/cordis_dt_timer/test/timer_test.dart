import 'dart:async';

import 'package:cordis_dt/cordis_dt.dart';
import 'package:cordis_dt_timer/cordis_dt_timer.dart';
import 'package:test/test.dart';

Future<Context> _timerContext() async {
  final root = Context();
  final fiber = root.useTimer();
  await fiber.whenReady();
  return root;
}

void main() {
  group('timer', () {
    test('timeout fires and can be cancelled', () async {
      final ctx = await _timerContext();
      final fired = <String>[];
      final cancel =
          ctx.timeout(() => fired.add('a'), const Duration(milliseconds: 10));
      ctx.timeout(() => fired.add('b'), const Duration(milliseconds: 5));
      cancel();

      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(fired, ['b']);
      await ctx.dispose();
    });

    test('disposing the owner cancels timers and rejects sleep', () async {
      final root = await _timerContext();
      final sleeping = root.sleep(const Duration(milliseconds: 50));
      final expectation = expectLater(sleeping, throwsA(isA<StateError>()));

      await root.dispose();
      await expectation;
    });

    test('disposing a plugin fiber cancels its own timers', () async {
      final root = await _timerContext();
      final fired = <String>[];
      final fiber = root.plugin(
        _TimeoutPlugin(fired, const Duration(milliseconds: 25)),
      );
      await fiber.whenReady();

      await fiber.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(fired, isEmpty);
      await root.dispose();
    });

    test('sleep completes normally', () async {
      final ctx = await _timerContext();
      await ctx.sleep(const Duration(milliseconds: 5));
      await ctx.dispose();
    });

    test('interval repeats until its disposer is called', () async {
      final ctx = await _timerContext();
      var count = 0;
      final stop = ctx.interval(() => count++, const Duration(milliseconds: 5));

      await Future<void>.delayed(const Duration(milliseconds: 26));
      stop();
      final snapshot = count;
      await Future<void>.delayed(const Duration(milliseconds: 15));

      expect(snapshot, greaterThanOrEqualTo(2));
      expect(count, snapshot);
      await ctx.dispose();
    });

    test('debounce and throttle coalesce calls', () async {
      final ctx = await _timerContext();
      var debounced = 0;
      var throttled = 0;
      final debounce =
          ctx.debounce(() => debounced++, const Duration(milliseconds: 8));
      final throttle =
          ctx.throttle(() => throttled++, const Duration(milliseconds: 20));

      for (var i = 0; i < 4; i++) {
        debounce();
        throttle();
      }

      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(debounced, 1);
      expect(throttled, 2);

      await ctx.dispose();
    });
  });
}

class _TimeoutPlugin extends Plugin {
  _TimeoutPlugin(this.fired, this.delay);

  final List<String> fired;
  final Duration delay;

  @override
  List<String> get inject => ['timer'];

  @override
  void apply(Context ctx) {
    ctx.timeout(() => fired.add('fired'), delay);
  }
}
