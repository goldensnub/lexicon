import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

/// Colours of the Easel scene (fixed: the scene paints its own light, it does
/// not follow the system dark mode).
abstract final class EaselColors {
  static const ink = Color(0xFF2A231D);
  static const inkSoft = Color(0xFF5B4636);
  static const cream = Color(0xFFF6EBD6);
  static const paper = Color(0xFFF4ECDF);
  static const muted = Color(0xFF8A8178);
  static const coral = Color(0xFFE8916F);
  static const ochre = Color(0xFFE7BE6A);
  static const lantern = Color(0xFFFFD9A0);
  static const waterMark = Color(0xFF4A2814);

  /// Tab colours: the active tab sits on a blob of its own.
  static const tabs = [Color(0xFFE79AA8), Color(0xFF9DB2E2), Color(0xFFE6C47C)];

  /// Pigments for the week tray daubs, by part of speech.
  static Color daub(String? pos) => switch (pos) {
    'verb' => const Color(0xFFC8553D),
    'adj' => const Color(0xFF3F8F6E),
    'adv' => const Color(0xFF8E62B8),
    _ => const Color(0xFF3F6FB0),
  };
}

/// A closed, irregular ellipse inside [r]: a few low harmonics so it reads as
/// a brush-laid shape rather than a geometric one.
Path blobPath(Rect r, int seed, {double wobble = 0.1, int steps = 72}) {
  final rnd = math.Random(seed);
  final ph = List.generate(4, (_) => rnd.nextDouble() * math.pi * 2);
  final amp = [wobble, wobble * 0.6, wobble * 0.35, wobble * 0.2];
  final harm = [2, 3, 5, 9];
  final path = Path();
  for (var i = 0; i <= steps; i++) {
    final t = i / steps * math.pi * 2;
    var k = 1.0;
    for (var h = 0; h < 4; h++) {
      k += amp[h] * math.sin(t * harm[h] + ph[h]);
    }
    final x = r.center.dx + math.cos(t) * r.width / 2 * k;
    final y = r.center.dy + math.sin(t) * r.height / 2 * k;
    i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
  }
  return path..close();
}

/// A watercolour wash: pooled rim, a lighter bloom inside, a little grain.
void paintWash(Canvas canvas, Rect r, Color color, int seed, {double opacity = 0.85, double wobble = 0.1}) {
  final rnd = math.Random(seed * 7 + 3);
  final body = blobPath(r, seed, wobble: wobble);
  canvas.saveLayer(r.inflate(r.shortestSide * 0.4), Paint());
  canvas.drawPath(
    body,
    Paint()
      ..color = color.withValues(alpha: opacity)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, r.shortestSide * 0.02 + 0.3),
  );
  // A paler bloom where the water pushed the pigment out.
  final inner = Rect.fromCenter(
    center: r.center + Offset((rnd.nextDouble() - 0.5) * r.width * 0.15, (rnd.nextDouble() - 0.5) * r.height * 0.15),
    width: r.width * 0.62,
    height: r.height * 0.58,
  );
  canvas.drawPath(
    blobPath(inner, seed + 11, wobble: wobble * 1.4),
    Paint()
      ..color = Colors.white.withValues(alpha: 0.16)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, r.shortestSide * 0.08),
  );
  // Pigment pools at the rim.
  canvas.drawPath(
    body,
    Paint()
      ..color = Color.lerp(color, Colors.black, 0.18)!.withValues(alpha: opacity * 0.55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = r.shortestSide * 0.045 + 0.4
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, r.shortestSide * 0.02 + 0.3),
  );
  // Granulation.
  final speck = Paint()..blendMode = BlendMode.srcATop;
  final n = (r.width * r.height / 30).clamp(8, 400).toInt();
  for (var i = 0; i < n; i++) {
    final o = Offset(r.left + rnd.nextDouble() * r.width, r.top + rnd.nextDouble() * r.height);
    final dark = rnd.nextBool();
    speck.color = (dark ? Colors.black : Colors.white).withValues(alpha: 0.05 + rnd.nextDouble() * 0.06);
    canvas.drawCircle(o, 0.3 + rnd.nextDouble() * 0.5, speck);
  }
  canvas.restore();
}

/// [paintWash] as a widget filling its box.
class WashBlob extends StatelessWidget {
  const WashBlob({
    super.key,
    required this.color,
    required this.seed,
    this.opacity = 0.85,
    this.wobble = 0.1,
    this.child,
  });
  final Color color;
  final int seed;
  final double opacity;
  final double wobble;
  final Widget? child;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(painter: _WashBlobPainter(color, seed, opacity, wobble), child: child);
}

class _WashBlobPainter extends CustomPainter {
  _WashBlobPainter(this.color, this.seed, this.opacity, this.wobble);
  final Color color;
  final int seed;
  final double opacity, wobble;

  @override
  void paint(Canvas canvas, Size size) =>
      paintWash(canvas, Offset.zero & size, color, seed, opacity: opacity, wobble: wobble);

  @override
  bool shouldRepaint(_WashBlobPainter old) =>
      old.color != color || old.seed != seed || old.opacity != opacity || old.wobble != wobble;
}

/// A hand-drawn ring: an irregular loop whose stroke swells and thins.
void paintRing(Canvas canvas, Rect r, Color color, int seed, {double width = 2, double opacity = 1}) {
  final path = blobPath(r, seed, wobble: 0.06, steps: 96);
  final rnd = math.Random(seed);
  final paint = Paint()
    ..color = color.withValues(alpha: opacity)
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..maskFilter = MaskFilter.blur(BlurStyle.normal, width * 0.18);
  // Draw in short segments so the stroke width can breathe along the loop.
  for (final metric in path.computeMetrics()) {
    const seg = 2.0;
    final phase = rnd.nextDouble() * math.pi * 2;
    for (var d = 0.0; d < metric.length; d += seg) {
      final t = d / metric.length * math.pi * 2;
      paint.strokeWidth = width * (1 + 0.22 * math.sin(t * 2 + phase) + 0.1 * math.sin(t * 5 + phase * 2));
      canvas.drawPath(metric.extractPath(d, math.min(d + seg + 0.6, metric.length)), paint);
    }
  }
}

/// A small sun: disc and eight rays (the settings glyph in the design).
class SunGlyph extends CustomPainter {
  SunGlyph(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final s = size.shortestSide;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.075
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(c, s * 0.17, paint);
    for (var i = 0; i < 8; i++) {
      final a = i * math.pi / 4;
      final dir = Offset(math.cos(a), math.sin(a));
      canvas.drawLine(c + dir * s * 0.31, c + dir * s * 0.43, paint);
    }
  }

  @override
  bool shouldRepaint(SunGlyph old) => old.color != color;
}

/// An open book, pages fanned from the spine (Learn, Chroma).
class OpenBookGlyph extends CustomPainter {
  OpenBookGlyph(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24, size.height / 24);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(
      Path()
        ..moveTo(12, 6.5)
        ..cubicTo(10, 5, 6.5, 4.5, 3, 5)
        ..lineTo(3, 18.5)
        ..cubicTo(6.5, 18, 10, 18.5, 12, 20)
        ..cubicTo(14, 18.5, 17.5, 18, 21, 18.5)
        ..lineTo(21, 5)
        ..cubicTo(17.5, 4.5, 14, 5, 12, 6.5)
        ..close()
        ..moveTo(12, 6.5)
        ..lineTo(12, 20),
      paint,
    );
  }

  @override
  bool shouldRepaint(OpenBookGlyph old) => old.color != color;
}

/// A speaker with two sound waves.
class SpeakerGlyph extends CustomPainter {
  SpeakerGlyph(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24, size.height / 24);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(
      Path()
        ..moveTo(4, 9.5)
        ..lineTo(7.5, 9.5)
        ..lineTo(12, 5.5)
        ..lineTo(12, 18.5)
        ..lineTo(7.5, 14.5)
        ..lineTo(4, 14.5)
        ..close(),
      paint,
    );
    canvas.drawArc(Rect.fromCircle(center: const Offset(12, 12), radius: 3.6), -0.9, 1.8, false, paint);
    canvas.drawArc(Rect.fromCircle(center: const Offset(12, 12), radius: 7), -0.9, 1.8, false, paint);
  }

  @override
  bool shouldRepaint(SpeakerGlyph old) => old.color != color;
}

/// Comes into focus as [value] goes 0 → 1: fades in, un-blurs from [blur]
/// and rises [rise] px. Fully transparent children don't take taps.
class FocusIn extends StatelessWidget {
  const FocusIn({
    super.key,
    required this.value,
    required this.child,
    this.blur = 5,
    this.rise = 10,
    this.scaleFrom = 1,
  });
  final double value;
  final double blur;
  final double rise;
  final double scaleFrom;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final v = value.clamp(0.0, 1.0);
    if (v >= 1) return child;
    if (v <= 0) return IgnorePointer(child: Opacity(opacity: 0, child: child));
    final sigma = blur * (1 - v);
    Widget w = child;
    if (sigma > 0.05) {
      w = ImageFiltered(
        imageFilter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
        child: w,
      );
    }
    final scale = scaleFrom + (1 - scaleFrom) * v;
    return Opacity(
      opacity: v,
      child: Transform.translate(
        offset: Offset(0, rise * (1 - v)),
        child: scale == 1 ? w : Transform.scale(scale: scale, child: w),
      ),
    );
  }
}
