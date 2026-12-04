import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/widgets.dart';
import 'package:win32/win32.dart';

import '../core/host.dart';
import '../core/windows/display_choice.dart';
import '../core/windows/display_config.dart';
import '../core/windows/native_window.dart';
import 'kept_display.dart';

abstract final class InterfaceRefresh {
  static int _target = 0;
  static String? _device;
  static bool _paused = false;
  static bool _hidden = false;
  static bool _applying = false;
  static int _hz = 0;
  static int _retries = 0;
  static String _blocked = '';
  static Timer? _verify;
  static bool _viaConfig = false;
  static AppLifecycleListener? _lifecycle;

  static void setTarget(int hz) {
    if (!Host.isWindows) return;
    _install();
    if (hz == _target) return;
    _target = hz;
    release();
    unawaited(apply());
  }

  static void pause() {
    if (!Host.isWindows) return;
    _paused = true;
    release();
  }

  static void resume() {
    if (!Host.isWindows) return;
    _paused = false;
    _sync();
  }

  static void restart() {
    if (!Host.isWindows) return;
    release();
    _sync();
  }

  static Future<List<int>> options() async {
    if (!Host.isWindows) return const [];
    final monitor = (await NativeWindow.monitors()).where((m) => m.current).firstOrNull;
    if (monitor == null) return const [];
    final modes = _modes(monitor.device);
    return modes == null ? const [] : interfaceRateOptions(modes.rates, modes.defaultHz);
  }

  static void _install() {
    if (_lifecycle != null) return;
    _recover();
    NativeWindow.fullScreen.addListener(_sync);
    _lifecycle = AppLifecycleListener(
      onHide: () {
        _hidden = true;
        release();
      },
      onShow: () {
        _hidden = false;
        _sync();
      },
      onResume: _sync,
    );
  }

  static File get _marker => File('${Directory.systemTemp.path}${Platform.pathSeparator}zerk_play_interface_refresh');

  static void _recover() {
    try {
      if (!_marker.existsSync()) return;
      _marker.deleteSync();
      debugPrint('[refresh] restoring the saved display mode left by a previous run (rc ${DisplayConfig.restoreSaved()})');
    } catch (_) {}
  }

  static String _rates(String device) {
    final rates = DisplayConfig.rates(device);
    if (rates == null) return 'now ${_currentHz(device)} Hz';
    return 'desktop ${rates.desktop.toStringAsFixed(2)} Hz, signal ${rates.signal.toStringAsFixed(2)} Hz';
  }

  static String get _blocker => _target <= 0
      ? ''
      : _paused
          ? 'video playing'
          : _hidden
              ? 'window hidden'
              : !NativeWindow.fullScreen.value
                  ? 'not in full screen'
                  : KeptDisplay.restoreRefresh != null
                      ? 'keeping the last video rate'
                      : '';

  static bool get _wanted => _target > 0 && _blocker.isEmpty;

  static void _note() {
    final blocker = _blocker;
    if (blocker == _blocked) return;
    _blocked = blocker;
    if (_target > 0 && blocker.isNotEmpty) debugPrint('[refresh] interface mode $_target Hz waits: $blocker');
  }

  static void _sync() {
    _note();
    if (_wanted) {
      _retries = 0;
      unawaited(apply());
    } else {
      release();
    }
  }

  static Future<void> apply() async {
    _note();
    if (!Host.isWindows || _applying || _device != null || !_wanted) return;
    _applying = true;
    try {
      final monitor = (await NativeWindow.monitors()).where((m) => m.current).firstOrNull;
      if (monitor == null) debugPrint('[refresh] interface mode: no current monitor');
      if (monitor == null || _device != null || !_wanted) return;
      _switch(monitor.device, _target);
    } finally {
      _applying = false;
    }
  }

  static void _check() {
    final device = _device;
    if (device == null) return;
    final now = _currentHz(device);
    if (now == null || now == _hz) {
      debugPrint('[refresh] $device after 2 s: ${_rates(device)}');
      return;
    }
    debugPrint('[refresh] $device went back to $now Hz after the $_hz Hz interface mode');
    _device = null;
    if (_retries++ < 2) unawaited(apply());
  }

  static int? _currentHz(String device) => using((arena) {
        final mode = arena<DEVMODE>()..ref.dmSize = sizeOf<DEVMODE>();
        if (EnumDisplaySettings(device.toNativeUtf16(allocator: arena), ENUM_CURRENT_SETTINGS, mode) == 0) return null;
        return mode.ref.dmDisplayFrequency;
      });

  static void release() {
    _verify?.cancel();
    final device = _device;
    if (device == null) return;
    _device = null;
    if (_viaConfig) {
      _viaConfig = false;
      final rc = DisplayConfig.restoreSaved();
      try {
        _marker.deleteSync();
      } catch (_) {}
      debugPrint('[refresh] interface mode released on $device (rc $rc, ${_rates(device)})');
      return;
    }
    final rc = using((arena) => ChangeDisplaySettingsEx(device.toNativeUtf16(allocator: arena), nullptr, NULL, 0, nullptr));
    debugPrint('[refresh] interface mode released on $device (rc $rc)');
  }

  static ({List<int> rates, int defaultHz})? _modes(String device) => using((arena) {
        final name = device.toNativeUtf16(allocator: arena);
        final base = arena<DEVMODE>()..ref.dmSize = sizeOf<DEVMODE>();
        if (EnumDisplaySettings(name, ENUM_REGISTRY_SETTINGS, base) == 0) return null;
        final w = base.ref.dmPelsWidth, h = base.ref.dmPelsHeight, bpp = base.ref.dmBitsPerPel;
        final mode = arena<DEVMODE>()..ref.dmSize = sizeOf<DEVMODE>();
        final rates = <int>{};
        for (var i = 0; EnumDisplaySettings(name, i, mode) != 0; i++) {
          final m = mode.ref;
          if (m.dmPelsWidth == w && m.dmPelsHeight == h && m.dmBitsPerPel == bpp) rates.add(m.dmDisplayFrequency);
        }
        return (rates: rates.toList(), defaultHz: base.ref.dmDisplayFrequency);
      });

  static void _switch(String device, int target) {
    using((arena) {
      final name = device.toNativeUtf16(allocator: arena);
      final modes = _modes(device);
      if (modes == null) return;
      final hz = interfaceModeFor(modes.rates, modes.defaultHz, target);
      if (hz == null) {
        debugPrint('[refresh] no $target Hz interface mode below ${modes.defaultHz} Hz on $device');
        return;
      }
      final before = _rates(device);
      try {
        _marker.writeAsStringSync(device);
      } catch (_) {}
      final config = DisplayConfig.setRefresh(device, hz);
      if (config == 0) {
        debugPrint('[refresh] interface mode $hz Hz on $device (was $before, now ${_rates(device)})');
        _viaConfig = true;
        _started(device, hz);
        return;
      }
      try {
        _marker.deleteSync();
      } catch (_) {}
      debugPrint('[refresh] display config switch to $hz Hz failed on $device ($config), using the display mode');
      final mode = arena<DEVMODE>()..ref.dmSize = sizeOf<DEVMODE>();
      if (EnumDisplaySettings(name, ENUM_REGISTRY_SETTINGS, mode) == 0) return;
      mode.ref
        ..dmDisplayFrequency = hz
        ..dmFields = DM_DISPLAYFREQUENCY | DM_PELSWIDTH | DM_PELSHEIGHT;
      final rc = ChangeDisplaySettingsEx(name, mode, NULL, CDS_FULLSCREEN, nullptr);
      if (rc != DISP_CHANGE_SUCCESSFUL) {
        debugPrint('[refresh] interface mode $hz Hz failed on $device: $rc');
        return;
      }
      debugPrint('[refresh] interface mode $hz Hz on $device (${_rates(device)})');
      _started(device, hz);
    });
  }

  static void _started(String device, int hz) {
    _device = device;
    _hz = hz;
    _verify?.cancel();
    _verify = Timer(const Duration(seconds: 2), _check);
  }
}
