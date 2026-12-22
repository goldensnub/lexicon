import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/l10n.dart';
import '../../../app/theme.dart';
import '../../atelier/application/hub_stats.dart';
import '../application/painting_providers.dart';
import '../domain/weekly_painting.dart';
import 'painting_canvas.dart';

/// Painted days of [week] as layer indexes (0 = Monday).
Set<int> paintedLayers(List<DayMark> week) => {for (var i = 0; i < week.length; i++) if (week[i].painted) i};

/// The hub's hero: this week's watercolour, one layer per painted day.
/// A newly painted day brushes in the next time the hub is on screen.
class PaintingHero extends ConsumerWidget {
  const PaintingHero({super.key, required this.week});
  final List<DayMark> week;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Palette.of(context);
    final t = L10n.of(context);
    final painting = ref.watch(weeklyPaintingProvider).value;
    final revealed = ref.watch(revealedDaysProvider).value;
    if (painting == null || revealed == null) return const SizedBox.shrink();
    final painted = paintedLayers(week);
    final animate = (painted.difference(revealed).toList()..sort());

    return Semantics(
      button: true,
      label: '${t.weeklyPainting}: ${painting.artist}, ${painting.title}. ${t.layersPainted(painted.length)}',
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
            PaintingCaption(painting: painting, painted: painted.length),
            if (painted.isEmpty) ...[
              const SizedBox(height: 6),
              Text(t.paintingBlank, style: LexiText.ui(p.muted, size: 13)),
            ],
          ],
        ),
      ),
    );
  }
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

/// Title in italics, artist and date, and how many layers are down.
class PaintingCaption extends StatelessWidget {
  const PaintingCaption({super.key, required this.painting, required this.painted, this.large = false});
  final WeeklyPainting painting;
  final int painted;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final t = L10n.of(context);
    final complete = painted == 7;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(painting.title, style: LexiText.quote(p.ink, size: large ? 26 : 19)),
              const SizedBox(height: 2),
              Text(
                [painting.artist, if (painting.date.isNotEmpty) painting.date].join(' · '),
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
