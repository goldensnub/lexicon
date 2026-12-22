import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:lexichroma/app/app.dart';
import 'package:lexichroma/app/providers.dart';
import 'package:lexichroma/app/router.dart';
import 'package:lexichroma/core/local_db.dart';
import 'package:lexichroma/features/atelier/presentation/atelier_screen.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'navigation_test.dart' show pumpUntil;

/// A home-screen widget tap opens /today with `go` (Today becomes the only
/// page, nothing to pop back to). It must load like the pushed version.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Today loads as the root page (widget tap)', (tester) async {
    await deleteDatabase(p.join(await getDatabasesPath(), 'itest_root.db'));
    final db = await LocalDb.open(name: 'itest_root.db');
    await db.setSetting('onboarded', 'true');
    await db.setSetting('languages', 'en');
    await tester.pumpWidget(ProviderScope(
      overrides: [localDbProvider.overrideWithValue(db)],
      child: const LexichromaApp(),
    ));
    await pumpUntil(tester, find.byType(AtelierScreen));
    debugPrint('STEP atelier shown');

    ProviderScope.containerOf(tester.element(find.byType(AtelierScreen))).read(routerProvider).go('/today');
    debugPrint('STEP go(/today) called');
    await tester.pump(const Duration(milliseconds: 500));
    debugPrint('STEP pumped once');
    await pumpUntil(tester, find.text('I know this one'), timeout: const Duration(seconds: 20));
    debugPrint('STEP today loaded');
  }, timeout: const Timeout(Duration(seconds: 90)));
}
