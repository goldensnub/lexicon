import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:lexichroma/app/app.dart';
import 'package:lexichroma/app/providers.dart';
import 'package:lexichroma/core/local_db.dart';
import 'package:lexichroma/features/atelier/application/hub_stats.dart';
import 'package:lexichroma/features/practice/application/practice_providers.dart';
import 'package:lexichroma/features/practice/data/practice_repository.dart';
import 'package:lexichroma/features/painting/application/painting_providers.dart';
import 'package:lexichroma/features/painting/presentation/painting_canvas.dart';
import 'package:lexichroma/features/painting/presentation/painting_screen.dart';
import 'package:lexichroma/features/words/domain/word_entry.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'navigation_test.dart' show pumpUntil;

/// Sunday of a week painted every day but Saturday: the hub shows the
/// painting, Sunday's layer brushes in and is remembered, the painting screen
/// opens. Set HOLD_SECONDS to keep frames on screen for screenshots.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const hold = int.fromEnvironment('HOLD_SECONDS');

  testWidgets('weekly painting reveals painted days', (tester) async {
    await deleteDatabase(p.join(await getDatabasesPath(), 'itest_paint.db'));
    final db = await LocalDb.open(name: 'itest_paint.db');
    await db.setSetting('onboarded', 'true');
    await db.setSetting('languages', 'en');
    await tester.pumpWidget(ProviderScope(
      overrides: [localDbProvider.overrideWithValue(db)],
      child: const LexichromaApp(),
    ));
    await pumpUntil(tester, find.byType(PaintingCanvas));
    final container = ProviderScope.containerOf(tester.element(find.byType(PaintingCanvas)));

    // Travel to Sunday and paint Mon–Fri (already watched) plus Sunday (new).
    final today = container.read(todayProvider.notifier);
    today.shiftDays(DateTime.sunday - container.read(todayProvider).date.weekday);
    final start = weekStartOf(container.read(todayProvider));
    final repo = container.read(practiceRepositoryProvider);
    for (final i in [0, 1, 2, 3, 4, 6]) {
      await repo.completeSitting(Sitting(
          day: start.addDays(i), lang: WordLang.en, word: 'test$i', theme: 't', sentence: 'A sentence with test$i.'));
    }
    await db.setSetting('painting_revealed', '$start|0,1,2,3,4');
    container.invalidate(revealedDaysProvider);
    container.invalidate(activityRevisionProvider);

    await pumpUntil(tester, find.text('6 OF 7 LAYERS'));
    debugPrint('STEP sunday brushing in');
    for (var i = 0; i < 10 + hold; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(container.read(revealedDaysProvider).value, containsAll([0, 1, 2, 3, 4, 6]));

    await tester.tap(find.byType(PaintingCanvas));
    await pumpUntil(tester, find.byType(PaintingScreen));
    await pumpUntil(tester, find.text('Replay the week'));
    debugPrint('STEP painting screen');
    for (var i = 0; i < hold; i++) {
      await tester.pump(const Duration(seconds: 1));
    }

    // Gallery: this week on the easel…
    await tester.pageBack();
    await pumpUntil(tester, find.text('Gallery'));
    await tester.tap(find.text('Gallery'));
    await pumpUntil(tester, find.text('ON THE EASEL'));
    debugPrint('STEP gallery current');
    for (var i = 0; i < hold; i++) {
      await tester.pump(const Duration(seconds: 1));
    }

    // …and a week later it hangs on the wall at 6/7, next to a fresh easel.
    today.shiftDays(1);
    await pumpUntil(tester, find.text('6/7'));
    expect(find.text('0 OF 7 LAYERS'), findsOneWidget);
    debugPrint('STEP gallery next week');
    for (var i = 0; i < hold; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    await tester.scrollUntilVisible(find.text('6/7'), 200, scrollable: find.byType(Scrollable).last);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('6/7'));
    await pumpUntil(tester, find.text('Replay the week'));
    expect(find.text('6 OF 7 LAYERS'), findsOneWidget);
    today.resetOffset();
  }, timeout: const Timeout(Duration(minutes: 3)));
}
