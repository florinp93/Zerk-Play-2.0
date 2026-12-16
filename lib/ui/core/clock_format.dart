import 'package:intl/intl.dart';

import '../../app/app_settings.dart';
import '../../core/host.dart';
import 'clock_platform_stub.dart' if (dart.library.ui) 'clock_platform_flutter.dart';

abstract final class ClockFormat {
  static ClockStyle style = ClockStyle.auto;

  static bool get uses24Hour => switch (style) {
        ClockStyle.h12 => false,
        ClockStyle.h24 => true,
        ClockStyle.auto => !Host.isAndroid || platformUses24Hour,
      };

  static DateFormat of(String locale) => uses24Hour ? DateFormat.Hm(locale) : DateFormat('h:mm a', locale);

  static String time(String locale, DateTime t) => of(locale).format(t);
}
