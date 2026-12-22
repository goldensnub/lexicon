import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/day_key.dart';
import '../../collection/application/collection_controller.dart';
import '../../collection/data/collection_repository.dart';
import '../../practice/application/practice_providers.dart';
import '../../practice/data/practice_repository.dart';
import '../../settings/application/settings.dart';
import '../../words/domain/word_entry.dart';

/// Bumped (invalidated) whenever an activity is logged, so stats recompute.
final activityRevisionProvider = Provider<Object>((ref) => Object());

/// One day of the current week (Monday → Sunday). A day is *painted* when the
/// user finished a daily sitting (all three exercises on one word) that day,
/// in any language: the language tracks share one week and one painting.
/// Saving a word or marking it known doesn't paint.
class DayMark {
  const DayMark({required this.day, required this.painted, required this.isToday, required this.isFuture, this.pos, this.word, this.lang});
  final DayKey day;
  final bool painted;
  final bool isToday;
  final bool isFuture;

  /// Part of speech of the day's first practised word: its pigment colours the bar.
  final String? pos;
  final String? word;
  final WordLang? lang;
}

/// A shared daily word of this week, with what the user did with it.
class WeekWord {
  const WeekWord({required this.day, required this.entry, this.status});
  final DayKey day;
  final WordEntry entry;
  final WordStatus? status;
}

class LangStats {
  const LangStats({required this.lang, required this.met, required this.saved, required this.known, required this.byRarity});
  final WordLang lang;

  /// Words in the collection (seen, saved or known).
  final int met;
  final int saved;
  final int known;
  final Map<Rarity, int> byRarity;
}

class HubStats {
  const HubStats({
    required this.week,
    required this.currentStreak,
    required this.bestStreak,
    required this.perLang,
    required this.weekWords,
  });

  /// Monday → Sunday of the current week.
  final List<DayMark> week;

  /// Consecutive painted days ending today, or yesterday if today isn't painted yet.
  final int currentStreak;
  final int bestStreak;

  /// Followed languages only.
  final Map<WordLang, LangStats> perLang;

  /// The shared daily words from Monday to today, for every followed language.
  final List<WeekWord> weekWords;

  int get paintedThisWeek => week.where((d) => d.painted).length;
  int get totalMet => perLang.values.fold(0, (a, s) => a + s.met);
  int get totalKnown => perLang.values.fold(0, (a, s) => a + s.known);
  int get totalSaved => perLang.values.fold(0, (a, s) => a + s.saved);
  Map<Rarity, int> get byRarity => {
        for (final r in Rarity.values) r: perLang.values.fold(0, (a, s) => a + (s.byRarity[r] ?? 0)),
      };
}

DayKey weekStartOf(DayKey day) => day.addDays(-(day.date.weekday - DateTime.monday));

final hubStatsProvider = FutureProvider<HubStats>((ref) async {
  ref.watch(activityRevisionProvider);
  final today = ref.watch(todayProvider);
  final settings = await ref.watch(settingsProvider.future);
  final practice = ref.watch(practiceRepositoryProvider);
  final langs = WordLang.values.where(settings.languages.contains).toList();
  final pools = {for (final l in langs) l: await ref.watch(poolsProvider(l).future)};
  final collections = {for (final l in langs) l: await ref.watch(collectionProvider(l).future)};

  // Weekly bar.
  final start = weekStartOf(today);
  final firstByDay = <DayKey, Sitting>{};
  for (final a in await practice.since(start)) {
    if (settings.languages.contains(a.lang)) firstByDay.putIfAbsent(a.day, () => a);
  }
  final week = [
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
  ];

  // Streaks over all practised days.
  final days = {for (final s in await practice.since(DayKey(DateTime(2000)))) s.day}.toList()..sort();
  var best = 0, run = 0;
  DayKey? prev;
  for (final d in days) {
    run = (prev != null && d.daysSince(prev) == 1) ? run + 1 : 1;
    if (run > best) best = run;
    prev = d;
  }
  final active = days.toSet();
  var current = 0;
  var cursor = active.contains(today) ? today : today.addDays(-1);
  while (active.contains(cursor)) {
    current++;
    cursor = cursor.addDays(-1);
  }

  // Collection stats.
  final perLang = {
    for (final l in langs)
      l: () {
        final items = collections[l]!.values;
        final byRarity = {for (final r in Rarity.values) r: 0};
        for (final c in items) {
          final r = pools[l]!.lookup(c.word)?.rarity;
          if (r != null) byRarity[r] = byRarity[r]! + 1;
        }
        return LangStats(
          lang: l,
          met: items.length,
          saved: items.where((c) => c.status == WordStatus.saved).length,
          known: items.where((c) => c.status == WordStatus.known).length,
          byRarity: byRarity,
        );
      }(),
  };

  final weekWords = [
    for (var i = 0; i <= today.daysSince(start); i++)
      for (final l in langs)
        () {
          final entry = pools[l]!.dailyFor(start.addDays(i));
          return WeekWord(day: start.addDays(i), entry: entry, status: collections[l]![entry.word]?.status);
        }(),
  ];

  return HubStats(week: week, currentStreak: current, bestStreak: best, perLang: perLang, weekWords: weekWords);
});
