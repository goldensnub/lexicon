import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:lexichroma/app/app.dart';
import 'package:lexichroma/app/providers.dart';
import 'package:lexichroma/app/router.dart';
import 'package:lexichroma/core/local_db.dart';
import 'package:lexichroma/features/atelier/application/hub_stats.dart';
import 'package:lexichroma/features/atelier/presentation/atelier_screen.dart';
import 'package:lexichroma/features/painting/application/gallery.dart';
import 'package:lexichroma/features/practice/application/practice_providers.dart';
import 'package:lexichroma/features/practice/data/practice_repository.dart';
import 'package:lexichroma/features/practice/domain/quiz.dart';
import 'package:lexichroma/features/practice/presentation/choice_card.dart';
import 'package:lexichroma/features/words/domain/word_entry.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'navigation_test.dart' show pumpUntil;

/// The daily sitting through the real screens (offline stand-in API), then
/// Sunday's quiz up to the reveal. HOLD_SECONDS keeps frames up for screenshots.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const hold = int.fromEnvironment('HOLD_SECONDS');

  Future<void> pause(WidgetTester tester, String step) async {
    debugPrint('STEP $step');
    for (var i = 0; i < hold; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
  }

  Future<void> tapVisible(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(f);
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('a sitting paints today; the quiz signs the week', (tester) async {
    await deleteDatabase(p.join(await getDatabasesPath(), 'itest_practice.db'));
    final db = await LocalDb.open(name: 'itest_practice.db');
    await db.setSetting('onboarded', 'true');
    await db.setSetting('languages', 'en');
    await tester.pumpWidget(ProviderScope(
      overrides: [localDbProvider.overrideWithValue(db)],
      child: const LexichromaApp(),
    ));
    await pumpUntil(tester, find.byType(AtelierScreen));
    final container = ProviderScope.containerOf(tester.element(find.byType(AtelierScreen)));

    // Today → Practise.
    container.read(routerProvider).push('/today');
    await pumpUntil(tester, find.text('Practise · paint today'));
    await pause(tester, 'today');
    await tester.tap(find.text('Practise · paint today'));
    await pumpUntil(tester, find.textContaining('misuses'));
    await pause(tester, 'step 1');

    final word = (await container.read(poolsProvider(WordLang.en).future)).dailyFor(container.read(todayProvider));
    final ex = await container.read(dailyExercisesProvider(word).future);

    // Step 1: a wrong pick first, then the misuse.
    final cards = find.byType(ChoiceCard);
    await tapVisible(tester, cards.at((ex.misuse.answer + 1) % ex.misuse.sentences.length));
    expect(find.text('That one uses it correctly. Look again.'), findsOneWidget);
    await tapVisible(tester, cards.at(ex.misuse.answer));
    await pause(tester, 'step 1 solved');
    await tapVisible(tester, find.text('Continue'));

    // Step 2: the impostor.
    await pumpUntil(tester, find.textContaining('doesn’t belong'));
    await tapVisible(tester, find.byType(ChoiceCard).at(ex.oddOneOut.answer));
    await pause(tester, 'step 2 solved');
    await tapVisible(tester, find.text('Continue'));

    // Step 3: a sentence without the word fails, then a real one passes.
    await pumpUntil(tester, find.byType(TextField));
    await tester.enterText(find.byType(TextField), 'The night bus was quiet and warm.');
    await tapVisible(tester, find.text('Check'));
    await pumpUntil(tester, find.text('Uses the word'));
    await pause(tester, 'step 3 failed');
    await tester.enterText(
        find.byType(TextField), 'On the crowded night bus, she whispered “${word.word}” as if it were a password.');
    await tapVisible(tester, find.text('Check'));
    await pumpUntil(tester, find.text('Today is painted'));
    await pause(tester, 'done');
    expect((await container.read(hubStatsProvider.future)).week.firstWhere((d) => d.isToday).painted, isTrue);

    // Sunday: six more sittings this week, then the quiz.
    final today = container.read(todayProvider.notifier);
    today.shiftDays(DateTime.sunday - container.read(todayProvider).date.weekday);
    final sunday = container.read(todayProvider);
    final start = weekStartOf(sunday);
    final pools = await container.read(poolsProvider(WordLang.en).future);
    final repo = container.read(practiceRepositoryProvider);
    for (var i = 0; i < 7; i++) {
      final w = pools.dailyFor(start.addDays(i));
      await repo.completeSitting(Sitting(
          day: start.addDays(i), lang: WordLang.en, word: w.word, theme: 't',
          sentence: 'At the market I heard someone say ${w.word} twice before noon.'));
    }
    container.invalidate(activityRevisionProvider);
    container.read(routerProvider).go('/atelier');
    await pumpUntil(tester, find.text('Sign the painting'));
    await pause(tester, 'hub sunday');

    await tapVisible(tester, find.text('Sign the painting').first);
    await pumpUntil(tester, find.text('Begin'));
    await pause(tester, 'quiz intro');

    // Rebuild the same quiz the screen built (seed 0) to know the answers.
    final week = (await container.read(galleryProvider.future)).firstWhere((w) => w.weekStart == start);
    final seen = <String>{};
    final words = [
      for (final s in week.sittings)
        if (seen.add(s.word)) QuizWord(pools.lookup(s.word)!, s.sentence),
    ];
    final quiz = buildQuiz(words);
    await tapVisible(tester, find.text('Begin'));

    for (final round in quiz.rounds) {
      if (round == QuizRoundKind.match) {
        await pumpUntil(tester, find.text('Pair each word with its definition.'));
        for (var i = 0; i < quiz.match.words.length; i++) {
          await tapVisible(tester, find.widgetWithText(ChoiceChip, quiz.match.words[i]));
          await tapVisible(tester, find.widgetWithText(ChoiceCard, quiz.match.definitions[quiz.match.pairs[i]]));
        }
        await pause(tester, 'match done');
        await tapVisible(tester, find.text('Continue'));
        continue;
      }
      final questions = round == QuizRoundKind.quote ? quiz.quotes : quiz.yours;
      for (final q in questions) {
        await pumpUntil(tester, find.text('Which word is missing?'));
        await tapVisible(tester, find.widgetWithText(ChoiceCard, q.options[q.answer]));
        await tapVisible(tester, find.text('Continue'));
      }
    }

    await pumpUntil(tester, find.byType(TextField));
    await pause(tester, 'caption');
    await tester.enterText(find.byType(TextField), 'A quiet ${words.first.entry.word} light over the whole scene.');
    await tapVisible(tester, find.text('Sign the painting'));
    await pumpUntil(tester, find.text('SIGNED. HERE IS WHO PAINTED IT.'));
    await pause(tester, 'reveal');
    expect((await container.read(galleryProvider.future)).firstWhere((w) => w.weekStart == start).signed, isTrue);
    today.resetOffset();
  }, timeout: const Timeout(Duration(minutes: 4)));
}
