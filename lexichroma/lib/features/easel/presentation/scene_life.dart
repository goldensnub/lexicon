import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../application/sky.dart';

/// The scene's small life, drawn live over the backdrop (in design units):
/// by day a few birds cross the far sky now and then; from dusk, fireflies
/// drift and pulse over the meadow. Off when animations are disabled.
class SceneLife extends StatefulWidget {
  const SceneLife({super.key, required this.sky});
  final Sky sky;

  @override
  State<SceneLife> createState() => _SceneLifeState();
}

class _SceneLifeState extends State<SceneLife> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker((d) => _time.value = d.inMicroseconds / 1e6);
  final _time = ValueNotifier(0.0);

  @override
  void initState() {
    super.initState();
    _ticker.start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _time.dispose();
    super.dispose();
  }

  /// How much of each kind of life the current light has (fading with the sky).
  static double _amount(Sky sky, double Function(DayPhase) of) =>
      sky.next == null ? of(sky.phase) : of(sky.phase) * (1 - sky.mix) + of(sky.next!) * sky.mix;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return const SizedBox.shrink();
    final birds = _amount(
      widget.sky,
      (p) => switch (p) {
        DayPhase.night => 0,
        DayPhase.dusk => 0.6,
        _ => 1,
      },
    );
    final flies = _amount(
      widget.sky,
      (p) => switch (p) {
        DayPhase.night => 1,
        DayPhase.dusk => 0.55,
        _ => 0,
      },
    );
    final dark = widget.sky.main.dark;
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.infinite,
          painter: _LifePainter(
            _time,
            birds: birds,
            flies: flies,
            birdColor: dark ? const Color(0xFF2B2A3E) : const Color(0xFF55586E),
          ),
        ),
      ),
    );
  }
}

class _LifePainter extends CustomPainter {
  _LifePainter(this.time, {required this.birds, required this.flies, required this.birdColor}) : super(repaint: time);
  final ValueNotifier<double> time;
  final double birds, flies;
  final Color birdColor;

  static final _flies = List.generate(11, (i) {
    final r = math.Random(i * 7919 + 3);
    return (
      x: 12 + r.nextDouble() * 366,
      y: 392 + r.nextDouble() * 236,
      ph: r.nextDouble() * math.pi * 2,
      sp: 0.6 + r.nextDouble() * 0.8,
    );
  });

  @override
  void paint(Canvas canvas, Size size) {
    final t = time.value;
    if (birds > 0) _paintBirds(canvas, t);
    if (flies > 0) _paintFlies(canvas, t);
  }

  /// A flock of three every 50 s, gliding right to left across the far sky.
  void _paintBirds(Canvas canvas, double t) {
    const period = 50.0, crossing = 30.0;
    final cycle = (t / period).floor();
    final local = t - cycle * period;
    if (local > crossing) return;
    final r = math.Random(cycle * 31 + 5);
    final baseY = 96 + r.nextDouble() * 70;
    final leftward = r.nextBool();
    final paint = Paint()
      ..color = birdColor.withValues(alpha: 0.7 * birds)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1
      ..strokeCap = StrokeCap.round;
    const offsets = [Offset(0, 0), Offset(14, 6), Offset(26, -3)];
    for (var i = 0; i < offsets.length; i++) {
      final k = local / crossing;
      final x = leftward ? 420 - k * 460 + offsets[i].dx : -30 + k * 460 - offsets[i].dx;
      final y = baseY + offsets[i].dy + math.sin(t * 0.9 + i) * 3;
      // Wings: two arcs whose tips rise and fall with each beat (with glides).
      final beat = math.sin(t * 7 + i * 1.7);
      final flap = (t * 0.5 + i) % 3 < 1.6 ? beat : 0.35;
      final span = 4.2, lift = 2.6 * flap;
      final p = Path()
        ..moveTo(x - span, y - lift)
        ..quadraticBezierTo(x - span / 2, y - 1.6 - lift * 0.3, x, y)
        ..quadraticBezierTo(x + span / 2, y - 1.6 - lift * 0.3, x + span, y - lift);
      canvas.drawPath(p, paint);
    }
  }

  /// Fireflies drift on slow loops and pulse, each on its own clock.
  void _paintFlies(Canvas canvas, double t) {
    for (final f in _flies) {
      final x = f.x + math.sin(t * 0.21 * f.sp + f.ph) * 14 + math.sin(t * 0.53 * f.sp + f.ph * 2) * 4;
      final y = f.y + math.cos(t * 0.17 * f.sp + f.ph) * 10 + math.sin(t * 0.61 + f.ph) * 3;
      final pulse = math.pow(0.5 + 0.5 * math.sin(t * 1.1 * f.sp + f.ph * 3), 2).toDouble();
      final a = flies * (0.15 + 0.85 * pulse);
      if (a < 0.02) continue;
      final c = Offset(x, y);
      canvas.drawCircle(
        c,
        7,
        Paint()
          ..shader = RadialGradient(
            colors: [
              const Color(0xFFF6F2A2).withValues(alpha: 0.55 * a),
              const Color(0xFFF6F2A2).withValues(alpha: 0),
            ],
          ).createShader(Rect.fromCircle(center: c, radius: 7)),
      );
      canvas.drawCircle(c, 1.3, Paint()..color = const Color(0xFFFFFDE0).withValues(alpha: a));
    }
  }

  @override
  bool shouldRepaint(_LifePainter old) => old.birds != birds || old.flies != flies || old.birdColor != birdColor;
}
