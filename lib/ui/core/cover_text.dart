import 'package:flutter/widgets.dart';

abstract final class CoverText {
  static bool title = true;
  static bool year = true;

  static bool get any => title || year;

  static int get lines => (title ? 1 : 0) + (year ? 1 : 0);

  static void apply({required bool title, required bool year}) {
    CoverText.title = title;
    CoverText.year = year;
  }

  static double get rowExtent => any ? 18 + (title ? 26 : 0) + (year ? 22 : 0) : 0;

  static double gridSpace(BuildContext context) {
    if (!any) return 4;
    final scale = MediaQuery.textScalerOf(context).scale(1);
    return rowExtent + 4 + 24 * lines * (scale - 1).clamp(0.0, 2.0);
  }
}
