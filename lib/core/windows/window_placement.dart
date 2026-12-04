import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../host.dart';
import 'display_choice.dart';
import 'native_window.dart';

abstract final class WindowPlacement {
  static const _lastKey = 'window.lastMonitor';

  static Future<void> restore(String chosen) async {
    if (!Host.isWindows) return;
    final id = chosen.isNotEmpty ? chosen : (await SharedPreferences.getInstance()).getString(_lastKey) ?? '';
    if (id.isNotEmpty) await moveTo(id);
  }

  static Future<bool> moveTo(String id) async {
    if (!Host.isWindows || id.isEmpty) return false;
    final target = pickMonitor(await NativeWindow.monitors(), id);
    if (target == null) {
      debugPrint('[window] monitor $id is not connected');
      return false;
    }
    if (target.current) return true;
    debugPrint('[window] moving to ${target.device} (${target.name})');
    return NativeWindow.moveToMonitor(target.device);
  }

  static Future<void> remember() async {
    if (!Host.isWindows) return;
    final current = (await NativeWindow.monitors()).where((m) => m.current).firstOrNull;
    if (current != null) await (await SharedPreferences.getInstance()).setString(_lastKey, current.id);
  }
}
