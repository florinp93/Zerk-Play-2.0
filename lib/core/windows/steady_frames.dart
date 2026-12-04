import 'dart:async';
import 'dart:ffi';
import 'dart:ui' show FramePhase;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../host.dart';
import 'native_window.dart';

abstract final class SteadyFrames {
  static bool _enabled = false;
  static bool _paused = false;
  static bool _visible = true;
  static Ticker? _ticker;
  static AppLifecycleListener? _lifecycle;
  static Timer? _report;
  static final _starts = <int>[];
  static int _build = 0;
  static int _raster = 0;
  static bool _counting = false;

  static final _winmm = DynamicLibrary.open('winmm.dll');
  static final _beginPeriod = _winmm.lookupFunction<Uint32 Function(Uint32), int Function(int)>('timeBeginPeriod');
  static final _endPeriod = _winmm.lookupFunction<Uint32 Function(Uint32), int Function(int)>('timeEndPeriod');

  static void setEnabled(bool on) {
    if (!Host.isWindows) return;
    _install();
    if (on == _enabled) return;
    _enabled = on;
    _sync();
  }

  static void pause() {
    if (!Host.isWindows) return;
    _paused = true;
    _sync();
  }

  static void resume() {
    if (!Host.isWindows) return;
    _paused = false;
    _sync();
  }

  static void _install() {
    if (_lifecycle != null) return;
    NativeWindow.fullScreen.addListener(_sync);
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        _visible = state == AppLifecycleState.resumed || state == AppLifecycleState.inactive;
        _sync();
      },
    );
    SchedulerBinding.instance.addTimingsCallback(_count);
  }

  static bool get _wanted => _enabled && !_paused && _visible && NativeWindow.fullScreen.value;

  static void _sync() {
    final ticker = _ticker;
    if (_wanted) {
      if (ticker != null && ticker.isActive) return;
      final next = ticker ?? (_ticker = Ticker((_) {}, debugLabel: 'steady frames'));
      next.start();
      _beginPeriod(1);
      _measure();
      debugPrint('[pacing] steady frames on');
    } else if (ticker != null && ticker.isActive) {
      ticker.stop();
      _endPeriod(1);
      _report?.cancel();
      _counting = false;
      debugPrint('[pacing] steady frames off (${_paused ? 'video playing' : !_visible ? 'window hidden' : !_enabled ? 'setting off' : 'not in full screen'})');
    }
  }

  static void _measure() {
    _report?.cancel();
    _starts.clear();
    _build = 0;
    _raster = 0;
    _counting = true;
    _report = Timer(const Duration(seconds: 5), () {
      _counting = false;
      debugPrint('[pacing] ${_summary()}');
    });
  }

  static String _summary() {
    final n = _starts.length;
    if (n < 3) return 'only $n frames in 5 s';
    _starts.sort();
    final gaps = [for (var i = 1; i < n; i++) (_starts[i] - _starts[i - 1]) / 1000]..sort();
    String at(double q) => gaps[((gaps.length - 1) * q).round()].toStringAsFixed(1);
    return '${(n / 5).toStringAsFixed(1)} frames per second in 5 s, frame gaps ${at(0.05)}/${at(0.5)}/${at(0.95)} ms '
        '(5th/50th/95th), average build ${(_build / n / 1000).toStringAsFixed(1)} ms, raster ${(_raster / n / 1000).toStringAsFixed(1)} ms';
  }

  static void _count(List<FrameTiming> timings) {
    if (!_counting) return;
    for (final t in timings) {
      _starts.add(t.timestampInMicroseconds(FramePhase.vsyncStart));
      _build += t.buildDuration.inMicroseconds;
      _raster += t.rasterDuration.inMicroseconds;
    }
  }
}
