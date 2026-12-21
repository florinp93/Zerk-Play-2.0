import 'dart:async';

import 'player_backend.dart';
import 'player_settings.dart';

abstract final class SubtitleStyle {
  static const reference = 720.0;
  static const fontSize = 54.0;
  static const outline = 2.0;
  static const shadow = 2.0;

  static const white = 0xFFFFFFFF;
  static const yellow = 0xFFFFE14D;
  static const lightGrey = 0xFFD6D6D6;
  static const cyan = 0xFF7FE8FF;
  static const green = 0xFF8CF29B;
  static const colors = [white, yellow, lightGrey, cyan, green];
  static const custom = -1;
  static const outlineColor = 0xFF000000;
  static const shadowColor = 0xFF000000;

  static const boxPadding = 4.0;

  static const minScale = 0.25;
  static const maxScale = 1.5;
  static const scaleStep = 0.05;

  static const marks = [0.25, 0.5, 0.75, 1.0, 1.25, 1.5];

  static List<double> get scales => [for (var i = 0; minScale + i * scaleStep <= maxScale + 1e-9; i++) step(minScale, i)];

  static double step(double scale, int steps) =>
      ((scale + steps * scaleStep).clamp(minScale, maxScale) * 100).roundToDouble() / 100;

  static String percent(double scale) => '${(scale * 100).round()}%';

  static void applyScale(PlayerBackend player, String? arg, {bool save = false}) {
    final scale = double.tryParse(arg ?? '');
    if (scale == null) return;
    player.setSubtitleScale(scale);
    if (save) unawaited(PlayerSettings.load().then((p) => p.copyWith(subtitleScale: scale).save()));
  }

  static int? parseHex(String input) {
    final match = RegExp(r'^#?([0-9a-fA-F]{6})$').firstMatch(input.trim());
    if (match == null) return null;
    return 0xFF000000 | int.parse(match.group(1)!, radix: 16);
  }

  static String formatHex(int argb) => '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

  static int boxColor(PlayerSettings s) => ((s.subtitleBackgroundOpacity.clamp(0.0, 1.0) * 255).round() << 24) & 0xFF000000;

  static Map<String, String> mpvOptions(PlayerSettings s) => {
        'sub-font': 'Arial',
        'sub-bold': s.subtitleBold ? 'yes' : 'no',
        'sub-font-size': fontSize.toStringAsFixed(0),
        'sub-color': _mpvColor(s.subtitleColor),
        if (s.subtitleBackground) ...{
          'sub-border-style': 'opaque-box',
          'sub-border-color': _mpvColor(boxColor(s)),
          'sub-border-size': '$boxPadding',
          'sub-shadow-offset': '0',
        } else ...{
          'sub-border-style': 'outline-and-shadow',
          'sub-border-color': _mpvColor(outlineColor),
          'sub-border-size': '$outline',
          'sub-shadow-offset': '$shadow',
        },
        'sub-shadow-color': _mpvColor(shadowColor),
        'sub-blur': '0',
        'sub-back-color': '#00000000',
        'sub-scale': s.subtitleScale.toStringAsFixed(2),
        'sub-margin-y': '${s.subtitleBottomMargin}',
        'sub-ass-override': s.overrideAssStyles ? 'force' : 'scale',
      };

  static Map<String, Object> androidStyle(PlayerSettings s) => {
        'textSizeFraction': fontSize / reference * s.subtitleScale,
        'bottomPaddingFraction': s.subtitleBottomMargin / reference,
        'shadowOffsetFraction': shadow / reference * s.subtitleScale,
        'textColor': s.subtitleColor,
        'bold': s.subtitleBold,
        'outlineColor': outlineColor,
        'shadowColor': shadowColor,
        'background': s.subtitleBackground,
        'backgroundColor': boxColor(s),
        'applyEmbeddedStyles': !s.overrideAssStyles,
      };

  static String _mpvColor(int argb) => '#${argb.toRadixString(16).padLeft(8, '0').toUpperCase()}';

  static const _webScale = 0.8;

  static const _webExtraMargin = 20;

  static double webBottomFraction(PlayerSettings s) => (s.subtitleBottomMargin + _webExtraMargin) / reference;

  static String webCueCss(PlayerSettings s) {
    String vh(double units) => '${(units / reference * 100 * s.subtitleScale * _webScale).toStringAsFixed(3)}vh';
    final css = <String>[
      'color: ${_cssColor(s.subtitleColor)}',
      'font-family: Arial, Helvetica, sans-serif',
      'font-weight: ${s.subtitleBold ? 700 : 400}',
      'font-size: ${vh(fontSize)}',
      'line-height: 1.25',
    ];
    if (s.subtitleBackground) {
      css.addAll(['background-color: ${_cssColor(boxColor(s))}', 'text-shadow: none']);
    } else {
      final o = vh(outline), sh = vh(shadow), c = _cssColor(outlineColor);
      css.addAll([
        'background-color: transparent',
        'text-shadow: '
            '-$o -$o 0 $c, 0 -$o 0 $c, $o -$o 0 $c, -$o 0 0 $c, $o 0 0 $c, '
            '-$o $o 0 $c, 0 $o 0 $c, $o $o 0 $c, $sh $sh 0 ${_cssColor(shadowColor)}',
      ]);
    }
    return css.join('; ');
  }

  static String _cssColor(int argb) =>
      'rgba(${(argb >> 16) & 0xFF}, ${(argb >> 8) & 0xFF}, ${argb & 0xFF}, ${(((argb >> 24) & 0xFF) / 255).toStringAsFixed(3)})';
}
