import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:lexichroma/app/app.dart';
import 'package:lexichroma/app/providers.dart';
import 'package:lexichroma/core/day_key.dart';
import 'package:lexichroma/core/local_db.dart';
import 'package:lexichroma/features/collection/presentation/word_detail_screen.dart';
import 'package:lexichroma/features/words/presentation/today_screen.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Real I/O (database, asset parsing in an isolate) finishes outside the test
/// clock, so wait for widgets instead of relying on pumpAndSettle.
Future<void> pumpUntil(WidgetTester tester, Finder finder, {Duration timeout = const Duration(seconds: 30)}) async {
  final end = DateTime.now().add(timeout);
  while (finder.evaluate().isEmpty) {
    if (DateTime.now().isAfter(end)) {
      final texts = find.byType(Text).evaluate().map((e) {
        final w = e.widget as Text;
        return w.data ?? w.textSpan?.toPlainText() ?? '';
      }).where((s) => s.isNotEmpty);
      fail('Timed out waiting for $finder. On screen: ${texts.join(' | ')}');
    }
    await tester.pump(const Duration(milliseconds: 200));
  }
}

/// Drives the real app on a simulator: onboarding → the Easel → Learn →
/// Today → tap a synonym that exists in the pools → the word page opens.
/// (Needs today's word to have at least one openable synonym.)
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('tapping a known synonym opens its word page', (tester) async {
    // A separate database so the test never touches the user's own data.
    await deleteDatabase(p.join(await getDatabasesPath(), 'itest.db'));
    final db = await LocalDb.open(name: 'itest.db');
    await db.setSetting('easel_arrival', '${DayKey.today()}'); // today's letter already opened
    await tester.pumpWidget(ProviderScope(
      overrides: [localDbProvider.overrideWithValue(db)],
      child: const LexichromaApp(),
    ));

    await pumpUntil(tester, find.text('Start'));
    await tester.tap(find.text('Start'));

    // The Easel: "Learn" opens today's word.
    final learn = find.bySemanticsLabel('Learn');
    await pumpUntil(tester, learn);
    await tester.tap(learn.first);

    final chip = find.byType(ActionChip);
    await pumpUntil(tester, chip);
    await tester.scrollUntilVisible(chip.first, 300, scrollable: find.byType(Scrollable).first);
    await tester.pump(const Duration(milliseconds: 300));
    final label = tester.widget<Text>(find.descendant(of: chip.first, matching: find.byType(Text))).data;
    debugPrint('Tapping synonym chip: $label');
    await tester.tap(chip.first);

    await pumpUntil(tester, find.byType(WordDetailScreen), timeout: const Duration(seconds: 10));
    expect(find.byType(WordDetailScreen), findsOneWidget);
  });

  testWidgets('the daily letter arrives, opens, and leaves the Easel ready', (tester) async {
    await deleteDatabase(p.join(await getDatabasesPath(), 'itest_letter.db'));
    final db = await LocalDb.open(name: 'itest_letter.db');
    await tester.pumpWidget(ProviderScope(
      overrides: [localDbProvider.overrideWithValue(db)],
      child: const LexichromaApp(),
    ));

    await pumpUntil(tester, find.text('Start'));
    await tester.tap(find.text('Start'));

    // Pip flies in and drops the letter; once it rests, "tap to open" shows.
    await pumpUntil(tester, find.text('tap to open'));
    final learn = find.bySemanticsLabel('Learn');
    expect(learn.hitTestable(), findsNothing, reason: 'Learn stays hidden until the letter is opened');
    await tester.tap(find.bySemanticsLabel(RegExp('letter')));

    // The paper settles into the bottom section and the word, Learn and the tabs come in.
    await pumpUntil(tester, learn.hitTestable());
    await tester.pump(const Duration(seconds: 3));
    expect(await db.getSetting('easel_arrival'), '${DayKey.today()}');
    await tester.tap(learn.first);
    await pumpUntil(tester, find.byType(TodayScreen));
  });
}
