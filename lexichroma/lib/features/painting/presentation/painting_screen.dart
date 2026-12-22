import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/l10n.dart';
import '../../../app/theme.dart';
import '../../../core/day_key.dart';
import '../../atelier/presentation/weekly_bar.dart';
import '../application/gallery.dart';
import 'gallery_screen.dart' show weekRange;
import 'painting_canvas.dart';
import 'painting_card.dart';

/// A week's painting up close (this week unless [week] names another Monday):
/// credit, the week's layers, and a replay of every painted day brushing in.
class PaintingScreen extends ConsumerStatefulWidget {
  const PaintingScreen({super.key, this.week});
  final DayKey? week;

  @override
  ConsumerState<PaintingScreen> createState() => _PaintingScreenState();
}

class _PaintingScreenState extends ConsumerState<PaintingScreen> {
  final _canvas = GlobalKey<PaintingCanvasState>();

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final t = L10n.of(context);
    final weeks = ref.watch(galleryProvider).value;
    final entry = weeks?.where((w) => widget.week == null ? w.isCurrent : w.weekStart == widget.week).firstOrNull;
    final painting = entry?.painting;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          entry == null || entry.isCurrent ? t.weeklyPainting : weekRange(context, entry.weekStart),
          style: LexiText.ui(p.ink, size: 16, weight: FontWeight.w600),
        ),
      ),
      body: entry == null || painting == null
          ? const SizedBox.shrink()
          : () {
              final painted = entry.painted;
              final missed = entry.days.any((d) => !d.painted && !d.isToday && !d.isFuture);
              return ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
                children: [
                  PaintingSheet(
                    child: PaintingCanvas(
                      key: _canvas,
                      painting: painting,
                      painted: painted,
                      dayDuration: const Duration(milliseconds: 3200),
                    ),
                  ),
                  const SizedBox(height: 16),
                  PaintingCaption(week: entry, painted: painted.length, large: true),
                  if (entry.signature case final sig?) ...[
                    const SizedBox(height: 10),
                    Text('“${sig.caption}”', style: LexiText.quote(p.inkSoft, size: 18)),
                  ],
                  if (entry.quizOpen) ...[const SizedBox(height: 16), SignButton(week: entry)],
                  const SizedBox(height: 20),
                  WeeklyBar(week: entry.days),
                  const SizedBox(height: 16),
                  if (painted.isEmpty)
                    Text(t.paintingBlank, style: LexiText.definition(p.inkSoft, size: 17))
                  else if (missed)
                    Text(t.paintingMissedNote, style: LexiText.definition(p.inkSoft, size: 17)),
                  if (painted.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: OutlinedButton.icon(
                        onPressed: () => _canvas.currentState?.replay(painted.toList()..sort()),
                        icon: const Icon(Icons.replay, size: 20),
                        label: Text(t.replayWeek),
                      ),
                    ),
                  ],
                  if (entry.signed) ...[
                    const SizedBox(height: 28),
                    Divider(color: p.border, height: 1),
                    const SizedBox(height: 16),
                    if (painting.medium.isNotEmpty) ...[
                      Text(painting.medium, style: LexiText.ui(p.inkSoft, size: 13)),
                      const SizedBox(height: 8),
                    ],
                    Text('${t.fromTheCollection} · ${painting.credit}', style: LexiText.ui(p.muted, size: 12)),
                  ],
                ],
              );
            }(),
    );
  }
}
