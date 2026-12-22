import 'package:flutter/material.dart';

import '../../../app/l10n.dart';
import '../../../app/theme.dart';
import '../application/hub_stats.dart';
import 'paint_bits.dart';

/// Monday → Sunday, one brushstroke per painted day in the pigment of that
/// day's word. Today unpainted is an ink outline, days to come are dashed,
/// missed days stay blank paper with a faint dotted edge.
class WeeklyBar extends StatelessWidget {
  const WeeklyBar({super.key, required this.week});
  final List<DayMark> week;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final t = L10n.of(context);
    return Row(
      children: [
        for (var i = 0; i < week.length; i++)
          Expanded(
            child: Semantics(
              label: '${t.dayShort[i]}, ${t.dayStatus(week[i].painted, week[i].isToday, week[i].isFuture)}'
                  '${week[i].word != null ? ', ${week[i].word}' : ''}',
              excludeSemantics: true,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: Column(
                  children: [
                    SizedBox(
                      height: 22,
                      width: double.infinity,
                      child: CustomPaint(painter: _DayStrokePainter(week[i], p, seed: i * 101 + week[i].day.date.day)),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      t.dayInitials[i],
                      style: LexiText.ui(week[i].isToday ? p.ink : p.muted,
                          size: 12, weight: week[i].isToday ? FontWeight.w700 : FontWeight.w500),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _DayStrokePainter extends CustomPainter {
  _DayStrokePainter(this.mark, this.palette, {required this.seed});
  final DayMark mark;
  final Palette palette;
  final int seed;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTWH(2, 3, size.width - 4, size.height - 6);
    if (mark.painted) {
      final color = palette.washOf(mark.pos ?? 'noun');
      final stroke = brushStroke(rect, seed, wobble: 1.8);
      canvas.saveLayer(Offset.zero & size, Paint());
      canvas.drawPath(stroke, Paint()
        ..color = color.withValues(alpha: 0.55)
        ..blendMode = palette.washBlend);
      // Pigment pools at the rim.
      canvas.drawPath(stroke, Paint()
        ..color = color.withValues(alpha: 0.6)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 0.7));
      // A lighter second pass, slightly offset, like a brush lifting.
      canvas.drawPath(brushStroke(rect.deflate(3).shift(const Offset(2, -0.5)), seed + 7, wobble: 1.2),
          Paint()..color = color.withValues(alpha: 0.22));
      canvas.restore();
      return;
    }
    final outline = Path()..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(rect.height / 2)));
    if (mark.isToday) {
      canvas.drawPath(outline, Paint()
        ..color = palette.ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5);
    } else if (mark.isFuture) {
      drawDashed(canvas, outline, Paint()
        ..color = palette.border
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3);
    } else {
      drawDashed(canvas, outline, Paint()
        ..color = palette.muted.withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..strokeCap = StrokeCap.round, dash: 0.1, gap: 3.5);
    }
  }

  @override
  bool shouldRepaint(_DayStrokePainter old) =>
      old.mark.painted != mark.painted || old.mark.pos != mark.pos || old.mark.isToday != mark.isToday ||
      old.palette != palette || old.seed != seed;
}
