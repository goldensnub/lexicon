import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../app/l10n.dart';
import '../../atelier/application/hub_stats.dart';
import '../../atelier/presentation/paint_bits.dart' show stableSeed;
import 'easel_paint.dart';

/// The easel's tray, in design units: where it sits on the backdrop, and the
/// centres of its seven marks and letters (measured on the backdrops, whose
/// tray is drawn tilted ~1° up to the right).
abstract final class TrayGeometry {
  static const rect = Rect.fromLTRB(95, 355, 325, 410);
  static const marks = [
    Offset(113.3, 375),
    Offset(146.3, 374.7),
    Offset(180.8, 375),
    Offset(211.7, 372.5),
    Offset(242, 372.5),
    Offset(273.7, 371.7),
    Offset(302.8, 371.3),
  ];
  static const letters = [
    Offset(113, 397),
    Offset(146.7, 396.3),
    Offset(180, 395.3),
    Offset(212, 394),
    Offset(242, 393.7),
    Offset(274, 392.5),
    Offset(303, 391.7),
  ];
}

/// Monday → Sunday on the easel tray. A painted day is a watercolour daub in
/// its word's pigment, today is a cream ring, days to come are softer painted
/// rings, and a missed day is the dried water-mark of a daub that never was.
/// Positioned by the caller over [TrayGeometry.rect].
class WeekTray extends StatelessWidget {
  const WeekTray({super.key, required this.week});
  final List<DayMark> week;

  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    return Semantics(
      label: [
        for (var i = 0; i < week.length; i++)
          '${t.dayShort[i]}, ${t.dayStatus(week[i].painted, week[i].isToday, week[i].isFuture)}'
              '${week[i].word != null ? ', ${week[i].word}' : ''}',
      ].join('; '),
      child: CustomPaint(
        size: TrayGeometry.rect.size,
        painter: _TrayPainter(
          week,
          t.dayInitials,
          GoogleFonts.youngSerif(fontSize: 13.5, color: EaselColors.cream, height: 1),
        ),
      ),
    );
  }
}

class _TrayPainter extends CustomPainter {
  _TrayPainter(this.week, this.initials, this.letterStyle);
  final List<DayMark> week;
  final List<String> initials;
  final TextStyle letterStyle;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.translate(-TrayGeometry.rect.left, -TrayGeometry.rect.top);
    for (var i = 0; i < week.length && i < 7; i++) {
      final d = week[i];
      final c = TrayGeometry.marks[i];
      final seed = stableSeed('${d.day}') + i * 101;
      if (d.painted) {
        final r = Rect.fromCenter(center: c, width: 25, height: 21);
        // The cream ground shows round the daub's edge, as on the design.
        canvas.drawPath(
          blobPath(r.inflate(1.4), seed + 1, wobble: 0.09),
          Paint()
            ..color = EaselColors.cream.withValues(alpha: 0.9)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 0.5),
        );
        paintWash(canvas, r, EaselColors.daub(d.pos), seed, opacity: 0.96, wobble: 0.09);
      } else if (d.isToday) {
        paintRing(canvas, Rect.fromCenter(center: c, width: 22, height: 22.5), EaselColors.cream, seed, width: 2.2);
        // A glint: today is the wet one.
        canvas.drawOval(
          Rect.fromCenter(center: c + const Offset(-2, -3.2), width: 2.8, height: 2),
          Paint()
            ..color = EaselColors.cream.withValues(alpha: 0.9)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 0.3),
        );
      } else if (d.isFuture) {
        paintRing(
          canvas,
          Rect.fromCenter(center: c, width: 21.5, height: 22),
          EaselColors.cream,
          seed,
          width: 1.6,
          opacity: 0.9,
        );
      } else {
        // Missed: a dried water-mark, pigment only where the edge dried.
        final r = Rect.fromCenter(center: c, width: 22, height: 19);
        canvas.drawPath(
          blobPath(r, seed, wobble: 0.13),
          Paint()..color = EaselColors.waterMark.withValues(alpha: 0.07),
        );
        paintRing(canvas, r, EaselColors.waterMark, seed + 5, width: 1.5, opacity: 0.85);
      }
      _letter(canvas, initials[i], TrayGeometry.letters[i]);
    }
  }

  void _letter(Canvas canvas, String s, Offset centre) {
    final tp = TextPainter(
      text: TextSpan(
        text: s,
        style: letterStyle.copyWith(shadows: const [Shadow(color: Color(0x553A1E0C), blurRadius: 1.2)]),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, centre - Offset(tp.width / 2, tp.height / 2 + 0.5));
  }

  @override
  bool shouldRepaint(_TrayPainter old) =>
      old.week != week || old.initials != initials || old.letterStyle != letterStyle;
}
