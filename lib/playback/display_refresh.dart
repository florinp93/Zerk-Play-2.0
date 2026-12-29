import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:win32/win32.dart';

import '../core/windows/display_config.dart';
import 'kept_display.dart';

typedef RefreshMatch = ({double hz, double signal});

final class DisplayRefreshMatcher {
  static String? _device;
  static bool _viaConfig = false;
  static SavedRefresh? _saved;

  RefreshMatch? matchFrameRate(double fps, {int? hwnd, bool highest = false}) {
    if (!Platform.isWindows || fps < 10 || fps > 121) return null;
    return using((arena) {
      final device = DisplayConfig.deviceOf(hwnd ?? DisplayConfig.appWindow());
      if (device == null) {
        debugPrint('[refresh] the app window or its display was not found, leaving the refresh rate alone');
        return null;
      }
      if (_device != null && _device != device) {
        debugPrint('[refresh] the app moved from $_device to $device');
        _restore();
      }
      final devName = device.toNativeUtf16(allocator: arena);

      final current = arena<DEVMODE>()..ref.dmSize = sizeOf<DEVMODE>();
      if (EnumDisplaySettings(devName, ENUM_CURRENT_SETTINGS, current) == 0) return null;
      final w = current.ref.dmPelsWidth, h = current.ref.dmPelsHeight;
      final bpp = current.ref.dmBitsPerPel;

      final rates = DisplayConfig.rates(device);
      final desktopHz = actualHz(current.ref.dmDisplayFrequency);
      final signalHz = rates == null || rates.signal <= 0 ? desktopHz : rates.signal;
      debugPrint('[refresh] ${fps.toStringAsFixed(3)} fps video on $device, now ${w}x$h, '
          'desktop ${desktopHz.toStringAsFixed(3)} Hz, signal ${signalHz.toStringAsFixed(3)} Hz');

      if (fits(desktopHz, fps, highest: highest) && fits(signalHz, fps, highest: highest)) {
        debugPrint('[refresh] current rate already fits');
        return null;
      }

      final mode = arena<DEVMODE>()..ref.dmSize = sizeOf<DEVMODE>();
      final available = <int>{};
      for (var i = 0; EnumDisplaySettings(devName, i, mode) != 0; i++) {
        final m = mode.ref;
        if (m.dmPelsWidth == w && m.dmPelsHeight == h && m.dmBitsPerPel == bpp) available.add(m.dmDisplayFrequency);
      }
      final best = pickRate(available, fps, highest: highest);
      if (best == null) {
        debugPrint('[refresh] no mode matches ${fps.toStringAsFixed(3)} fps at ${w}x$h');
        return null;
      }
      final target = actualHz(best);
      final ntsc = target != best.toDouble();
      if (_device != device) _saved = DisplayConfig.refreshOf(device);
      DisplayConfig.markChanged(device);
      final rc = DisplayConfig.setRefresh(device, ntsc ? (best + 1) * 1000 : best, denominator: ntsc ? 1001 : 1);
      if (rc == 0) {
        _viaConfig = true;
      } else {
        DisplayConfig.clearMark();
        debugPrint('[refresh] display config switch of $device to ${target.toStringAsFixed(3)} Hz failed ($rc), '
            'using the display mode');
        current.ref
          ..dmDisplayFrequency = best
          ..dmFields = DM_DISPLAYFREQUENCY | DM_PELSWIDTH | DM_PELSHEIGHT;
        final cds = ChangeDisplaySettingsEx(devName, current, NULL, CDS_FULLSCREEN, nullptr);
        if (cds != DISP_CHANGE_SUCCESSFUL) {
          debugPrint('[refresh] ChangeDisplaySettingsEx($device, $best Hz) failed: $cds');
          return null;
        }
        _viaConfig = false;
      }
      _device = device;
      KeptDisplay.restoreRefresh = _restore;

      final after = DisplayConfig.rates(device);
      final signal = after == null || after.signal <= 0 ? target : after.signal;
      final real = (signal - target).abs() < 0.05;
      debugPrint('[refresh] switched $device to ${target.toStringAsFixed(3)} Hz '
          'via ${_viaConfig ? 'display config' : 'display mode'}: '
          '${after == null ? 'signal unknown' : 'desktop ${after.desktop.toStringAsFixed(3)} Hz, signal ${after.signal.toStringAsFixed(3)} Hz'}'
          '${real ? '' : ' (the display did not take the new rate)'}');
      return (hz: target, signal: signal);
    });
  }

  static ({double desktop, double signal})? currentRates({int? hwnd}) {
    if (!Platform.isWindows) return null;
    return using((arena) {
      final device = DisplayConfig.deviceOf(hwnd ?? DisplayConfig.appWindow());
      if (device == null) return null;
      final mode = arena<DEVMODE>()..ref.dmSize = sizeOf<DEVMODE>();
      if (EnumDisplaySettings(device.toNativeUtf16(allocator: arena), ENUM_CURRENT_SETTINGS, mode) == 0) return null;
      final desktop = actualHz(mode.ref.dmDisplayFrequency);
      final rates = DisplayConfig.rates(device);
      return (desktop: desktop, signal: rates == null || rates.signal <= 0 ? desktop : rates.signal);
    });
  }

  void restore() => _restore();

  void keep() {
    if (_device == null) return;
    debugPrint('[refresh] keeping $_device in its playback mode');
    KeptDisplay.restoreRefresh = _restore;
  }

  static void _restore() {
    final device = _device;
    if (device == null) return;
    _device = null;
    KeptDisplay.restoreRefresh = null;
    final saved = _saved;
    _saved = null;
    if (_viaConfig) {
      _viaConfig = false;
      final result = DisplayConfig.restore(device, saved);
      DisplayConfig.clearMark();
      debugPrint('[refresh] restored $device $result');
      return;
    }
    final rc = using((arena) => ChangeDisplaySettingsEx(device.toNativeUtf16(allocator: arena), nullptr, NULL, 0, nullptr));
    debugPrint('[refresh] restored $device to its desktop mode (rc $rc)');
  }

  static int? pickRate(Iterable<int> rates, double fps, {bool highest = false}) {
    final fits = rates.where((hz) => multipleOf(actualHz(hz), fps) != null).toList()..sort();
    if (!highest) return fits.isEmpty ? null : fits.first;
    final repeated = fits.where((hz) => multipleOf(actualHz(hz), fps)! >= 2);
    return repeated.isEmpty ? null : repeated.last;
  }

  static bool fits(double hz, double fps, {bool highest = false}) {
    final k = multipleOf(hz, fps);
    return k != null && (!highest || k >= 2);
  }

  static double actualHz(int hz) =>
      const {23, 29, 47, 59, 71, 95, 119, 143, 191, 239}.contains(hz) ? (hz + 1) * 1000 / 1001 : hz.toDouble();

  static int? multipleOf(double hz, double fps) {
    for (var k = 1; k <= 10; k++) {
      if ((hz - fps * k).abs() < 0.02 * k) return k;
    }
    return null;
  }
}
