import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../app/providers.dart';
import '../../app/theme.dart';
import '../atelier/application/hub_stats.dart';
import '../collection/application/collection_controller.dart';
import '../easel/application/arrival.dart';
import '../easel/application/sky.dart';
import '../painting/application/painting_providers.dart';
import '../practice/application/practice_providers.dart';
import '../practice/data/practice_repository.dart';
import '../practice/domain/exercises.dart';
import '../settings/application/settings.dart';
import '../words/application/today_controller.dart';
import '../words/domain/word_entry.dart';

/// Developer tools, shown at the bottom of Settings in debug builds only
/// (the caller guards with `kDebugMode`). English only on purpose.
class DebugPanel extends ConsumerWidget {
  const DebugPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Palette.of(context);
    final day = ref.watch(todayProvider);
    final today = ref.read(todayProvider.notifier);
    final offset = today.debugOffsetDays;
    final langs = ref.watch(settingsProvider).value?.languages ?? const {WordLang.en};
    ref.watch(skyProvider); // rebuild when the light is pinned

    return Container(
      margin: const EdgeInsets.only(top: 32),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: p.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: p.border, style: BorderStyle.solid),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('DEVELOPER', style: LexiText.label(p.vermilion)),
          const SizedBox(height: 4),
          Text('Debug builds only. Never shipped.', style: LexiText.ui(p.muted, size: 13)),
          const SizedBox(height: 16),

          // Time travel: everything reads todayProvider, so the calendar, the
          // weekly bar and activity logging all follow the simulated day.
          Text('Simulated day', style: LexiText.ui(p.ink, weight: FontWeight.w600)),
          const SizedBox(height: 6),
          Row(
            children: [
              IconButton(
                tooltip: 'Previous day',
                onPressed: () => today.shiftDays(-1),
                icon: const Icon(Icons.chevron_left),
                style: IconButton.styleFrom(minimumSize: const Size(44, 44)),
              ),
              Expanded(
                child: Text(
                  '${DateFormat.yMMMEd().format(day.date)}'
                  '${offset == 0 ? '' : '  (${offset > 0 ? '+' : ''}$offset d)'}',
                  textAlign: TextAlign.center,
                  style: LexiText.ui(p.ink, size: 15),
                ),
              ),
              IconButton(
                tooltip: 'Next day',
                onPressed: () => today.shiftDays(1),
                icon: const Icon(Icons.chevron_right),
                style: IconButton.styleFrom(minimumSize: const Size(44, 44)),
              ),
            ],
          ),
          Align(
            alignment: Alignment.center,
            child: TextButton(
              onPressed: offset == 0 ? null : today.resetOffset,
              child: const Text('Back to today'),
            ),
          ),
          const SizedBox(height: 12),

          // The Easel's light normally follows the clock.
          Text('Easel light', style: LexiText.ui(p.ink, weight: FontWeight.w600)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              ChoiceChip(
                label: const Text('Clock'),
                selected: ref.read(skyProvider.notifier).pinned == null,
                onSelected: (_) => ref.read(skyProvider.notifier).pin(null),
              ),
              for (final phase in DayPhase.values)
                ChoiceChip(
                  label: Text(phase.name),
                  selected: ref.read(skyProvider.notifier).pinned == phase,
                  onSelected: (_) => ref.read(skyProvider.notifier).pin(phase),
                ),
            ],
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () {
              ref.read(arrivalProvider.notifier).replay();
              context.go('/atelier');
            },
            icon: const Icon(Icons.mail_outline, size: 20),
            label: const Text('Bring today’s letter again'),
          ),
          const SizedBox(height: 12),

          Text('Words', style: LexiText.ui(p.ink, weight: FontWeight.w600)),
          const SizedBox(height: 6),
          for (final lang in WordLang.values.where(langs.contains))
            ref.watch(poolsProvider(lang)).maybeWhen(
                  data: (pools) => Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      '${lang.name.toUpperCase()}: ${pools.daily.length} daily · '
                      '${pools.bonusByTier.values.fold<int>(0, (a, t) => a + t.length)} bonus '
                      '(${[1, 2, 3].map((t) => pools.bonusByTier[t]?.length ?? 0).join(' / ')})',
                      style: LexiText.ui(p.inkSoft, size: 13),
                    ),
                  ),
                  orElse: () => const SizedBox.shrink(),
                ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => _randomWord(context, ref, langs),
            icon: const Icon(Icons.shuffle, size: 20),
            label: const Text('Open a random word'),
          ),
          const SizedBox(height: 16),

          Text('Weekly painting', style: LexiText.ui(p.ink, weight: FontWeight.w600)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () => _paintWeek(context, ref, langs),
                icon: const Icon(Icons.brush_outlined, size: 20),
                label: const Text('Paint Mon → today'),
              ),
              OutlinedButton.icon(
                onPressed: () => _replayReveals(context, ref),
                icon: const Icon(Icons.replay, size: 20),
                label: const Text('Brush in again'),
              ),
              OutlinedButton.icon(
                onPressed: () => context.push('/quiz?week=${weekStartOf(day)}'),
                icon: const Icon(Icons.draw_outlined, size: 20),
                label: const Text('Open this week’s quiz'),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text('Paint: completes a sitting on each daily word of the week so far (go back to the Atelier to watch). '
              'The quiz opens on Sunday once that day is painted, or right away from here (needs 3 practised words). '
              'Shift the day by 7 to see the next painting.',
              style: LexiText.ui(p.muted, size: 12)),
          const SizedBox(height: 16),

          Text('Progress', style: LexiText.ui(p.ink, weight: FontWeight.w600)),
          const SizedBox(height: 6),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(foregroundColor: p.vermilion, side: BorderSide(color: p.vermilion)),
            onPressed: () => _confirmReset(context, ref),
            icon: const Icon(Icons.restart_alt, size: 20),
            label: const Text('Reset progress'),
          ),
          const SizedBox(height: 4),
          Text('Clears collection, bonus words, sittings, signatures and activity. Settings stay.',
              style: LexiText.ui(p.muted, size: 12)),
        ],
      ),
    );
  }

  Future<void> _randomWord(BuildContext context, WidgetRef ref, Set<WordLang> langs) async {
    final rnd = math.Random();
    final lang = langs.elementAt(rnd.nextInt(langs.length));
    final pools = await ref.read(poolsProvider(lang).future);
    final all = [...pools.daily, for (final tier in pools.bonusByTier.values) ...tier];
    if (all.isEmpty || !context.mounted) return;
    final entry = all[rnd.nextInt(all.length)];
    context.push('/word/${lang.name}/${Uri.encodeComponent(entry.word)}');
  }

  /// Records a finished sitting for every unpainted day from Monday to the
  /// simulated today, on that day's daily word in the first followed
  /// language. The "sentence" is a dictionary example, so the quiz's
  /// "your sentences" round has material.
  Future<void> _paintWeek(BuildContext context, WidgetRef ref, Set<WordLang> langs) async {
    final day = ref.read(todayProvider);
    final lang = WordLang.values.firstWhere(langs.contains);
    final pools = await ref.read(poolsProvider(lang).future);
    final stats = await ref.read(hubStatsProvider.future);
    final repo = ref.read(practiceRepositoryProvider);
    final start = weekStartOf(day);
    for (var i = 0; i <= day.daysSince(start); i++) {
      if (stats.week[i].painted) continue;
      final d = start.addDays(i);
      final entry = pools.dailyFor(d);
      final example = entry.meanings
          .expand((m) => m.senses)
          .expand((s) => s.examples)
          .map((e) => e.text)
          .where((t) => mentionsWord(t, entry.word))
          .firstOrNull;
      await repo.completeSitting(Sitting(
        day: d,
        lang: lang,
        word: entry.word,
        theme: 'debug',
        sentence: example ?? 'A debug sentence that uses ${entry.word} in passing.',
      ));
    }
    ref.invalidate(activityRevisionProvider);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Week painted. Open the Atelier.')));
    }
  }

  Future<void> _replayReveals(BuildContext context, WidgetRef ref) async {
    await ref.read(localDbProvider).setSetting('painting_revealed', '');
    ref.invalidate(revealedDaysProvider);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Painted days will brush in again.')));
    }
  }

  Future<void> _confirmReset(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reset progress?'),
        content: const Text('Your collection, bonus words, streaks and weekly bar will be erased.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Reset')),
        ],
      ),
    );
    if (ok != true) return;
    final db = ref.read(localDbProvider).db;
    await db.transaction((txn) async {
      await txn.delete('collection');
      await txn.delete('bonus_assignments');
      await txn.delete('activity');
      await txn.delete('sittings');
      await txn.delete('signatures');
      await txn.delete('settings', where: 'key = ?', whereArgs: ['painting_revealed']);
    });
    ref.invalidate(revealedDaysProvider);
    ref.invalidate(collectionProvider);
    ref.invalidate(todayWordsProvider);
    ref.invalidate(activityRevisionProvider);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Progress reset.')));
    }
  }
}
