import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../theme/tokens.dart';

abstract final class GlowCache {
  static const spread = 40.0;
  static const _sigma = 15.0;
  static final _images = <(int, double), ui.Image>{};

  static ui.Image of(Color color, double radius) => _images.putIfAbsent((color.toARGB32(), radius), () {
        final core = radius * 2 + 4;
        final size = core + spread * 2;
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(spread, spread, core, core), Radius.circular(radius)),
          Paint()
            ..color = color
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, _sigma),
        );
        final picture = recorder.endRecording();
        final image = picture.toImageSync(size.ceil(), size.ceil());
        picture.dispose();
        return image;
      });
}

class GlowPainter extends CustomPainter {
  GlowPainter({required this.color, required this.radius, required this.strength});

  final Color color;
  final double radius;
  final double strength;

  @override
  void paint(Canvas canvas, Size size) {
    if (strength <= 0.01) return;
    final image = GlowCache.of(color, radius);
    const s = GlowCache.spread;
    final edge = s + radius + 1;
    final w = image.width.toDouble();
    final center = Rect.fromLTRB(edge, edge, w - edge, w - edge);
    final dst = Rect.fromLTRB(-s, -s, size.width + s, size.height + s);
    canvas.drawImageNine(image, center, dst, Paint()..color = Color.fromRGBO(255, 255, 255, strength.clamp(0, 1)));
  }

  @override
  bool shouldRepaint(GlowPainter old) => old.strength != strength || old.color != color || old.radius != radius;
}

class FocusGlow extends StatelessWidget {
  const FocusGlow({
    super.key,
    required this.focused,
    required this.radius,
    required this.child,
    this.color,
    this.strength = 0.6,
    this.duration = const Duration(milliseconds: 220),
  });

  final bool focused;
  final double radius;
  final Color? color;
  final double strength;
  final Duration duration;
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(end: focused ? 1 : 0),
        duration: duration,
        curve: Curves.easeOutCubic,
        child: child,
        builder: (context, t, child) => CustomPaint(
          painter: GlowPainter(color: color ?? Zc.accent, radius: radius, strength: t * strength),
          child: child,
        ),
      );
}
