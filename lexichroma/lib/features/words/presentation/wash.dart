import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../app/theme.dart';

/// A watercolour panel: layered pigment blooms on a paper card, seeded by the
/// word so each word keeps its own painting.
class WashPanel extends StatelessWidget {
  const WashPanel({
    super.key,
    required this.seed,
    required this.pos,
    this.height = 150,
    this.badge,
    this.intensity = 1,
  });

  final String seed;

  /// Part of speech of the first meaning: picks the main pigment.
  final String pos;
  final double height;

  /// Optional overlay (e.g. the rarity grade), top-left.
  final Widget? badge;

  /// 0..1, how much pigment (lighter for empty states).
  final double intensity;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return ExcludeSemantics(
      excluding: badge == null,
      child: Container(
        height: height,
        decoration: BoxDecoration(
          color: p.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: p.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          children: [
            // The painting is static per word: isolate it so scrolling never repaints it.
            Positioned.fill(
              child: RepaintBoundary(
                child: CustomPaint(painter: WashPainter(seed: seed, palette: p, pos: pos, intensity: intensity)),
              ),
            ),
            if (badge != null) Positioned(left: 12, top: 12, child: badge!),
          ],
        ),
      ),
    );
  }
}

/// Paints a small watercolour in the style tile's manner:
///
/// * wet-in-wet blooms built from several overlapping noisy shapes at low
///   alpha, so pigment gathers where they overlap,
/// * a darker pooled rim where the wash dried,
/// * a couple of backruns ("cauliflowers") with jagged edges,
/// * granulation specks clustered inside the washes,
/// * faint paper grain over the whole panel.
class WashPainter extends CustomPainter {
  WashPainter({required this.seed, required this.palette, required this.pos, this.intensity = 1});

  final String seed;
  final Palette palette;
  final String pos;
  final double intensity;

  /// Harmonious companions for each part-of-speech pigment.
  static const _companions = {
    'noun': ['adj', 'rose'],
    'verb': ['adv', 'rose'],
    'adj': ['adv', 'noun'],
    'adv': ['verb', 'adj'],
  };

  Color _pigment(String key) => key == 'rose' ? palette.roseMadder : palette.washOf(key);

  /// Stable across runs (String.hashCode is not guaranteed to be).
  static int _seedOf(String s) => s.codeUnits.fold(17, (h, c) => (h * 31 + c) & 0x7fffffff);

  @override
  void paint(Canvas canvas, Size size) {
    final rnd = math.Random(_seedOf('$seed/$pos'));
    final companions = _companions[pos] ?? const ['adv', 'rose'];
    final main = palette.washOf(pos);
    final blend = palette.washBlend;
    final dark = blend == BlendMode.screen;
    final k = intensity * (dark ? 0.8 : 1.0);

    final blooms = [
      _Bloom(main, 0.40 + rnd.nextDouble() * 0.08, 1.0),
      _Bloom(_pigment(companions[0]), 0.20 + rnd.nextDouble() * 0.08, 0.75),
      _Bloom(rnd.nextBool() ? main : _pigment(companions[1]), 0.12 + rnd.nextDouble() * 0.06, 0.65),
    ];

    canvas.saveLayer(Offset.zero & size, Paint());
    final placed = <(Offset, Size, Color)>[];
    for (final b in blooms) {
      final center = Offset(
        size.width * (0.22 + rnd.nextDouble() * 0.56),
        size.height * (0.28 + rnd.nextDouble() * 0.44),
      );
      final radius = Size(size.width * b.radius, size.height * (b.radius * 1.5).clamp(0.22, 0.5));
      placed.add((center, radius, b.color));

      // Wet-in-wet build-up: several jittered shapes at low alpha.
      late Path outer;
      for (var layer = 0; layer < 5; layer++) {
        final scale = 0.78 + layer * 0.06 + rnd.nextDouble() * 0.04;
        final jitter = Offset((rnd.nextDouble() - 0.5) * radius.width * 0.12, (rnd.nextDouble() - 0.5) * radius.height * 0.12);
        final path = _blob(rnd, center + jitter, Size(radius.width * scale, radius.height * scale), wobble: 1 + layer * 0.15);
        canvas.drawPath(
          path,
          Paint()
            ..color = b.color.withValues(alpha: 0.11 * b.strength * k)
            ..blendMode = blend
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, 2.0 + layer * 0.8),
        );
        outer = path;
      }

      // Pooled edge: pigment collects where the wash dried.
      canvas.drawPath(
        outer,
        Paint()
          ..color = b.color.withValues(alpha: 0.38 * b.strength * k)
          ..blendMode = blend
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.3),
      );
      canvas.drawPath(
        outer,
        Paint()
          ..color = b.color.withValues(alpha: 0.10 * b.strength * k)
          ..blendMode = blend
          ..style = PaintingStyle.stroke
          ..strokeWidth = 7
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      );
    }

    // Backruns: water crept back into a drying wash, leaving jagged rings.
    for (var i = 0; i < 2; i++) {
      final (c, r, color) = placed[i];
      final at = c + Offset((rnd.nextDouble() - 0.5) * r.width, (rnd.nextDouble() - 0.5) * r.height);
      final d = math.min(r.width, r.height) * (0.18 + rnd.nextDouble() * 0.12);
      canvas.drawPath(
        _blob(rnd, at, Size(d, d * 0.85), wobble: 2.6, points: 72),
        Paint()
          ..color = color.withValues(alpha: 0.30 * k)
          ..blendMode = blend
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 0.8),
      );
    }
    canvas.restore();

    // Granulation: pigment specks settling in the paper's tooth, inside the washes.
    for (final (c, r, color) in placed) {
      final speck = Paint()
        ..color = color.withValues(alpha: 0.16 * k)
        ..blendMode = blend;
      for (var i = 0; i < 70; i++) {
        final a = rnd.nextDouble() * math.pi * 2;
        final d = math.sqrt(rnd.nextDouble()) * 0.9;
        canvas.drawCircle(
          Offset(c.dx + math.cos(a) * r.width * d, c.dy + math.sin(a) * r.height * d),
          0.35 + rnd.nextDouble() * 0.8,
          speck,
        );
      }
    }

    // Paper grain: very faint tooth and a few fibres over everything.
    final grain = Paint()..color = palette.muted.withValues(alpha: dark ? 0.05 : 0.035);
    for (var i = 0; i < 260; i++) {
      canvas.drawCircle(Offset(rnd.nextDouble() * size.width, rnd.nextDouble() * size.height), 0.5, grain);
    }
    final fibre = Paint()
      ..color = palette.muted.withValues(alpha: dark ? 0.06 : 0.045)
      ..strokeWidth = 0.5;
    for (var i = 0; i < 14; i++) {
      final o = Offset(rnd.nextDouble() * size.width, rnd.nextDouble() * size.height);
      final a = rnd.nextDouble() * math.pi;
      final len = 4 + rnd.nextDouble() * 8;
      canvas.drawLine(o, o + Offset(math.cos(a) * len, math.sin(a) * len), fibre);
    }
  }

  /// A closed blob with a wobbly, slightly ragged edge (seeded sines + jitter).
  Path _blob(math.Random rnd, Offset c, Size r, {double wobble = 1, int points = 60}) {
    final phases = List.generate(4, (_) => rnd.nextDouble() * math.pi * 2);
    final amps = [0.09, 0.05, 0.03, 0.015].map((a) => a * wobble * (0.7 + rnd.nextDouble() * 0.6)).toList();
    final jag = List.generate(points, (_) => (rnd.nextDouble() - 0.5) * 0.025 * wobble);
    final path = Path();
    for (var i = 0; i <= points; i++) {
      final a = i / points * math.pi * 2;
      var k = 1.0 + jag[i % points];
      for (var h = 0; h < amps.length; h++) {
        k += amps[h] * math.sin(a * (h + 2) + phases[h]);
      }
      final pt = Offset(c.dx + math.cos(a) * r.width * k, c.dy + math.sin(a) * r.height * k);
      i == 0 ? path.moveTo(pt.dx, pt.dy) : path.lineTo(pt.dx, pt.dy);
    }
    return path..close();
  }

  @override
  bool shouldRepaint(WashPainter old) =>
      old.seed != seed || old.pos != pos || !identical(old.palette, palette) || old.intensity != intensity;
}

class _Bloom {
  const _Bloom(this.color, this.radius, this.strength);
  final Color color;
  final double radius;
  final double strength;
}
