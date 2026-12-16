import 'dart:ui' show PlatformDispatcher;

bool get platformUses24Hour => PlatformDispatcher.instance.alwaysUse24HourFormat;
