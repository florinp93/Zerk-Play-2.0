import 'dart:async';
import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:flutter/widgets.dart';
import 'package:win32/win32.dart';

import '../core/host.dart';
import '../core/windows/display_choice.dart';
import '../core/windows/native_window.dart';
import 'kept_display.dart';

abstract final class InterfaceRefresh {
  static int _target = 0;
  static String? _device;
  static bool _paused = false;
  static bool _hidden = false;
  static bool _applying = false;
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

  static bool get _wanted =>
      _target > 0 && !_paused && !_hidden && NativeWindow.fullScreen.value && KeptDisplay.restoreRefresh == null;

  static void _sync() {
    if (_wanted) {
      unawaited(apply());
    } else {
      release();
    }
  }

  static Future<void> apply() async {
    if (!Host.isWindows || _applying || _device != null || !_wanted) return;
    _applying = true;
    try {
      final monitor = (await NativeWindow.monitors()).where((m) => m.current).firstOrNull;
      if (monitor == null || _device != null || !_wanted) return;
      _switch(monitor.device, _target);
    } finally {
      _applying = false;
    }
  }

  static void release() {
    final device = _device;
    if (device == null) return;
    _device = null;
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
      debugPrint('[refresh] interface mode $hz Hz on $device');
      _device = device;
    });
  }
}
