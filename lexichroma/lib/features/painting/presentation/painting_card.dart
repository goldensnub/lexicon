import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/l10n.dart';
import '../../../app/theme.dart';
import '../../atelier/application/hub_stats.dart';
import '../../practice/domain/quiz.dart';
import '../application/gallery.dart';
import '../application/painting_providers.dart';
import 'painting_canvas.dart';

/// Painted days of [week] as layer indexes (0 = Monday).
Set<int> paintedLayers(List<DayMark> week) => {for (var i = 0; i < week.length; i++) if (week[i].painted) i};

/// The hub's hero: this week's watercolour, one layer per painted day.
/// A newly painted day brushes in the next time the hub is on screen. The
/// credit stays hidden until the week's quiz is passed. Last week's quiz,
/// while still open, gets a reminder card here too.
class PaintingHero extends ConsumerWidget {
  const PaintingHero({super.key, required this.week});
  final List<DayMark> week;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Palette.of(context);
    final t = L10n.of(context);
    final weeks = ref.watch(galleryProvider).value;
    final current = weeks?.where((w) => w.isCurrent).firstOrNull;
    final revealed = ref.watch(revealedDaysProvider).value;
    if (current == null || revealed == null) return const SizedBox.shrink();
    final painting = current.painting;
    final painted = paintedLayers(week);
    final animate = (painted.difference(revealed).toList()..sort());
    final lastWeekOpen = weeks!.where((w) => !w.isCurrent && w.quizOpen).firstOrNull;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (lastWeekOpen != null) ...[
          _QuizReminder(week: lastWeekOpen),
          const SizedBox(height: 14),
        ],
        Semantics(
          button: true,
          label: '${t.weeklyPainting}: ${current.signed ? '${painting.artist}, ${painting.title}' : t.unsigned}. '
              '${t.layersPainted(painted.length)}',
          excludeSemantics: true,
          child: GestureDetector(
            onTap: () => context.push('/painting'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PaintingSheet(
                  child: PaintingCanvas(
                    painting: painting,
                    painted: painted,
                    animate: animate,
                    onRevealed: (d) => ref.read(revealedDaysProvider.notifier).markRevealed(d),
                  ),
                ),
                const SizedBox(height: 10),
                PaintingCaption(week: current, painted: painted.length),
                if (painted.isEmpty) ...[
                  const SizedBox(height: 6),
                  Text(t.paintingBlank, style: LexiText.ui(p.muted, size: 13)),
                ],
              ],
            ),
          ),
        ),
        if (current.quizOpen) ...[
          const SizedBox(height: 12),
          SignButton(week: current),
        ],
      ],
    );
  }
}

/// Opens the week's quiz.
class SignButton extends StatelessWidget {
  const SignButton({super.key, required this.week});
  final GalleryWeek week;

  @override
  Widget build(BuildContext context) => FilledButton.icon(
        onPressed: () => context.push('/quiz?week=${week.weekStart}'),
        icon: const Icon(Icons.draw_outlined, size: 20),
        label: Text(L10n.of(context).signThePainting),
      );
}

/// Last week's painting is still waiting for its signature.
class _QuizReminder extends ConsumerWidget {
  const _QuizReminder({required this.week});
  final GalleryWeek week;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Palette.of(context);
    final t = L10n.of(context);
    final thumb = ref.watch(paintingThumbnailProvider((painting: week.painting, mask: week.mask))).value;
    return Material(
      color: p.gold.withValues(alpha: 0.10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: p.gold.withValues(alpha: 0.5))),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => context.push('/quiz?week=${week.weekStart}'),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              SizedBox(
                width: 56,
                height: 42,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: thumb == null ? ColoredBox(color: week.painting.paper) : RawImage(image: thumb, fit: BoxFit.cover),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(t.signThePainting, style: LexiText.ui(p.ink, size: 15, weight: FontWeight.w600)),
                    Text(t.unsignedOpen, style: LexiText.ui(p.inkSoft, size: 12)),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: p.muted),
            ],
          ),
        ),
      ),
    );
  }
}

/// Why a week's painting has no credit yet.
String unsignedHint(L10n t, GalleryWeek w) {
  if (w.quizOpen) return t.unsignedOpen;
  if (w.isCurrent) return t.unsignedCurrent;
  final words = {for (final s in w.sittings) '${s.lang.name}:${s.word}'}.length;
  return words < minQuizWords ? t.unsignedTooFew : t.unsignedMissed;
}

/// A loose sheet of watercolour paper resting on the card.
class PaintingSheet extends StatelessWidget {
  const PaintingSheet({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(3),
        boxShadow: [
          BoxShadow(color: p.ink.withValues(alpha: 0.10), blurRadius: 10, offset: const Offset(0, 3)),
          BoxShadow(color: p.ink.withValues(alpha: 0.06), blurRadius: 1, spreadRadius: 0.5),
        ],
      ),
      child: ClipRRect(borderRadius: BorderRadius.circular(3), child: child),
    );
  }
}

/// Title in italics, artist and date, and how many layers are down. Until
/// the week is signed: "Unsigned" and why.
class PaintingCaption extends StatelessWidget {
  const PaintingCaption({super.key, required this.week, required this.painted, this.large = false});
  final GalleryWeek week;
  final int painted;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final t = L10n.of(context);
    final painting = week.painting;
    final complete = painted == 7;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(week.signed ? painting.title : t.unsigned, style: LexiText.quote(p.ink, size: large ? 26 : 19)),
              const SizedBox(height: 2),
              Text(
                week.signed ? [painting.artist, if (painting.date.isNotEmpty) painting.date].join(' · ') : unsignedHint(t, week),
                style: LexiText.ui(p.inkSoft, size: large ? 14 : 12),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            (complete ? t.paintingComplete : t.layersPainted(painted)).toUpperCase(),
            style: LexiText.label(complete ? p.gold : p.muted, size: 11),
          ),
        ),
      ],
    );
  }
}
