import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../app/l10n.dart';
import '../../../app/providers.dart';
import '../../../app/stroke_icons.dart';
import '../../../app/theme.dart';
import '../../collection/application/collection_controller.dart';
import '../../collection/data/collection_repository.dart';
import '../../words/application/today_controller.dart';
import '../../words/domain/word_entry.dart';
import '../../painting/presentation/painting_card.dart';
import '../application/hub_stats.dart';
import 'paint_bits.dart';
import 'weekly_bar.dart';

/// The home hub: the week (its painting and bar), today's words, the Chroma
/// at a glance.
class AtelierScreen extends ConsumerWidget {
  const AtelierScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Palette.of(context);
    final stats = ref.watch(hubStatsProvider);
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: p.ink,
          onRefresh: () async {
            ref.read(todayProvider.notifier).refresh();
            ref.invalidate(hubStatsProvider);
            await ref.read(hubStatsProvider.future);
          },
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
            children: [
              const _Header(),
              const SizedBox(height: 16),
              switch (stats) {
                AsyncData(:final value) => _Hub(stats: value),
                AsyncError() => _ErrorCard(onRetry: () => ref.invalidate(hubStatsProvider)),
                _ => const Padding(
                    padding: EdgeInsets.only(top: 120),
                    child: Center(child: SizedBox.square(dimension: 28, child: CircularProgressIndicator(strokeWidth: 2))),
                  ),
              },
            ],
          ),
        ),
      ),
    );
  }
}

class _Header extends ConsumerWidget {
  const _Header();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Palette.of(context);
    final t = L10n.of(context);
    final day = ref.watch(todayProvider);
    final painted = ref.watch(hubStatsProvider).value?.paintedThisWeek;
    final locale = Localizations.localeOf(context).languageCode;
    String date;
    try {
      date = DateFormat.MMMMEEEEd(locale).format(day.date);
    } catch (_) {
      date = '$day';
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text(t.atelier, style: LexiText.title(p.ink, size: 34))),
            IconButton(
              tooltip: t.settings,
              onPressed: () => context.push('/settings'),
              icon: StrokeIcon(StrokeIcons.gear, color: p.ink),
              constraints: const BoxConstraints.tightFor(width: 44, height: 44),
            ),
          ],
        ),
        Text.rich(
          TextSpan(children: [
            TextSpan(text: date),
            if (painted != null) ...[
              const TextSpan(text: ' · '),
              TextSpan(text: t.daysPainted(painted), style: LexiText.ui(p.ink, size: 14, weight: FontWeight.w600)),
            ],
          ]),
          style: LexiText.ui(p.inkSoft, size: 14),
        ),
      ],
    );
  }
}

class _Hub extends ConsumerWidget {
  const _Hub({required this.stats});
  final HubStats stats;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Palette.of(context);
    final t = L10n.of(context);
    final langs = WordLang.values.where(stats.perLang.containsKey).toList();
    final today = stats.week.firstWhere((d) => d.isToday, orElse: () => stats.week.last);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(t.thisWeek.toUpperCase(), style: LexiText.label(p.muted)),
              const SizedBox(height: 14),
              // Each painted day lays one layer of the week's watercolour.
              PaintingHero(week: stats.week),
              const SizedBox(height: 18),
              WeeklyBar(week: stats.week),
              const SizedBox(height: 14),
              Text(t.streakLine(stats.currentStreak, stats.bestStreak),
                  style: LexiText.ui(p.ink, size: 14, weight: FontWeight.w600)),
              const SizedBox(height: 4),
              Text(
                today.painted ? t.todayPainted : t.paintTodayPrompt,
                style: LexiText.quote(today.painted ? p.inkSoft : p.sepia, size: 17),
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        Text(t.todaysWords.toUpperCase(), style: LexiText.label(p.muted)),
        const SizedBox(height: 10),
        if (langs.length == 2)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: _TodayWordCard(lang: langs[0])),
                const SizedBox(width: 12),
                Expanded(child: _TodayWordCard(lang: langs[1])),
              ],
            ),
          )
        else
          for (final l in langs) _TodayWordCard(lang: l),
        const SizedBox(height: 22),
        _ChromaStats(stats: stats, langs: langs),
        const SizedBox(height: 22),
        if (stats.weekWords.isNotEmpty) ...[
          Text(t.thisWeeksWords.toUpperCase(), style: LexiText.label(p.muted)),
          const SizedBox(height: 8),
          _WeekWords(words: stats.weekWords, showLang: langs.length > 1),
          const SizedBox(height: 22),
        ],
        const _PracticeTeaser(),
      ],
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child, this.padding = const EdgeInsets.all(16)});
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: p.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: p.border),
      ),
      child: child,
    );
  }
}

class _TodayWordCard extends ConsumerWidget {
  const _TodayWordCard({required this.lang});
  final WordLang lang;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Palette.of(context);
    final t = L10n.of(context);
    final today = ref.watch(todayWordsProvider(lang)).value;
    final collection = ref.watch(collectionProvider(lang)).value;
    if (today == null) {
      return Container(
        height: 132,
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(color: p.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: p.border)),
      );
    }
    final entry = today.daily;
    final status = collection?[entry.word]?.status;
    final statusText = switch (status) {
      WordStatus.known => t.statusKnown,
      WordStatus.saved => t.statusSaved,
      _ => t.statusNew,
    };
    return Semantics(
      button: true,
      label: '${t.langName(lang)}, ${entry.word}, $statusText',
      excludeSemantics: true,
      child: Material(
        color: p.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: p.border)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            ref.read(activeLangProvider.notifier).select(lang);
            context.push('/today');
          },
          child: Stack(
            children: [
              Positioned(
                right: -14,
                top: -12,
                width: 96,
                height: 74,
                child: CustomPaint(
                  painter: BloomPainter(seed: stableSeed(entry.word), color: p.washOf(entry.primaryPos), blend: p.washBlend),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${t.langShort(lang)} · ${statusText.toUpperCase()}'
                      '${today.bonuses.isNotEmpty ? '  ${t.bonusCount(today.bonuses.length)}' : ''}',
                      style: LexiText.label(p.muted, size: 11),
                    ),
                    const SizedBox(height: 28),
                    Text(entry.word, style: LexiText.headword(p.ink, size: 30), maxLines: 2, overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 6),
                    Text.rich(
                      TextSpan(children: [
                        TextSpan(
                          text: posName(entry.primaryPos, lang),
                          style: LexiText.ui(p.posColor(entry.primaryPos), size: 12, weight: FontWeight.w600),
                        ),
                        TextSpan(text: ' · ${entry.rarity.stone}'),
                      ]),
                      style: LexiText.ui(p.inkSoft, size: 12),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ChromaStats extends StatelessWidget {
  const _ChromaStats({required this.stats, required this.langs});
  final HubStats stats;
  final List<WordLang> langs;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final t = L10n.of(context);
    final rarity = stats.byRarity;
    Widget number(int n, String label) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('$n', style: LexiText.title(p.ink, size: 34)),
              const SizedBox(height: 2),
              Text(label, style: LexiText.ui(p.muted, size: 12)),
            ],
          ),
        );
    return Semantics(
      button: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => context.go('/chroma'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(t.yourChroma, style: LexiText.title(p.ink, size: 26)),
            const SizedBox(height: 12),
            Container(
              decoration: BoxDecoration(
                color: p.card,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: p.border),
              ),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: number(stats.totalMet, t.wordsMet)),
                    VerticalDivider(width: 1, color: p.border),
                    Expanded(child: number(stats.totalKnown, t.wordsKnown)),
                    VerticalDivider(width: 1, color: p.border),
                    Expanded(child: number(stats.bestStreak, t.bestStreak)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                for (final r in Rarity.values) ...[
                  if (r != Rarity.values.first) const SizedBox(width: 10),
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: p.card,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: p.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          GemIcon(rarity: r, size: 26),
                          const SizedBox(height: 6),
                          Text('${rarity[r] ?? 0}', style: LexiText.title(p.ink, size: 24)),
                          Text(r.stone, style: LexiText.ui(p.muted, size: 11)),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
            if (langs.length == 2) ...[
              const SizedBox(height: 12),
              _LangSplit(a: stats.perLang[langs[0]]!, b: stats.perLang[langs[1]]!),
            ],
          ],
        ),
      ),
    );
  }
}

class _LangSplit extends StatelessWidget {
  const _LangSplit({required this.a, required this.b});
  final LangStats a, b;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final t = L10n.of(context);
    final total = a.met + b.met;
    final fa = total == 0 ? 1 : a.met, fb = total == 0 ? 1 : b.met;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(5),
          child: SizedBox(
            height: 10,
            child: Row(
              children: [
                if (fa > 0) Expanded(flex: fa, child: ColoredBox(color: p.washOf('noun').withValues(alpha: 0.75))),
                if (fb > 0) Expanded(flex: fb, child: ColoredBox(color: p.washOf('adj').withValues(alpha: 0.75))),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('${t.langName(a.lang)} · ${a.met}', style: LexiText.ui(p.inkSoft, size: 12)),
            Text('${t.langName(b.lang)} · ${b.met}', style: LexiText.ui(p.inkSoft, size: 12)),
          ],
        ),
      ],
    );
  }
}

class _WeekWords extends StatelessWidget {
  const _WeekWords({required this.words, required this.showLang});
  final List<WeekWord> words;
  final bool showLang;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final t = L10n.of(context);
    return _Card(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      child: Column(
        children: [
          for (var i = 0; i < words.length; i++) ...[
            if (i > 0) Divider(height: 1, color: p.border),
            InkWell(
              onTap: () => context.push('/word/${words[i].entry.lang.name}/${Uri.encodeComponent(words[i].entry.word)}'),
              child: SizedBox(
                height: 44,
                child: Row(
                  children: [
                    SizedBox(
                      width: 38,
                      child: Text(t.dayShort[words[i].day.date.weekday - 1], style: LexiText.ui(p.muted, size: 12)),
                    ),
                    Expanded(
                      child: Text(words[i].entry.word,
                          style: LexiText.definition(p.ink, size: 20), maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                    if (showLang) Text(t.langShort(words[i].entry.lang), style: LexiText.ui(p.muted, size: 11)),
                    const SizedBox(width: 10),
                    _StatusMark(status: words[i].status),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _StatusMark extends StatelessWidget {
  const _StatusMark({required this.status});
  final WordStatus? status;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final t = L10n.of(context);
    return SizedBox(
      width: 18,
      child: switch (status) {
        WordStatus.known => Icon(Icons.check_circle, size: 16, color: p.viridian, semanticLabel: t.statusKnown),
        WordStatus.saved => Icon(Icons.bookmark, size: 16, color: p.ultramarine, semanticLabel: t.statusSaved),
        _ => Icon(Icons.circle_outlined, size: 12, color: p.border),
      },
    );
  }
}

class _PracticeTeaser extends StatelessWidget {
  const _PracticeTeaser();

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final t = L10n.of(context);
    return CustomPaint(
      painter: DashedBorderPainter(color: p.muted.withValues(alpha: 0.6)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Icon(Icons.brush_outlined, color: p.ink, size: 22),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(t.practiceTitle, style: LexiText.ui(p.ink, size: 15, weight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text(t.practiceBody, style: LexiText.ui(p.muted, size: 12)),
                ],
              ),
            ),
            Text(t.soon.toUpperCase(), style: LexiText.label(p.gold, size: 11)),
          ],
        ),
      ),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.onRetry});
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final t = L10n.of(context);
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(t.hubError, style: LexiText.definition(p.ink)),
          const SizedBox(height: 12),
          OutlinedButton(onPressed: onRetry, child: Text(t.retry)),
        ],
      ),
    );
  }
}

