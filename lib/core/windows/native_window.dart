import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../host.dart';

final class DisplayHdrStatus {
  const DisplayHdrStatus({this.supported = false, this.enabled = false});

  final bool supported;

  final bool enabled;
}

final class MonitorInfo {
  const MonitorInfo({
    required this.device,
    this.name = '',
    this.width = 0,
    this.height = 0,
    this.hz = 0,
    this.primary = false,
    this.current = false,
  });

  factory MonitorInfo.fromMap(Map<Object?, Object?> m) => MonitorInfo(
        device: m['device'] as String? ?? '',
        name: m['name'] as String? ?? '',
        width: m['width'] as int? ?? 0,
        height: m['height'] as int? ?? 0,
        hz: m['hz'] as int? ?? 0,
        primary: m['primary'] as bool? ?? false,
        current: m['current'] as bool? ?? false,
      );

  final String device;
  final String name;
  final int width;
  final int height;
  final int hz;
  final bool primary;
  final bool current;

  String get id => '$device|$name';
}

abstract final class NativeWindow {
  static const _channel = MethodChannel('zerk/window');

  static final fullScreen = ValueNotifier<bool>(false);

  static Future<bool> isFullScreen() async {
    final fs = Host.isDesktop && (await _channel.invokeMethod<bool>('isFullScreen') ?? false);
    fullScreen.value = fs;
    return fs;
  }

  static Future<void> fitToWorkArea() async {
    if (!Host.isWindows) return;
    try {
      if (await _channel.invokeMethod<bool>('fitToWorkArea') ?? false) {
        debugPrint('[window] the window was larger than the screen: resized to fit');
      }
    } catch (e) {
      debugPrint('[window] fitToWorkArea: $e');
    }
  }

  static Future<bool> close() async {
    if (!Host.isWindows) return false;
    try {
      return await _channel.invokeMethod<bool>('close') ?? false;
    } catch (e) {
      debugPrint('[window] close: $e');
      return false;
    }
  }

  static Future<void> setFullScreen(bool fullscreen) async {
    if (!Host.isDesktop) return;
    await _channel.invokeMethod('setFullScreen', fullscreen);
    fullScreen.value = fullscreen;
  }

  static Future<List<String>> gpus() async {
    if (!Host.isWindows) return const [];
    try {
      final gpus = (await _channel.invokeListMethod<Object?>('gpus') ?? const []).whereType<String>().toList();
      debugPrint('[window] graphics cards: ${gpus.join(' | ')}');
      return gpus;
    } on PlatformException {
      return const [];
    }
  }

  static Future<List<MonitorInfo>> monitors() async {
    if (!Host.isWindows) return const [];
    try {
      final list = await _channel.invokeListMethod<Object?>('monitors') ?? const [];
      return [for (final m in list) if (m is Map) MonitorInfo.fromMap(m)];
    } on PlatformException {
      return const [];
    } on MissingPluginException {
      return const [];
    }
  }

  static Future<bool> moveToMonitor(String device) async {
    if (!Host.isWindows) return false;
    try {
      return await _channel.invokeMethod<bool>('moveToMonitor', device) ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<bool> toggleFullScreen() async {
    final fs = !(await isFullScreen());
    await setFullScreen(fs);
    return fs;
  }

  static Future<DisplayHdrStatus> hdrStatus() async {
    if (!Host.isWindows) return const DisplayHdrStatus();
    try {
      final m = await _channel.invokeMapMethod<String, bool>('hdrStatus');
      return DisplayHdrStatus(supported: m?['supported'] ?? false, enabled: m?['enabled'] ?? false);
    } on PlatformException {
      return const DisplayHdrStatus();
    }
  }

  static Future<bool> setHdr(bool enabled) async {
    if (!Host.isWindows) return false;
    try {
      return await _channel.invokeMethod<bool>('setHdr', enabled) ?? false;
    } on PlatformException {
      return false;
    }
  }

  static Future<bool> waitForHdr(bool enabled, {Duration timeout = const Duration(seconds: 4)}) async {
    final end = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(end)) {
      if ((await hdrStatus()).enabled == enabled) return true;
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
    return false;
  }
}
