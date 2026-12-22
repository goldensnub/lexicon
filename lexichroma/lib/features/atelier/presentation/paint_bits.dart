import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../app/theme.dart';
import '../../words/domain/word_entry.dart';

/// A rounded stroke with a wobbly, hand-painted edge: translucent body plus a
/// slightly darker rim, the way watercolour pools at the edge of a stroke.
Path brushStroke(Rect r, int seed, {double wobble = 1.6}) {
  final rnd = math.Random(seed);
  final phases = List.generate(3, (_) => rnd.nextDouble() * math.pi * 2);
  final radius = r.height / 2;
  final path = Path();
  const steps = 64;
  for (var i = 0; i <= steps; i++) {
    final t = i / steps * math.pi * 2;
    // Capsule: a circle split at the top/bottom and pushed out to both ends.
    final half = math.max(0.0, r.width / 2 - radius);
    final x = r.center.dx + (math.cos(t) >= 0 ? half : -half) + math.cos(t) * radius;
    final y = r.center.dy + math.sin(t) * radius;
    final n = math.sin(t * 3 + phases[0]) * 0.5 + math.sin(t * 7 + phases[1]) * 0.3 + math.sin(t * 13 + phases[2]) * 0.2;
    final ox = x + math.cos(t) * n * wobble;
    final oy = y + math.sin(t) * n * wobble;
    i == 0 ? path.moveTo(ox, oy) : path.lineTo(ox, oy);
  }
  return path..close();
}

/// Strokes [path] as dashes (dash, gap) along its length.
void drawDashed(Canvas canvas, Path path, Paint paint, {double dash = 4, double gap = 3}) {
  for (final metric in path.computeMetrics()) {
    var d = 0.0;
    while (d < metric.length) {
      canvas.drawPath(metric.extractPath(d, math.min(d + dash, metric.length)), paint);
      d += dash + gap;
    }
  }
}

/// A dashed rounded-rectangle border (for teaser cards).
class DashedBorderPainter extends CustomPainter {
  DashedBorderPainter({required this.color, this.radius = 16});
  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()..addRRect(RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)));
    drawDashed(canvas, path, Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2);
  }

  @override
  bool shouldRepaint(DashedBorderPainter old) => old.color != color || old.radius != radius;
}

/// A small corner bloom for word cards: two overlapping translucent blobs.
class BloomPainter extends CustomPainter {
  BloomPainter({required this.seed, required this.color, required this.blend});
  final int seed;
  final Color color;
  final BlendMode blend;

  @override
  void paint(Canvas canvas, Size size) {
    final rnd = math.Random(seed);
    canvas.saveLayer(Offset.zero & size, Paint());
    for (var b = 0; b < 2; b++) {
      final c = Offset(size.width * (0.45 + rnd.nextDouble() * 0.2), size.height * (0.4 + rnd.nextDouble() * 0.2));
      final rad = size.shortestSide * (b == 0 ? 0.42 : 0.28);
      final path = Path();
      final ph = rnd.nextDouble() * math.pi * 2;
      for (var i = 0; i <= 48; i++) {
        final t = i / 48 * math.pi * 2;
        final rr = rad * (1 + 0.12 * math.sin(t * 3 + ph) + 0.06 * math.sin(t * 7 + ph * 2));
        final p = c + Offset(math.cos(t) * rr * 1.25, math.sin(t) * rr);
        i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
      }
      path.close();
      canvas.drawPath(path, Paint()
        ..color = color.withValues(alpha: b == 0 ? 0.32 : 0.22)
        ..blendMode = blend);
      canvas.drawPath(path, Paint()
        ..color = color.withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 0.8));
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(BloomPainter old) => old.seed != seed || old.color != color || old.blend != blend;
}

/// The rarity "stone" from the style tile: a faceted pentagon, with gold
/// specks for lapis.
class GemIcon extends StatelessWidget {
  const GemIcon({super.key, required this.rarity, this.size = 24});
  final Rarity rarity;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: size,
        child: CustomPaint(painter: _GemPainter(rarity, Palette.of(context))),
      );
}

class _GemPainter extends CustomPainter {
  _GemPainter(this.rarity, this.palette);
  final Rarity rarity;
  final Palette palette;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 40, size.height / 40);
    final (fill, edge) = switch (rarity) {
      Rarity.literate => (const Color(0xFF3E9A7E), const Color(0xFF256656)),
      Rarity.rare => (const Color(0xFFD04A30), const Color(0xFFB23A24)),
      Rarity.deepCut => (const Color(0xFF2E4A9E), const Color(0xFF1F2340)),
    };
    final path = Path()
      ..moveTo(20, 4)
      ..lineTo(34, 14)
      ..lineTo(30, 32)
      ..lineTo(10, 32)
      ..lineTo(6, 14)
      ..close();
    canvas.drawPath(path, Paint()..color = fill);
    canvas.drawPath(path, Paint()
      ..color = edge
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeJoin = StrokeJoin.round);
    if (rarity == Rarity.deepCut) {
      final speck = Paint()..color = const Color(0xFFE9D58A);
      canvas.drawCircle(const Offset(15, 17), 1.4, speck);
      canvas.drawCircle(const Offset(24, 24), 1.1, speck);
      canvas.drawCircle(const Offset(22, 13), 0.9, speck);
    }
  }

  @override
  bool shouldRepaint(_GemPainter old) => old.rarity != rarity || old.palette != palette;
}

/// Seed from a string, stable across runs (String.hashCode is not guaranteed).
int stableSeed(String s) => s.codeUnits.fold(17, (h, c) => (h * 31 + c) & 0x7fffffff);

