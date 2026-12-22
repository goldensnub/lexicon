import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../app/l10n.dart';
import '../../../app/providers.dart';
import '../../../app/theme.dart';
import '../../collection/application/collection_controller.dart';
import '../../collection/data/collection_repository.dart';
import '../../practice/application/practice_providers.dart';
import '../../practice/presentation/practice_bar.dart';
import '../application/today_controller.dart';
import '../domain/word_entry.dart';
import 'lang_toggle.dart';
import 'word_view.dart';

class TodayScreen extends ConsumerWidget {
  const TodayScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Palette.of(context);
    final l = L10n.of(context);
    final lang = activeLang(ref);
    final day = ref.watch(todayProvider);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final today = ref.watch(todayWordsProvider(lang));

    final featured = today.value == null ? null : _featured(today.requireValue);
    final featuredStatus =
        featured == null ? null : ref.watch(collectionProvider(lang)).value?[featured.$1.word]?.status;
    final sittings = ref.watch(todaySittingsProvider).value;

    return Scaffold(
      extendBody: true,
      bottomNavigationBar: featured == null
          ? null
          : PinnedPracticeBar(
              practised: practisedToday(sittings, featured.$1),
              status: featuredStatus,
              onPractise: () => context.push('/sitting/${lang.name}/${Uri.encodeComponent(featured.$1.word)}'),
              onSave: () => ref.read(collectionProvider(lang).notifier).toggleSaved(featured.$1, featured.$2),
              onKnow: () => _know(context, ref, lang, featured.$1, featured.$2),
            ),
      body: SafeArea(
        bottom: false,
        child: CustomScrollView(
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(Navigator.canPop(context) ? 12 : 24, 16, 12, 0),
              sliver: SliverToBoxAdapter(
                child: Row(
                  children: [
                    if (Navigator.canPop(context)) ...[
                      IconButton(
                        tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                        onPressed: () => Navigator.maybePop(context),
                        icon: CustomPaint(size: const Size(22, 22), painter: _ChevronPainter(p.ink)),
                        style: IconButton.styleFrom(minimumSize: const Size(44, 44)),
                      ),
                      const SizedBox(width: 4),
                    ],
                    Expanded(
                      child: Text(
                        _formatDate(day.date, locale),
                        style: LexiText.ui(p.inkSoft, size: 14, weight: FontWeight.w500),
                      ),
                    ),
                    const LangToggle(),
                    IconButton(
                      tooltip: l.settings,
                      onPressed: () => context.push('/settings'),
                      icon: Icon(Icons.settings_outlined, color: p.inkSoft),
                      style: IconButton.styleFrom(minimumSize: const Size(44, 44)),
                    ),
                  ],
                ),
              ),
            ),
            SliverPadding(
              // extendBody: the pinned bar overlaps the scroll view, so pad past it.
              padding: EdgeInsets.fromLTRB(24, 8, 24, PinnedPracticeBar.clearance(context)),
              sliver: SliverToBoxAdapter(
                child: today.when(
                  data: (s) => _TodayBody(lang: lang, state: s),
                  loading: () => const Padding(
                    padding: EdgeInsets.only(top: 120),
                    child: Center(child: CircularProgressIndicator.adaptive()),
                  ),
                  error: (_, _) => _Fallback(onRetry: () => ref.invalidate(todayWordsProvider(lang))),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The word the pinned bar acts on (and the sitting practises): the newest
  /// bonus, else the daily word.
  static (WordEntry, WordOrigin) _featured(TodayState s) =>
      s.bonuses.isEmpty ? (s.daily, WordOrigin.daily) : (s.bonuses.last, WordOrigin.bonus);

  /// "I know this one": marks known and deals a bonus; says so when the pool ran dry.
  static Future<void> _know(BuildContext context, WidgetRef ref, WordLang lang, WordEntry entry, WordOrigin origin) async {
    final l = L10n.of(context);
    final before = ref.read(todayWordsProvider(lang)).value;
    final wasKnown = ref.read(collectionProvider(lang)).value?[entry.word]?.status == WordStatus.known;
    await ref.read(todayWordsProvider(lang).notifier).iKnowThis(entry, origin);
    final after = ref.read(todayWordsProvider(lang)).value;
    final dealtNothing = !wasKnown && (after?.bonuses.length ?? 0) == (before?.bonuses.length ?? 0);
    if (dealtNothing && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l.noMoreBonus)));
    }
  }

  static String _formatDate(DateTime d, String locale) {
    try {
      return DateFormat.MMMMEEEEd(locale).format(d);
    } catch (_) {
      return DateFormat.MMMMEEEEd().format(d); // locale data not initialised
    }
  }
}

class _TodayBody extends ConsumerWidget {
  const _TodayBody({required this.lang, required this.state});
  final WordLang lang;
  final TodayState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Palette.of(context);
    final l = L10n.of(context);
    final collection = ref.watch(collectionProvider(lang)).value ?? const {};
    WordStatus? statusOf(WordEntry e) => collection[e.word]?.status;

    Widget full(WordEntry entry) => WordView(entry: entry);

    if (state.bonuses.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l.wordOfTheDay.toUpperCase(), style: LexiText.label(p.muted)),
          const SizedBox(height: 10),
          if (statusOf(state.daily) == WordStatus.known) ...[
            _Note(text: l.alreadyKnown),
            const SizedBox(height: 10),
          ],
          full(state.daily),
        ],
      );
    }

    final newest = state.bonuses.last;
    final older = state.bonuses.reversed.skip(1).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _CompactWord(
          label: l.wordOfTheDay,
          entry: state.daily,
          status: statusOf(state.daily),
        ),
        const SizedBox(height: 24),
        Text(l.bonusWord.toUpperCase(), style: LexiText.label(p.muted)),
        const SizedBox(height: 10),
        full(newest),
        for (final b in older) ...[
          const SizedBox(height: 12),
          _CompactWord(label: l.bonusWord, entry: b, status: statusOf(b)),
        ],
      ],
    );
  }
}

/// One-line card for a word already dealt with today; opens its page.
class _CompactWord extends StatelessWidget {
  const _CompactWord({required this.label, required this.entry, required this.status});
  final String label;
  final WordEntry entry;
  final WordStatus? status;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final l = L10n.of(context);
    final statusText = switch (status) {
      WordStatus.known => l.known,
      WordStatus.saved => l.savedInChroma,
      _ => null,
    };
    return Material(
      color: p.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: p.border)),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => context.push('/word/${entry.lang.name}/${Uri.encodeComponent(entry.word)}'),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(color: p.posColor(entry.primaryPos), shape: BoxShape.circle),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label.toUpperCase(), style: LexiText.label(p.muted, size: 11)),
                    const SizedBox(height: 2),
                    Text(entry.word, style: LexiText.headword(p.ink, size: 28)),
                  ],
                ),
              ),
              if (statusText != null) Text(statusText, style: LexiText.ui(p.inkSoft, size: 13, weight: FontWeight.w600)),
              Icon(Icons.chevron_right, color: p.muted),
            ],
          ),
        ),
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(color: p.paperDeep, borderRadius: BorderRadius.circular(12)),
      child: Row(
        children: [
          Icon(Icons.check_circle_outline, size: 18, color: p.viridian),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: LexiText.ui(p.inkSoft, size: 14))),
        ],
      ),
    );
  }
}

/// Shown if the word pools can't be loaded. Quietly literate, never a stack trace.
class _Fallback extends StatelessWidget {
  const _Fallback({required this.onRetry});
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final fr = L10n.of(context).fr;
    return Padding(
      padding: const EdgeInsets.only(top: 80),
      child: Column(
        children: [
          Text(fr ? 'L’encre a séché.' : 'The ink ran dry.', style: LexiText.title(p.ink)),
          const SizedBox(height: 8),
          Text(
            fr ? 'Impossible d’ouvrir le mot du jour.' : 'Today’s word couldn’t be opened.',
            style: LexiText.ui(p.inkSoft),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          OutlinedButton(onPressed: onRetry, child: Text(fr ? 'Réessayer' : 'Try again')),
        ],
      ),
    );
  }
}

/// Thin stroke chevron, matching the style tile icons.
class _ChevronPainter extends CustomPainter {
  _ChevronPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final w = size.width, h = size.height;
    canvas.drawPath(Path()..moveTo(w * 0.62, h * 0.2)..lineTo(w * 0.32, h * 0.5)..lineTo(w * 0.62, h * 0.8), paint);
  }

  @override
  bool shouldRepaint(_ChevronPainter old) => old.color != color;
}
