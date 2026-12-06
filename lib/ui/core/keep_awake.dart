import 'package:flutter/services.dart';

import '../../core/host.dart';

abstract final class KeepAwake {
  static const _channel = MethodChannel('zerk/keep_awake');
  static bool? _on;

  static Future<void> set(bool on) async {
    if (!Host.isAndroid || _on == on) return;
    _on = on;
    try {
      await _channel.invokeMethod<void>('set', on);
    } on MissingPluginException {
      _on = null;
    } on PlatformException {
      _on = null;
    }
  }
}
