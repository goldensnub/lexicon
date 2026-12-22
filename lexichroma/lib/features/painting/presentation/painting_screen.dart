import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/l10n.dart';
import '../../../app/theme.dart';
import '../../atelier/application/hub_stats.dart';
import '../../atelier/presentation/weekly_bar.dart';
import '../application/painting_providers.dart';
import 'painting_canvas.dart';
import 'painting_card.dart';

/// The weekly painting up close: credit, the week's layers, and a replay of
/// every painted day brushing in.
class PaintingScreen extends ConsumerStatefulWidget {
  const PaintingScreen({super.key});

  @override
  ConsumerState<PaintingScreen> createState() => _PaintingScreenState();
}

class _PaintingScreenState extends ConsumerState<PaintingScreen> {
  final _canvas = GlobalKey<PaintingCanvasState>();

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final t = L10n.of(context);
    final painting = ref.watch(weeklyPaintingProvider).value;
    final stats = ref.watch(hubStatsProvider).value;

    return Scaffold(
      appBar: AppBar(title: Text(t.weeklyPainting, style: LexiText.ui(p.ink, size: 16, weight: FontWeight.w600))),
      body: painting == null || stats == null
          ? const SizedBox.shrink()
          : () {
              final painted = paintedLayers(stats.week);
              final missed = stats.week.any((d) => !d.painted && !d.isToday && !d.isFuture);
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
                  PaintingCaption(painting: painting, painted: painted.length, large: true),
                  const SizedBox(height: 20),
                  WeeklyBar(week: stats.week),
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
                  const SizedBox(height: 28),
                  Divider(color: p.border, height: 1),
                  const SizedBox(height: 16),
                  if (painting.medium.isNotEmpty) ...[
                    Text(painting.medium, style: LexiText.ui(p.inkSoft, size: 13)),
                    const SizedBox(height: 8),
                  ],
                  Text('${t.fromTheCollection} · ${painting.credit}', style: LexiText.ui(p.muted, size: 12)),
                ],
              );
            }(),
    );
  }
}
