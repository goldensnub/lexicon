import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../atelier/application/hub_stats.dart';
import '../../words/domain/word_entry.dart';
import '../data/exercise_api.dart';
import '../data/practice_repository.dart';
import '../domain/exercises.dart';

/// The live AI server once deployed (`--dart-define=LEXI_AI_URL=https://…`),
/// else the offline stand-in.
const _aiUrl = String.fromEnvironment('LEXI_AI_URL');

final exerciseApiProvider = Provider<ExerciseApi>(
  (ref) => _aiUrl.isEmpty ? LocalExerciseApi((l) => ref.read(poolsProvider(l).future)) : HttpExerciseApi(_aiUrl),
);

final practiceRepositoryProvider = Provider((ref) => PracticeRepository(ref.watch(localDbProvider)));

/// The day's exercises for a word, fetched once per app session.
final dailyExercisesProvider =
    FutureProvider.family<DailyExercises, WordEntry>((ref, word) => ref.watch(exerciseApiProvider).daily(word));

/// Words practised today, per language ("lang:word").
final todaySittingsProvider = FutureProvider<Set<String>>((ref) async {
  ref.watch(activityRevisionProvider);
  final today = ref.watch(todayProvider);
  final rows = await ref.watch(practiceRepositoryProvider).since(today);
  return {for (final s in rows) if (s.day == today) '${s.lang.name}:${s.word}'};
});

bool practisedToday(Set<String>? sittings, WordEntry w) => sittings?.contains('${w.lang.name}:${w.word}') ?? false;

/// Records a finished sitting: it paints today (hub, gallery and streaks
/// recompute through [activityRevisionProvider]).
Future<void> completeSitting(WidgetRef ref, WordEntry word, {required String theme, required String sentence}) async {
  await ref.read(practiceRepositoryProvider).completeSitting(Sitting(
        day: ref.read(todayProvider),
        lang: word.lang,
        word: word.word,
        theme: theme,
        sentence: sentence.trim(),
      ));
  ref.invalidate(activityRevisionProvider);
}
