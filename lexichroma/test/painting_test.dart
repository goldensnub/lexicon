import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lexichroma/core/day_key.dart';
import 'package:lexichroma/features/painting/domain/weekly_painting.dart';

void main() {
  final catalog = [
    for (final p in (jsonDecode(File('assets/paintings/catalog.json').readAsStringSync())['paintings'] as List))
      WeeklyPainting.fromJson(p as Map<String, dynamic>),
  ];

  test('every catalog painting has its 7 layers and time maps', () {
    expect(catalog, isNotEmpty);
    for (final p in catalog) {
      for (var d = 0; d < 7; d++) {
        expect(File(p.layerAsset(d)).existsSync(), isTrue, reason: p.layerAsset(d));
        expect(File(p.timeAsset(d)).existsSync(), isTrue, reason: p.timeAsset(d));
      }
    }
  });

  test('one painting per week, same all week, rotating through the catalog', () {
    final monday = DayKey(DateTime(2026, 12, 21));
    final first = paintingForWeek(catalog, monday);
    final next = paintingForWeek(catalog, monday.addDays(7));
    expect(next.id, isNot(first.id));
    expect(paintingForWeek(catalog, monday.addDays(7 * catalog.length)).id, first.id);
    // Weeks before the rotation start still map to a painting.
    expect(() => paintingForWeek(catalog, DayKey(DateTime(2025, 6, 2))), returnsNormally);
  });
}
