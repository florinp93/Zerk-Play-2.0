import 'package:flutter/foundation.dart';

abstract final class Phone {
  static const shortSide = 660.0;
  static const phoneLimit = 600.0;
  static const maxScale = 0.75;
  static const barHeight = 96.0;
  static const railWidth = 92.0;
  static const side = 28.0;
  static const playerHeight = 720.0;

  static bool handheld = false;
  static bool on = false;
  static bool portrait = false;

  static final playback = ValueNotifier<bool>(false);

  static bool get landscape => on && !portrait;

  static double right([double tv = 120]) => !on ? tv : (portrait || tv < 300 ? side : tv * 0.3);

  static double top(double tv) => !on ? tv : (portrait ? 36 : 26);

  static bool fits(double width, double height) =>
      handheld && !playback.value && (height > width || width < phoneLimit || height < phoneLimit);

  static bool playerFits(double width, double height) =>
      handheld && playback.value && width > height && height < phoneLimit;

  static double scaleFor(double width, double height) {
    final short = width < height ? width : height;
    return (short / shortSide).clamp(0.3, maxScale);
  }
}
