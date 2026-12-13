import 'dart:async';

/// A synchronous or asynchronous teardown function.
typedef Disposer = FutureOr<void> Function();

/// A regular event listener. The event arguments are always delivered as a
/// single list, since Dart does not support variadic functions.
typedef EventCallback = FutureOr<dynamic> Function(List<dynamic> args);

/// Continues a waterfall. Calling it without arguments keeps the current
/// arguments; passing a list replaces them for the remaining listeners.
typedef WaterfallNext = FutureOr<dynamic> Function([List<dynamic> args]);

/// A waterfall listener. Calling [next] (and returning its result) keeps the
/// pipeline going; not calling it short-circuits the remaining listeners.
typedef WaterfallCallback = FutureOr<dynamic> Function(
  List<dynamic> args,
  WaterfallNext next,
);
