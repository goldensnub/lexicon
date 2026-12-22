import 'exercises.dart';
import 'store.dart';
import 'words.dart';

/// Daily exercises, generated at most once per word: stored first, model
/// second. Concurrent requests for the same word share one generation.
class DailyExercisesSource {
  DailyExercisesSource(this.service, this.store);
  final ExerciseService service;
  final ExerciseStore store;
  final _inFlight = <String, Future<Map<String, dynamic>>>{};

  Future<Map<String, dynamic>> get(Word w) {
    final key = '${w.lang}:${w.word}';
    return _inFlight[key] ??= () async {
      try {
        final stored = await store.get(w.lang, w.word);
        if (stored != null) return stored;
        final fresh = (await service.daily(w)).toJson();
        await store.put(w.lang, w.word, fresh);
        return fresh;
      } finally {
        _inFlight.remove(key);
      }
    }();
  }

  /// Already stored, or null (never calls the model).
  Future<Map<String, dynamic>?> peek(Word w) => store.get(w.lang, w.word);

  /// The nightly job: makes sure the daily words of the next [days] days
  /// (from [from], UTC) are ready, so no user waits and no morning spike hits
  /// the quota. Two days ahead covers every time zone. Returns what it did.
  Future<List<String>> pregenerate(Map<String, WordBank> banks, DateTime from, {int days = 2}) async {
    final log = <String>[];
    for (var i = 0; i <= days; i++) {
      final day = from.add(Duration(days: i));
      for (final MapEntry(key: lang, value: bank) in banks.entries) {
        final w = bank.dailyFor(day);
        try {
          final had = await peek(w) != null;
          if (!had) await get(w);
          log.add('${day.toIso8601String().substring(0, 10)} $lang ${w.word}: ${had ? 'ready' : 'generated'}');
        } catch (e) {
          log.add('${day.toIso8601String().substring(0, 10)} $lang ${w.word}: FAILED $e'); // the next run retries
        }
      }
    }
    return log;
  }
}
