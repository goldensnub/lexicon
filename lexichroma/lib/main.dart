import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'app/app.dart';
import 'app/providers.dart';
import 'core/local_db.dart';
import 'features/reminders/reminders.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('en');
  await initializeDateFormatting('fr');
  final db = await LocalDb.open();
  try {
    await Reminders.init();
  } catch (e) {
    debugPrint('Reminders unavailable: $e'); // never block startup on notifications
  }
  runApp(ProviderScope(
    overrides: [localDbProvider.overrideWithValue(db)],
    child: const LexichromaApp(),
  ));
}
