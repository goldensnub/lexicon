import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/day_key.dart';
import '../../atelier/application/hub_stats.dart';
import '../../collection/data/collection_repository.dart';
import '../../settings/application/settings.dart';
import '../../words/domain/word_entry.dart';
import '../domain/weekly_painting.dart';
import 'painting_providers.dart';

/// One week on the gallery wall: its painting and the days that painted it.
class GalleryWeek {
  const GalleryWeek({required this.weekStart, required this.painting, required this.days, required this.isCurrent});
  final DayKey weekStart;
  final WeeklyPainting painting;

  /// Monday → Sunday.
  final List<DayMark> days;
  final bool isCurrent;

  /// Painted days as layer indexes (0 = Monday).
  Set<int> get painted => {for (var i = 0; i < days.length; i++) if (days[i].painted) i};
  bool get complete => painted.length == 7;

  /// Bit i set = layer i painted (a cache key for thumbnails).
  int get mask => painted.fold(0, (m, d) => m | (1 << d));
}

/// Every week with at least one painted day, plus the current week, newest
/// first. Same rule as the weekly bar: a day is painted when a word of a
/// followed language was saved or known that day.
final galleryProvider = FutureProvider<List<GalleryWeek>>((ref) async {
  ref.watch(activityRevisionProvider);
  final today = ref.watch(todayProvider);
  final settings = await ref.watch(settingsProvider.future);
  final catalog = await ref.watch(paintingCatalogProvider.future);
  final repo = ref.watch(collectionRepositoryProvider);
  final langs = WordLang.values.where(settings.languages.contains).toList();
  final pools = {for (final l in langs) l: await ref.watch(poolsProvider(l).future)};

  final firstByDay = <DayKey, Activity>{};
  for (final a in await repo.activitySince(DayKey(DateTime(2000)))) {
    if (settings.languages.contains(a.lang)) firstByDay.putIfAbsent(a.day, () => a);
  }
  final current = weekStartOf(today);
  final weeks = {current, for (final d in firstByDay.keys) weekStartOf(d)}.where((w) => w.compareTo(current) <= 0).toList()
    ..sort((a, b) => b.compareTo(a));

  return [
    for (final start in weeks)
      GalleryWeek(
        weekStart: start,
        painting: paintingForWeek(catalog, start),
        isCurrent: start == current,
        days: [
          for (var i = 0; i < 7; i++)
            () {
              final day = start.addDays(i);
              final a = firstByDay[day];
              return DayMark(
                day: day,
                painted: a != null,
                isToday: day == today,
                isFuture: day.compareTo(today) > 0,
                pos: a == null ? null : pools[a.lang]?.lookup(a.word)?.primaryPos,
                word: a?.word,
                lang: a?.lang,
              );
            }(),
        ],
      ),
  ];
});

/// A flattened, small render of a painting with some layers painted, for the
/// gallery wall. Full layers load only while composing, then are released.
final paintingThumbnailProvider =
    FutureProvider.family<ui.Image, ({WeeklyPainting painting, int mask})>((ref, key) async {
  final sub = ref.listen(paintingImagesProvider(key.painting), (_, _) {});
  try {
    final images = await ref.read(paintingImagesProvider(key.painting).future);
    const width = 480;
    final height = (width / key.painting.aspectRatio).round();
    final rect = Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble());
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, rect);
    canvas.drawRect(rect, Paint()..color = key.painting.paper);
    final layerPaint = Paint()
      ..blendMode = BlendMode.multiply
      ..filterQuality = FilterQuality.medium;
    for (var d = 0; d < 7; d++) {
      if (key.mask & (1 << d) == 0) continue;
      final img = images.layers[d];
      canvas.drawImageRect(img, Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()), rect, layerPaint);
    }
    final picture = recorder.endRecording();
    final thumb = await picture.toImage(width, height);
    picture.dispose();
    ref.onDispose(thumb.dispose);
    return thumb;
  } finally {
    sub.close();
  }
});
