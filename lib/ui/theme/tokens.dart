import 'package:flutter/material.dart';

import '../core/phone.dart';

export '../core/phone.dart';

abstract final class Zc {
  static const background = Color(0xFF0B0B12);
  static const surface = Color(0xFF16161F);
  static const surfaceHigh = Color(0xFF1E1E2A);
  static const surfaceTop = Color(0xFF2A2A38);
  static const outline = Color(0x22FFFFFF);

  static const text = Color(0xFFFFFFFF);
  static const textMuted = Color(0xB3FFFFFF);
  static const textFaint = Color(0x73FFFFFF);

  static const defaultAccent = Color(0xFF6C63FF);
  static const defaultAccentSoft = Color(0xFF8E87FF);
  static const defaultAccentLabel = Color(0xFFB9B4FF);

  static Color accent = defaultAccent;
  static Color accentSoft = defaultAccentSoft;
  static Color accentLabel = defaultAccentLabel;

  static final accentChanged = ValueNotifier<int>(0);

  static void applyAccent(Color? colour) {
    if ((colour ?? defaultAccent) == accent) return;
    accent = colour ?? defaultAccent;
    accentSoft = colour == null ? defaultAccentSoft : Color.lerp(colour, const Color(0xFFFFFFFF), 0.22)!;
    accentLabel = colour == null ? defaultAccentLabel : Color.lerp(colour, const Color(0xFFFFFFFF), 0.5)!;
    accentChanged.value++;
  }

  static const request = Color(0xFFF5B544);
  static const requestDeep = Color(0xFF8A5A10);

  static const cinema = Color(0xFFFF8F6B);

  static const success = Color(0xFF3DDC97);
  static const danger = Color(0xFFFF5D6C);
  static const rating = Color(0xFFFFC94D);
  static const favorite = Color(0xFFFF3B5C);
  static const favoriteOnLight = Color(0xFFE0183C);
}

abstract final class Zs {
  static const pageInset = 72.0;
  static double get pageTop => Phone.top(110);
  static const railCollapsed = 40.0;
  static const railExpanded = 300.0;
  static const rowGap = 44.0;
  static const cardGap = 22.0;
  static const radius = 14.0;
  static const radiusLarge = 22.0;

  static const posterWidth = 200.0;
  static const landscapeWidth = 380.0;
}

abstract final class Zm {
  static const fast = Duration(milliseconds: 140);
  static const normal = Duration(milliseconds: 220);
  static const slow = Duration(milliseconds: 420);
  static const backdropDebounce = Duration(milliseconds: 260);
  static const curve = Curves.easeOutCubic;
}

abstract final class Zt {
  static const _base = TextStyle(fontFamily: 'Inter', color: Zc.text, height: 1.2, letterSpacing: 0);

  static final display = _base.copyWith(fontSize: 64, fontWeight: FontWeight.w700, height: 1.05, letterSpacing: -0.5);
  static final headline = _base.copyWith(fontSize: 40, fontWeight: FontWeight.w700, letterSpacing: -0.2);
  static final title = _base.copyWith(fontSize: 30, fontWeight: FontWeight.w600);
  static final rowTitle = _base.copyWith(fontSize: 26, fontWeight: FontWeight.w600, color: Zc.textMuted);
  static final body = _base.copyWith(fontSize: 22, height: 1.45, color: Zc.textMuted);
  static final label = _base.copyWith(fontSize: 20, fontWeight: FontWeight.w600);
  static final caption = _base.copyWith(fontSize: 18, color: Zc.textFaint);
  static final meta = _base.copyWith(fontSize: 21, fontWeight: FontWeight.w500, color: Zc.textMuted);
}

ThemeData buildTheme() {
  return ThemeData(
    brightness: Brightness.dark,
    fontFamily: 'Inter',
    scaffoldBackgroundColor: Zc.background,
    canvasColor: Zc.background,
    colorScheme: ColorScheme.dark(
      primary: Zc.accent,
      secondary: Zc.request,
      surface: Zc.surface,
      error: Zc.danger,
    ),
    focusColor: Colors.transparent,
    hoverColor: Colors.transparent,
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    textSelectionTheme: TextSelectionThemeData(cursorColor: Zc.accent),
  );
}
