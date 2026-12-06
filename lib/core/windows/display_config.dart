import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

abstract final class DisplayConfig {
  static const _activePaths = 0x2;
  static const _virtualAware = 0x2 | 0x10 | 0x40;
  static const _invalidIndex = 0xffffffff;

  static final _user32 = DynamicLibrary.open('user32.dll');
  static final _sizes = _user32.lookupFunction<Int32 Function(Uint32, Pointer<Uint32>, Pointer<Uint32>),
      int Function(int, Pointer<Uint32>, Pointer<Uint32>)>('GetDisplayConfigBufferSizes');
  static final _query = _user32.lookupFunction<
      Int32 Function(Uint32, Pointer<Uint32>, Pointer<DISPLAYCONFIG_PATH_INFO>, Pointer<Uint32>,
          Pointer<DISPLAYCONFIG_MODE_INFO>, Pointer<Void>),
      int Function(int, Pointer<Uint32>, Pointer<DISPLAYCONFIG_PATH_INFO>, Pointer<Uint32>,
          Pointer<DISPLAYCONFIG_MODE_INFO>, Pointer<Void>)>('QueryDisplayConfig');
  static final _deviceInfo = _user32.lookupFunction<Int32 Function(Pointer<Uint8>), int Function(Pointer<Uint8>)>(
      'DisplayConfigGetDeviceInfo');

  static ({double desktop, double signal})? rates(String device) {
    try {
      return using((arena) {
        final config = _read(arena, _virtualAware);
        if (config == null) return null;
        for (var i = 0; i < config.paths; i++) {
          final path = config.path[i];
          if (_sourceName(arena, path) != device) continue;
          final target = path.targetInfo.modeInfoIdx >> 16;
          if (target == 0xffff || target >= config.modes) return null;
          final signal = config.mode[target].targetMode.targetVideoSignalInfo.vSyncFreq;
          return (desktop: _hz(path.targetInfo.refreshRate), signal: _hz(signal));
        }
        return null;
      });
    } catch (_) {
      return null;
    }
  }

  static File get _marker => File('${Directory.systemTemp.path}${Platform.pathSeparator}zerk_play_interface_refresh');

  static void markChanged(String device) {
    try {
      _marker.writeAsStringSync(device);
    } catch (_) {}
  }

  static void clearMark() {
    try {
      if (_marker.existsSync()) _marker.deleteSync();
    } catch (_) {}
  }

  static bool takeMark() {
    try {
      if (!_marker.existsSync()) return false;
      _marker.deleteSync();
      return true;
    } catch (_) {
      return false;
    }
  }

  static int setRefresh(String device, int hz, {int denominator = 1}) {
    try {
      return using((arena) {
        final config = _read(arena, _activePaths);
        if (config == null) return -1;
        var found = false;
        for (var i = 0; i < config.paths; i++) {
          final path = config.path[i];
          if (_sourceName(arena, path) != device) continue;
          path.targetInfo.refreshRate
            ..Numerator = hz
            ..Denominator = denominator;
          path.targetInfo.modeInfoIdx = _invalidIndex;
          found = true;
        }
        if (!found) return -1;
        return SetDisplayConfig(config.paths, config.path, config.modes, config.mode,
            SDC_APPLY | SDC_USE_SUPPLIED_DISPLAY_CONFIG | SDC_ALLOW_CHANGES);
      });
    } catch (_) {
      return -1;
    }
  }

  static int restoreSaved() {
    try {
      return SetDisplayConfig(0, nullptr, 0, nullptr, SDC_APPLY | SDC_USE_DATABASE_CURRENT);
    } catch (_) {
      return -1;
    }
  }

  static ({int paths, Pointer<DISPLAYCONFIG_PATH_INFO> path, int modes, Pointer<DISPLAYCONFIG_MODE_INFO> mode})? _read(
      Arena arena, int flags) {
    final pathCount = arena<Uint32>(), modeCount = arena<Uint32>();
    if (_sizes(flags, pathCount, modeCount) != 0) return null;
    final path = arena<DISPLAYCONFIG_PATH_INFO>(pathCount.value);
    final mode = arena<DISPLAYCONFIG_MODE_INFO>(modeCount.value);
    if (_query(flags, pathCount, path, modeCount, mode, nullptr) != 0) return null;
    return (paths: pathCount.value, path: path, modes: modeCount.value, mode: mode);
  }

  static String? _sourceName(Arena arena, DISPLAYCONFIG_PATH_INFO path) {
    const size = 84;
    final buffer = arena<Uint8>(size);
    buffer.cast<Int32>()[0] = 1;
    buffer.cast<Uint32>()[1] = size;
    buffer.cast<Uint32>()[2] = path.sourceInfo.adapterId.LowPart;
    buffer.cast<Int32>()[3] = path.sourceInfo.adapterId.HighPart;
    buffer.cast<Uint32>()[4] = path.sourceInfo.id;
    if (_deviceInfo(buffer) != 0) return null;
    return (buffer + 20).cast<Utf16>().toDartString();
  }

  static double _hz(DISPLAYCONFIG_RATIONAL rate) => rate.Denominator == 0 ? 0 : rate.Numerator / rate.Denominator;
}
