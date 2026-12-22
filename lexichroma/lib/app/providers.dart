import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/day_key.dart';
import '../core/local_db.dart';
import '../features/collection/data/collection_repository.dart';
import '../features/words/data/word_pools.dart';
import '../features/words/domain/word_entry.dart';

/// Opened in main() and injected with an override.
final localDbProvider = Provider<LocalDb>((ref) => throw UnimplementedError('LocalDb not opened'));

final collectionRepositoryProvider = Provider((ref) => CollectionRepository(ref.watch(localDbProvider)));

final poolsProvider = FutureProvider.family<WordPools, WordLang>((ref, lang) => WordPools.load(lang));

/// Today's local date. Refreshed when the app resumes so the word changes at
/// local midnight even if the app stayed open (the old app never re-checked).
class TodayNotifier extends Notifier<DayKey> {
  /// Debug-only time travel (Settings → Developer); always 0 in release.
  int debugOffsetDays = 0;

  DayKey _now() => DayKey.today().addDays(debugOffsetDays);

  @override
  DayKey build() => _now();

  void refresh() {
    final now = _now();
    if (now != state) state = now;
  }

  void shiftDays(int days) {
    debugOffsetDays += days;
    refresh();
  }

  void resetOffset() {
    debugOffsetDays = 0;
    refresh();
  }
}

final todayProvider = NotifierProvider<TodayNotifier, DayKey>(TodayNotifier.new);

/// The language track currently shown on Today / Chroma.
class ActiveLangNotifier extends Notifier<WordLang?> {
  @override
  WordLang? build() => null; // null = first followed language

  void select(WordLang lang) => state = lang;
}

final activeLangProvider = NotifierProvider<ActiveLangNotifier, WordLang?>(ActiveLangNotifier.new);
