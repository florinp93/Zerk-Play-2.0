import 'dart:ui' show PlatformDispatcher;

import 'package:intl/intl.dart';

import '../../app/app_settings.dart';
import '../../core/host.dart';

abstract final class ClockFormat {
  static ClockStyle style = ClockStyle.auto;

  static bool get uses24Hour => switch (style) {
        ClockStyle.h12 => false,
        ClockStyle.h24 => true,
        ClockStyle.auto => !Host.isAndroid || PlatformDispatcher.instance.alwaysUse24HourFormat,
      };

  static DateFormat of(String locale) => uses24Hour ? DateFormat.Hm(locale) : DateFormat('h:mm a', locale);

  static String time(String locale, DateTime t) => of(locale).format(t);
}
