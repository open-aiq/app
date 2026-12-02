import 'dart:async';

import 'package:flutter/widgets.dart';

/// Refreshes something on a timer, but only while someone can see it.
///
/// It runs while the app is in the foreground and the widget that owns it is
/// showing. A hidden tab or a screen covered by another one turns
/// [TickerMode] off, which pauses it. When it's showing again after missing a
/// tick, it ticks right away, so you come back to fresh data.
///
/// Call [watch] from `didChangeDependencies` and [dispose] from `dispose`.
class Poller with WidgetsBindingObserver {
  Poller({required this._interval, required this.onTick}) {
    WidgetsBinding.instance.addObserver(this);
  }

  final FutureOr<void> Function() onTick;

  Duration _interval;
  Timer? _timer;
  bool _started = false;

  /// A tick came due while paused; catch up when showing again.
  bool _missed = false;
  bool _visible = false;
  bool _foreground = _isForeground(WidgetsBinding.instance.lifecycleState);
  bool _disposed = false;

  bool get _active => !_disposed && _visible && _foreground;

  Duration get interval => _interval;

  /// Changes how often it ticks, e.g. faster while an update is under way.
  set interval(Duration value) {
    if (value == _interval) return;
    _interval = value;
    if (_timer != null) _restart();
  }

  /// Follows [TickerMode] for [context]; ticks at once the first time.
  void watch(BuildContext context) {
    _visible = TickerMode.valuesOf(context).enabled;
    _update();
  }

  /// Ticks now and restarts the interval, e.g. after a pull to refresh.
  void tickNow() {
    _tick();
    _restart();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = _isForeground(state);
    _update();
  }

  static bool _isForeground(AppLifecycleState? state) =>
      state == null ||
      state == AppLifecycleState.resumed ||
      state == AppLifecycleState.inactive;

  void _update() {
    // While paused the timer keeps running until the next tick comes due,
    // then only notes that it was missed.
    if (!_active) return;
    if (!_started || _missed) {
      _started = true;
      tickNow();
    } else if (_timer == null) {
      _restart();
    }
  }

  void _restart() {
    _timer?.cancel();
    _timer = Timer.periodic(_interval, (_) => _due());
  }

  void _due() {
    if (_active) {
      _tick();
    } else {
      _missed = true;
      _timer?.cancel();
      _timer = null;
    }
  }

  void _tick() {
    _missed = false;
    onTick();
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    WidgetsBinding.instance.removeObserver(this);
  }
}
