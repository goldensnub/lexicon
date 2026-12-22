import 'dart:ui';

import '../../../core/day_key.dart';

/// A public-domain watercolour split into 7 daily layers by
/// tools/painting_layers/export_app.py (catalog in assets/paintings/).
class WeeklyPainting {
  const WeeklyPainting({
    required this.id,
    required this.artist,
    required this.title,
    required this.date,
    required this.medium,
    required this.credit,
    required this.width,
    required this.height,
    required this.paper,
  });

  factory WeeklyPainting.fromJson(Map<String, dynamic> j) => WeeklyPainting(
        id: j['id'] as String,
        artist: j['artist'] as String,
        title: j['title'] as String,
        date: j['date'] as String? ?? '',
        medium: j['medium'] as String? ?? '',
        credit: j['credit'] as String? ?? '',
        width: (j['width'] as num).toDouble(),
        height: (j['height'] as num).toDouble(),
        paper: Color(int.parse((j['paper'] as String).substring(1), radix: 16) | 0xFF000000),
      );

  final String id;
  final String artist;
  final String title;
  final String date;
  final String medium;
  final String credit;
  final double width;
  final double height;

  /// The sheet before any paint (also the shader's starting point).
  final Color paper;

  double get aspectRatio => width / height;

  /// Day 0 = Monday … 6 = Sunday.
  String layerAsset(int day) => 'assets/paintings/${id}_layer_${day + 1}.webp';
  String timeAsset(int day) => 'assets/paintings/${id}_time_${day + 1}.webp';
}

/// First Monday of the rotation; any Monday works, it only fixes the order.
final _rotationStart = DayKey(DateTime(2026, 1, 5));

/// Everyone paints the same painting in the same week, cycling through the
/// catalog. [weekStart] is a Monday.
WeeklyPainting paintingForWeek(List<WeeklyPainting> catalog, DayKey weekStart) =>
    catalog[(weekStart.daysSince(_rotationStart) ~/ 7) % catalog.length];
