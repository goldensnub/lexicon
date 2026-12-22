import 'package:flutter/material.dart';

/// The style tile's inline stroke icons (24×24 grid, 1.6 stroke, round caps).
enum StrokeIcons {
  feather,
  book,
  gear,
  easel,
  frame;

  Path path() => switch (this) {
        StrokeIcons.easel => Path()
          ..addRRect(RRect.fromLTRBR(5, 3, 19, 13, const Radius.circular(1)))
          ..moveTo(9, 13)
          ..lineTo(5, 21)
          ..moveTo(15, 13)
          ..lineTo(19, 21)
          ..moveTo(12, 13)
          ..lineTo(12, 21),
        StrokeIcons.frame => Path()
          ..addRRect(RRect.fromLTRBR(3, 4, 21, 20, const Radius.circular(1)))
          ..addRect(const Rect.fromLTRB(6.5, 7.5, 17.5, 16.5))
          ..moveTo(6.5, 14.5)
          ..lineTo(10, 11)
          ..lineTo(12.5, 13.5)
          ..lineTo(14.5, 11.5)
          ..lineTo(17.5, 14.5),
        StrokeIcons.feather => Path()
          ..moveTo(20, 4)
          ..cubicTo(13, 4, 7, 8, 6, 16)
          ..lineTo(4, 20)
          ..lineTo(8, 18)
          ..cubicTo(16, 17, 20, 11, 20, 4)
          ..close()
          ..moveTo(6, 18)
          ..lineTo(15, 9),
        StrokeIcons.book => Path()
          ..moveTo(4, 5)
          ..arcToPoint(const Offset(6, 3), radius: const Radius.circular(2))
          ..lineTo(20, 3)
          ..lineTo(20, 19)
          ..lineTo(6, 19)
          ..arcToPoint(const Offset(4, 21), radius: const Radius.circular(2), clockwise: false)
          ..close()
          ..moveTo(4, 21)
          ..lineTo(4, 5)
          ..moveTo(9, 7)
          ..lineTo(16, 7),
        StrokeIcons.gear => Path()
          ..addOval(Rect.fromCircle(center: const Offset(12, 12), radius: 3))
          ..addOval(Rect.fromCircle(center: const Offset(12, 12), radius: 7.5))
          ..moveTo(12, 1.5)
          ..lineTo(12, 4.5)
          ..moveTo(12, 19.5)
          ..lineTo(12, 22.5)
          ..moveTo(1.5, 12)
          ..lineTo(4.5, 12)
          ..moveTo(19.5, 12)
          ..lineTo(22.5, 12)
          ..moveTo(4.6, 4.6)
          ..lineTo(6.7, 6.7)
          ..moveTo(17.3, 17.3)
          ..lineTo(19.4, 19.4)
          ..moveTo(4.6, 19.4)
          ..lineTo(6.7, 17.3)
          ..moveTo(17.3, 6.7)
          ..lineTo(19.4, 4.6),
      };
}

class StrokeIcon extends StatelessWidget {
  const StrokeIcon(this.icon, {super.key, required this.color, this.size = 24});
  final StrokeIcons icon;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: size,
        child: CustomPaint(painter: _StrokePainter(icon, color)),
      );
}

class _StrokePainter extends CustomPainter {
  _StrokePainter(this.icon, this.color);
  final StrokeIcons icon;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24, size.height / 24);
    canvas.drawPath(
      icon.path(),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_StrokePainter old) => old.icon != icon || old.color != color;
}
