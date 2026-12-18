import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../app/app_services.dart';
import '../../core/host.dart';
import '../core/effects.dart';

const _effects = {'snow', 'leaves', 'embers', 'hearts', 'confetti'};
const _badges = {'santa', 'pumpkin', 'heart', 'star'};

bool get eventLookShown => Host.isWindows && !Effects.reduced;

String? activeEventEffect(AppServices services) {
  if (!eventLookShown) return null;
  return services.activeEvents.map((e) => e.effect).where(_effects.contains).firstOrNull;
}

String? activeEventBadge(AppServices services) {
  if (!eventLookShown) return null;
  return services.activeEvents.map((e) => e.badge).where(_badges.contains).firstOrNull;
}

class EventEffectLayer extends StatefulWidget {
  const EventEffectLayer({super.key, required this.effect});

  final String effect;

  @override
  State<EventEffectLayer> createState() => _EventEffectLayerState();
}

class _EventEffectLayerState extends State<EventEffectLayer> with SingleTickerProviderStateMixin {
  final _time = ValueNotifier<double>(0);
  late final Ticker _ticker = createTicker((elapsed) => _time.value = elapsed.inMicroseconds / 1e6);
  late List<_Particle> _particles = _make(widget.effect);

  @override
  void initState() {
    super.initState();
    _ticker.start();
  }

  @override
  void didUpdateWidget(EventEffectLayer old) {
    super.didUpdateWidget(old);
    if (old.effect != widget.effect) _particles = _make(widget.effect);
  }

  @override
  void dispose() {
    _ticker.dispose();
    _time.dispose();
    super.dispose();
  }

  static List<_Particle> _make(String effect) {
    final random = math.Random(effect.hashCode);
    final count = switch (effect) {
      'snow' => 140,
      'confetti' => 90,
      'embers' => 70,
      'leaves' => 36,
      _ => 32,
    };
    return List.generate(count, (_) => _Particle(random));
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: RepaintBoundary(
          child: CustomPaint(
            size: Size.infinite,
            painter: _EffectPainter(widget.effect, _particles, _time),
          ),
        ),
      );
}

final class _Particle {
  _Particle(math.Random r)
      : x = r.nextDouble(),
        y = r.nextDouble(),
        depth = 0.35 + r.nextDouble() * 0.65,
        sway = 0.4 + r.nextDouble() * 1.2,
        phase = r.nextDouble() * math.pi * 2,
        spin = (r.nextDouble() - 0.5) * 4,
        hue = r.nextInt(_confetti.length);

  final double x;
  final double y;
  final double depth;
  final double sway;
  final double phase;
  final double spin;
  final int hue;
}

const _confetti = [Color(0xFFFF4F8B), Color(0xFFFFD54F), Color(0xFF4FC3F7), Color(0xFF81C784), Color(0xFFB388FF)];
const _leafColours = [Color(0xFFD9822B), Color(0xFFB5541C), Color(0xFFE3A72F), Color(0xFF8C3B1A), Color(0xFFC96A2B)];

class _EffectPainter extends CustomPainter {
  _EffectPainter(this.effect, this.particles, this.time) : super(repaint: time);

  final String effect;
  final List<_Particle> particles;
  final ValueNotifier<double> time;
  final _paint = Paint();
  final _glow = Paint()..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final t = time.value;
    final rising = effect == 'embers';
    final speed = switch (effect) {
      'snow' => 55.0,
      'confetti' => 110.0,
      'embers' => 45.0,
      'leaves' => 70.0,
      _ => 45.0,
    };
    const margin = 40.0;
    final span = size.height + margin * 2;
    for (final p in particles) {
      final travel = (p.y * span + t * speed * p.depth) % span;
      final y = rising ? size.height + margin - travel : travel - margin;
      final drift = math.sin(t * p.sway + p.phase) * 24 * p.depth;
      final x = (p.x * size.width + drift + (effect == 'leaves' ? t * 12 * p.depth : 0)) % size.width;
      final offset = Offset(x, y);
      switch (effect) {
        case 'snow':
          _paint.color = Colors.white.withValues(alpha: 0.35 + 0.5 * p.depth);
          canvas.drawCircle(offset, 1.2 + 2.6 * p.depth, _paint);
        case 'embers':
          final fade = (travel / span).clamp(0.0, 1.0);
          _glow.color = const Color(0xFFFF8A3D).withValues(alpha: (1 - fade) * 0.8 * p.depth);
          canvas.drawCircle(offset, 1.5 + 2.5 * p.depth, _glow);
        case 'confetti':
          _paint.color = _confetti[p.hue].withValues(alpha: 0.85);
          _rotated(canvas, offset, t * p.spin * 2, () {
            canvas.drawRect(Rect.fromCenter(center: Offset.zero, width: 5 + 4 * p.depth, height: 3 + 2 * p.depth), _paint);
          });
        case 'leaves':
          _paint.color = _leafColours[p.hue].withValues(alpha: 0.85);
          _rotated(canvas, offset, t * p.spin + p.phase, () {
            canvas.drawOval(Rect.fromCenter(center: Offset.zero, width: 10 + 8 * p.depth, height: 5 + 4 * p.depth), _paint);
          });
        case 'hearts':
          _paint.color = const Color(0xFFFF4F8B).withValues(alpha: 0.4 + 0.45 * p.depth);
          _rotated(canvas, offset, math.sin(t + p.phase) * 0.3, () => canvas.drawPath(_heart(6 + 8 * p.depth), _paint));
      }
    }
  }

  static void _rotated(Canvas canvas, Offset at, double angle, void Function() draw) {
    canvas
      ..save()
      ..translate(at.dx, at.dy)
      ..rotate(angle);
    draw();
    canvas.restore();
  }

  static Path _heart(double s) => Path()
    ..moveTo(0, s * 0.35)
    ..cubicTo(-s * 1.1, -s * 0.35, -s * 0.45, -s * 1.05, 0, -s * 0.45)
    ..cubicTo(s * 0.45, -s * 1.05, s * 1.1, -s * 0.35, 0, s * 0.35)
    ..close();

  @override
  bool shouldRepaint(_EffectPainter old) => old.effect != effect || old.particles != particles;
}

class EventBadge extends StatelessWidget {
  const EventBadge({super.key, required this.badge, required this.size, required this.child});

  final String? badge;
  final double size;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final b = badge;
    if (b == null) return child;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        child,
        if (b == 'santa')
          Positioned(
            left: -size * 0.2,
            top: -size * 0.46,
            child: IgnorePointer(child: CustomPaint(size: Size(size * 0.78, size * 0.62), painter: const _SantaHatPainter())),
          )
        else
          Positioned(
            right: -size * 0.16,
            top: -size * 0.2,
            child: IgnorePointer(
              child: Text(
                switch (b) {
                  'pumpkin' => '🎃',
                  'heart' => '❤️',
                  _ => '⭐',
                },
                style: TextStyle(fontSize: size * 0.42, height: 1),
              ),
            ),
          ),
      ],
    );
  }
}

class _SantaHatPainter extends CustomPainter {
  const _SantaHatPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    canvas
      ..save()
      ..translate(w * 0.5, h * 0.55)
      ..rotate(-0.38)
      ..translate(-w * 0.5, -h * 0.55);
    final shadow = Paint()
      ..color = const Color(0x66000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2);
    final body = Path()
      ..moveTo(w * 0.1, h * 0.78)
      ..cubicTo(w * 0.18, h * 0.32, w * 0.42, h * 0.06, w * 0.7, h * 0.1)
      ..cubicTo(w * 0.86, h * 0.13, w * 0.95, h * 0.3, w * 0.92, h * 0.46)
      ..cubicTo(w * 0.86, h * 0.36, w * 0.8, h * 0.34, w * 0.74, h * 0.4)
      ..cubicTo(w * 0.8, h * 0.52, w * 0.86, h * 0.66, w * 0.88, h * 0.78)
      ..close();
    canvas.drawPath(body.shift(const Offset(0, 1.5)), shadow);
    canvas.drawPath(
      body,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFE53935), Color(0xFFB71C1C)],
        ).createShader(Offset.zero & size),
    );
    final brim = RRect.fromRectAndRadius(Rect.fromLTRB(w * 0.02, h * 0.7, w * 0.96, h * 0.95), Radius.circular(h * 0.13));
    canvas.drawRRect(brim.shift(const Offset(0, 1.5)), shadow);
    canvas.drawRRect(brim, Paint()..color = const Color(0xFFF7F7F7));
    final pom = Offset(w * 0.92, h * 0.5);
    canvas.drawCircle(pom + const Offset(0, 1.5), h * 0.13, shadow);
    canvas.drawCircle(pom, h * 0.13, Paint()..color = Colors.white);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SantaHatPainter old) => false;
}
