import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:lexichroma/app/providers.dart';
import 'package:lexichroma/core/local_db.dart';
import 'package:lexichroma/features/atelier/application/hub_stats.dart';
import 'package:lexichroma/features/collection/application/collection_controller.dart';
import 'package:lexichroma/features/settings/application/settings.dart';
import 'package:lexichroma/features/words/application/today_controller.dart';
import 'package:lexichroma/features/collection/data/collection_repository.dart';
import 'package:lexichroma/features/practice/application/practice_providers.dart';
import 'package:lexichroma/features/practice/data/practice_repository.dart';
import 'package:lexichroma/features/words/domain/word_entry.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Hub stats must load on a fresh install and reflect a saved word.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  test("today's words load when nothing else has loaded the collection yet", () async {
    await deleteDatabase(p.join(await getDatabasesPath(), 'itest_cold.db'));
    final db = await LocalDb.open(name: 'itest_cold.db');
    final container = ProviderContainer(overrides: [localDbProvider.overrideWithValue(db)]);
    addTearDown(container.dispose);
    container.listen(todayWordsProvider(WordLang.en), (_, _) {});
    final today = await container.read(todayWordsProvider(WordLang.en).future).timeout(const Duration(seconds: 15));
    expect(today.daily.word, isNotEmpty);
    // The Today screen then watches the collection too.
    container.listen(collectionProvider(WordLang.en), (_, _) {});
    final collection = await container.read(collectionProvider(WordLang.en).future).timeout(const Duration(seconds: 15));
    expect(collection.containsKey(today.daily.word), isTrue);
  });

  test('hub stats load and count a painted day', () async {
    await deleteDatabase(p.join(await getDatabasesPath(), 'itest_hub.db'));
    final db = await LocalDb.open(name: 'itest_hub.db');
    final container = ProviderContainer(overrides: [localDbProvider.overrideWithValue(db)]);
    addTearDown(container.dispose);
    // Keep the providers alive like the hub screen does.
    container.listen(hubStatsProvider, (_, _) {});
    container.listen(todayWordsProvider(WordLang.en), (_, _) {});

    await container.read(settingsProvider.future);
    final before = await container.read(hubStatsProvider.future).timeout(const Duration(seconds: 15));
    expect(before.paintedThisWeek, 0);

    final today = await container.read(todayWordsProvider(WordLang.en).future).timeout(const Duration(seconds: 15));
    // Saving no longer paints…
    await container.read(collectionProvider(WordLang.en).notifier).toggleSaved(today.daily, WordOrigin.daily);
    expect((await container.read(hubStatsProvider.future)).paintedThisWeek, 0);
    // …a finished sitting does.
    await container.read(practiceRepositoryProvider).completeSitting(Sitting(
          day: container.read(todayProvider),
          lang: WordLang.en,
          word: today.daily.word,
          theme: 'a late train',
          sentence: 'A test sentence using ${today.daily.word}.',
        ));
    container.invalidate(activityRevisionProvider);
    final after = await container.read(hubStatsProvider.future).timeout(const Duration(seconds: 15));
    expect(after.paintedThisWeek, 1);
    expect(after.currentStreak, 1);
  });
}
