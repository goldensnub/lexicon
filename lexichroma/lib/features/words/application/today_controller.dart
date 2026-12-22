import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../collection/application/collection_controller.dart';
import '../../collection/data/collection_repository.dart';
import '../../settings/application/settings.dart';
import '../domain/word_entry.dart';

class TodayState {
  const TodayState({required this.daily, required this.bonuses});

  /// The shared word of the day for this language.
  final WordEntry daily;

  /// Personal bonus words handed out today, oldest first.
  final List<WordEntry> bonuses;
}

/// Today's words for one language track.
///
/// "I know this one" marks a word known and hands out a personal bonus from
/// the bonus pool (never from the calendar, so no future shared day is used
/// up). Bonuses are stored per day, so they're stable across app restarts.
class TodayController extends AsyncNotifier<TodayState> {
  TodayController(this.lang);
  final WordLang lang;

  @override
  Future<TodayState> build() async {
    final day = ref.watch(todayProvider);
    final pools = await ref.watch(poolsProvider(lang).future);
    final repo = ref.read(collectionRepositoryProvider);
    final daily = pools.dailyFor(day);
    await ref.read(collectionProvider(lang).notifier).markSeen(daily, WordOrigin.daily);
    final bonuses = [
      for (final w in await repo.bonusWords(lang, day)) ?pools.lookup(w),
    ];
    return TodayState(daily: daily, bonuses: bonuses);
  }

  /// Marks [entry] known and, if it was the newest word on screen, deals the next bonus.
  Future<void> iKnowThis(WordEntry entry, WordOrigin origin) async {
    final collection = ref.read(collectionProvider(lang).notifier);
    final wasKnown = (await ref.read(collectionProvider(lang).future))[entry.word]?.status == WordStatus.known;
    await collection.toggleKnown(entry, origin);
    final s = await future;
    final newest = s.bonuses.isEmpty ? s.daily : s.bonuses.last;
    if (!wasKnown && entry.word == newest.word) await _dealBonus(s);
  }

  Future<void> _dealBonus(TodayState s) async {
    final pools = await ref.read(poolsProvider(lang).future);
    final repo = ref.read(collectionRepositoryProvider);
    final day = ref.read(todayProvider);
    final tier = (await ref.read(settingsProvider.future)).tiers[lang] ?? 2;
    final exclude = {
      ...(await ref.read(collectionProvider(lang).future)).keys,
      ...await repo.allBonusWords(lang),
    };
    final next = pools.nextBonus(tier, exclude);
    if (next == null) return; // bonus pool exhausted: nothing more to deal
    await repo.assignBonus(lang, day, next.word, s.bonuses.length);
    await repo.markSeen(lang, next.word, WordOrigin.bonus, day);
    ref.invalidate(collectionProvider(lang));
    state = AsyncData(TodayState(daily: s.daily, bonuses: [...s.bonuses, next]));
  }
}

final todayWordsProvider =
    AsyncNotifierProvider.family<TodayController, TodayState, WordLang>(TodayController.new);
