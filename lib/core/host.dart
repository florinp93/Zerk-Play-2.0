import 'package:flutter/foundation.dart';

abstract final class Host {
  static bool get isWeb => kIsWeb;
  static bool get isWindows => !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;
  static bool get isAndroid => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  static bool get isLinux => !kIsWeb && defaultTargetPlatform == TargetPlatform.linux;
  static bool get isDesktop => isWindows || isLinux;
  static String get os => kIsWeb ? 'web' : defaultTargetPlatform.name;
  static String webDeviceName = 'Web';
  static String get deviceName => isWeb ? webDeviceName : isAndroid ? 'Android TV' : isLinux ? 'Linux' : 'Windows';
}
