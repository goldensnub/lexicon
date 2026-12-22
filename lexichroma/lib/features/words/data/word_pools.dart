import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../../core/day_key.dart';
import '../domain/word_entry.dart';

/// The two curated, non-overlapping pools of one language track:
///
/// * **daily**: a fixed calendar. Everyone following the language gets the
///   same word on the same local date.
/// * **bonus**: personal words by tier, handed out by "I know this one".
///   Never part of the calendar, so a bonus never uses up a future day.
class WordPools {
  WordPools({
    required this.lang,
    required this.calendarStart,
    required this.daily,
    required this.bonusByTier,
  }) : _index = {
          for (final w in daily) w.word: w,
          for (final tier in bonusByTier.values)
            for (final w in tier) w.word: w,
        };

  final WordLang lang;
  final DayKey calendarStart;
  final List<WordEntry> daily;
  final Map<int, List<WordEntry>> bonusByTier;
  final Map<String, WordEntry> _index;

  /// The shared word for [day]. The calendar repeats once exhausted.
  WordEntry dailyFor(DayKey day) {
    final i = day.daysSince(calendarStart) % daily.length;
    return daily[i < 0 ? i + daily.length : i];
  }

  WordEntry? lookup(String word) => _index[word];

  /// First bonus word at [tier] (falling back to neighbouring tiers) that is
  /// not in [exclude].
  WordEntry? nextBonus(int tier, Set<String> exclude) {
    final order = [tier, ...[3, 2, 1].where((t) => t != tier)];
    for (final t in order) {
      for (final w in bonusByTier[t] ?? const <WordEntry>[]) {
        if (!exclude.contains(w.word)) return w;
      }
    }
    return null;
  }

  static Future<WordPools> load(WordLang lang) async {
    final daily = await rootBundle.loadString('assets/words/${lang.name}_daily.json');
    final bonus = await rootBundle.loadString('assets/words/${lang.name}_bonus.json');
    return compute(_parse, (lang, daily, bonus));
  }
}

WordPools _parse((WordLang, String, String) input) {
  final (lang, dailyJson, bonusJson) = input;
  final daily = jsonDecode(dailyJson) as Map<String, dynamic>;
  final bonus = jsonDecode(bonusJson) as Map<String, dynamic>;
  final tiers = bonus['tiers'] as Map<String, dynamic>;
  return WordPools(
    lang: lang,
    calendarStart: DayKey.parse((daily['meta'] as Map)['calendar_start'] as String),
    daily: (daily['words'] as List).cast<Map<String, dynamic>>().map(WordEntry.fromJson).toList(),
    bonusByTier: {
      for (final e in tiers.entries)
        int.parse(e.key.replaceFirst('tier', '')):
            (e.value as List).cast<Map<String, dynamic>>().map(WordEntry.fromJson).toList(),
    },
  );
}
