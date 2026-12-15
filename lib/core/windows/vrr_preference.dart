import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:win32/win32.dart';

import '../host.dart';

const _token = 'VRROptimizeEnable';

String withVrrOff(String current) => '${withoutVrrToken(current)}$_token=0;';

String withoutVrrToken(String current) => [
      for (final part in current.split(';'))
        if (part.trim().isNotEmpty && part.split('=').first.trim() != _token) '${part.trim()};',
    ].join();

bool hasVrrOff(String current) =>
    current.split(';').any((part) => part.replaceAll(' ', '') == '$_token=0');

abstract final class VrrPreference {
  static const _key = r'Software\Microsoft\DirectX\UserGpuPreferences';

  static const _packaged = bool.fromEnvironment('MS_STORE');

  static void apply(bool off) {
    if (!Host.isWindows || _packaged) return;
    try {
      final exe = Platform.resolvedExecutable;
      final current = _read(exe);
      if (off) {
        if (current != null && hasVrrOff(current)) return;
        final next = withVrrOff(current ?? '');
        debugPrint('[vrr] turning variable refresh off for $exe ("${current ?? ''}" -> "$next", rc ${_write(exe, next)})');
        return;
      }
      if (current == null || !hasVrrOff(current)) return;
      final next = withoutVrrToken(current);
      debugPrint('[vrr] turning variable refresh back on for $exe ("$current" -> "$next", rc ${_write(exe, next)})');
    } catch (e) {
      debugPrint('[vrr] preference failed: $e');
    }
  }

  static String? read() {
    if (!Host.isWindows) return null;
    try {
      return _read(Platform.resolvedExecutable);
    } catch (_) {
      return null;
    }
  }

  static String? _read(String exe) => using((arena) {
        final size = arena<Uint32>()..value = 0;
        final key = _key.toNativeUtf16(allocator: arena), name = exe.toNativeUtf16(allocator: arena);
        if (RegGetValue(HKEY_CURRENT_USER, key, name, RRF_RT_REG_SZ, nullptr, nullptr, size) != ERROR_SUCCESS) return null;
        final data = arena<Uint8>(size.value + 2);
        if (RegGetValue(HKEY_CURRENT_USER, key, name, RRF_RT_REG_SZ, nullptr, data, size) != ERROR_SUCCESS) return null;
        return data.cast<Utf16>().toDartString();
      });

  static int _write(String exe, String value) => using((arena) {
        final handle = arena<IntPtr>();
        final rc = RegCreateKeyEx(HKEY_CURRENT_USER, _key.toNativeUtf16(allocator: arena), 0, nullptr, 0,
            KEY_QUERY_VALUE | KEY_SET_VALUE, nullptr, handle, nullptr);
        if (rc != ERROR_SUCCESS) return rc;
        try {
          final name = exe.toNativeUtf16(allocator: arena);
          if (value.isEmpty) return RegDeleteValue(handle.value, name);
          final data = value.toNativeUtf16(allocator: arena);
          return RegSetValueEx(handle.value, name, 0, REG_SZ, data.cast(), (value.length + 1) * 2);
        } finally {
          RegCloseKey(handle.value);
        }
      });
}
