import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../app/l10n.dart';
import '../../../app/theme.dart';
import '../../../core/day_key.dart';
import '../../atelier/presentation/paint_bits.dart';
import '../../atelier/presentation/weekly_bar.dart';
import '../application/gallery.dart';
import 'painting_canvas.dart';
import 'painting_card.dart';

/// "Dec 14 – 20" (or "Dec 28 – Jan 3") for the week starting [monday].
String weekRange(BuildContext context, DayKey monday) {
  final locale = Localizations.localeOf(context).languageCode;
  final end = monday.addDays(6);
  try {
    final from = DateFormat.MMMd(locale).format(monday.date);
    final to = end.date.month == monday.date.month ? DateFormat.d(locale).format(end.date) : DateFormat.MMMd(locale).format(end.date);
    return '$from – $to';
  } catch (_) {
    return '$monday – $end';
  }
}

/// Your art: this week's painting at its current stage, then every past week
/// hung on the wall, painted as far as you took it.
class GalleryScreen extends ConsumerWidget {
  const GalleryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Palette.of(context);
    final t = L10n.of(context);
    final weeks = ref.watch(galleryProvider).value;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: weeks == null
            ? const SizedBox.shrink()
            : ListView(
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
                children: [
                  Text(t.gallery, style: LexiText.title(p.ink, size: 34)),
                  Text(
                    t.galleryStats(weeks.where((w) => w.painted.isNotEmpty).length, weeks.where((w) => w.complete).length),
                    style: LexiText.ui(p.inkSoft, size: 14),
                  ),
                  const SizedBox(height: 20),
                  Text(t.onTheEasel.toUpperCase(), style: LexiText.label(p.muted)),
                  const SizedBox(height: 12),
                  _Easel(week: weeks.firstWhere((w) => w.isCurrent)),
                  const SizedBox(height: 28),
                  Text(t.finishedWeeks.toUpperCase(), style: LexiText.label(p.muted)),
                  const SizedBox(height: 12),
                  _Wall(weeks: weeks.where((w) => !w.isCurrent).toList()),
                ],
              ),
      ),
    );
  }
}

/// The current week, live: the same canvas as the hub, at today's stage.
class _Easel extends StatelessWidget {
  const _Easel({required this.week});
  final GalleryWeek week;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final t = L10n.of(context);
    final today = week.days.firstWhere((d) => d.isToday, orElse: () => week.days.last);
    return Semantics(
      button: true,
      label: '${t.onTheEasel}: ${week.signed ? '${week.painting.artist}, ${week.painting.title}' : t.unsigned}. '
          '${t.layersPainted(week.painted.length)}',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: () => context.push('/painting'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PaintingSheet(child: PaintingCanvas(painting: week.painting, painted: week.painted)),
            const SizedBox(height: 12),
            PaintingCaption(week: week, painted: week.painted.length),
            const SizedBox(height: 14),
            WeeklyBar(week: week.days),
            const SizedBox(height: 10),
            if (!week.complete)
              Text(today.painted ? t.nextLayerTomorrow : t.nextLayerToday,
                  style: LexiText.quote(today.painted ? p.inkSoft : p.sepia, size: 17)),
            if (week.quizOpen) ...[const SizedBox(height: 12), SignButton(week: week)],
          ],
        ),
      ),
    );
  }
}

/// Past weeks, two to a row, newest first.
class _Wall extends StatelessWidget {
  const _Wall({required this.weeks});
  final List<GalleryWeek> weeks;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final t = L10n.of(context);
    if (weeks.isEmpty) {
      return CustomPaint(
        painter: DashedBorderPainter(color: p.muted.withValues(alpha: 0.6)),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Text(t.galleryEmpty, style: LexiText.definition(p.inkSoft, size: 17)),
        ),
      );
    }
    return Column(
      children: [
        for (var i = 0; i < weeks.length; i += 2)
          Padding(
            padding: const EdgeInsets.only(bottom: 22),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: _Framed(week: weeks[i])),
                const SizedBox(width: 16),
                Expanded(child: i + 1 < weeks.length ? _Framed(week: weeks[i + 1]) : const SizedBox.shrink()),
              ],
            ),
          ),
      ],
    );
  }
}

class _Framed extends ConsumerWidget {
  const _Framed({required this.week});
  final GalleryWeek week;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Palette.of(context);
    final t = L10n.of(context);
    final thumb = ref.watch(paintingThumbnailProvider((painting: week.painting, mask: week.mask))).value;
    final range = weekRange(context, week.weekStart);
    return Semantics(
      button: true,
      label: '$range: ${week.signed ? '${week.painting.artist}, ${week.painting.title}' : t.unsigned}. '
          '${week.complete ? t.paintingComplete : t.layersPainted(week.painted.length)}',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: () => context.push('/painting?week=${week.weekStart}'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            PaintingSheet(
              child: AspectRatio(
                aspectRatio: week.painting.aspectRatio,
                child: thumb == null
                    ? ColoredBox(color: week.painting.paper)
                    : RawImage(image: thumb, fit: BoxFit.cover, filterQuality: FilterQuality.medium),
              ),
            ),
            const SizedBox(height: 8),
            Text(week.signed ? week.painting.title : t.unsigned,
                style: LexiText.quote(week.signed ? p.ink : p.muted, size: 16), maxLines: 2, overflow: TextOverflow.ellipsis),
            if (week.quizOpen)
              Text(t.signThePainting, style: LexiText.ui(p.gold, size: 12, weight: FontWeight.w600)),
            const SizedBox(height: 2),
            Row(
              children: [
                Expanded(child: Text(range, style: LexiText.ui(p.muted, size: 12))),
                Text(
                  week.complete ? t.paintingComplete.toUpperCase() : '${week.painted.length}/7',
                  style: week.complete ? LexiText.label(p.gold, size: 10) : LexiText.ui(p.inkSoft, size: 12),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
