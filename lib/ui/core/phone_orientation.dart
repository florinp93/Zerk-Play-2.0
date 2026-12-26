import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../core/host.dart';
import 'phone.dart';

abstract final class PhoneOrientation {
  static const _channel = MethodChannel('zerk/orientation');

  static Future<void> install() async {
    if (!Host.isAndroid) return;
    try {
      Phone.handheld = await _channel.invokeMethod<bool>('handheld') ?? false;
    } catch (e) {
      debugPrint('[orientation] $e');
    }
    if (!Phone.handheld) return;
    Phone.playback.addListener(_apply);
    _apply();
  }

  static void _apply() {
    unawaited(_channel.invokeMethod<void>('free', !Phone.playback.value).catchError((Object e) {
      debugPrint('[orientation] $e');
    }));
  }
}
