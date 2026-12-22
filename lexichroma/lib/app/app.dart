import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/reminders/reminders.dart';
import '../features/settings/application/settings.dart';
import '../features/widget/widget_data.dart';
import '../features/widget/widget_sync.dart';
import '../features/words/data/word_pools.dart';
import '../features/words/domain/word_entry.dart';
import 'providers.dart';
import 'router.dart';
import 'theme.dart';

class LexichromaApp extends ConsumerStatefulWidget {
  const LexichromaApp({super.key});

  @override
  ConsumerState<LexichromaApp> createState() => _LexichromaAppState();
}

class _LexichromaAppState extends ConsumerState<LexichromaApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The word changes at local midnight even if the app stayed open.
    if (state == AppLifecycleState.resumed) ref.read(todayProvider.notifier).refresh();
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(routerProvider);
    ref.listen(platformSyncProvider, (_, _) {}); // keep widget + reminders in sync
    return MaterialApp.router(
      title: 'Lexichroma',
      debugShowCheckedModeBanner: false,
      theme: lexiTheme(Brightness.light),
      darkTheme: lexiTheme(Brightness.dark),
      themeMode: ThemeMode.system,
      routerConfig: router,
      supportedLocales: const [Locale('en'), Locale('fr')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
    );
  }
}

/// Re-publishes platform data (home-screen widget, scheduled reminders)
/// whenever settings, the day or the word pools change.
final platformSyncProvider = FutureProvider<void>((ref) async {
  final settings = await ref.watch(settingsProvider.future);
  ref.watch(todayProvider);
  if (!settings.onboarded) return;
  final pools = <WordLang, WordPools>{
    for (final l in settings.languages) l: await ref.watch(poolsProvider(l).future),
  };
  final fr = WidgetsBinding.instance.platformDispatcher.locale.languageCode == 'fr';
  try {
    await HomeWidgetSync.publish(upcomingWidgetWords(languages: settings.languages, pools: pools));
  } catch (e) {
    debugPrint('Widget sync failed: $e');
  }
  try {
    await rescheduleReminders(
        settings: settings, pools: pools, fr: fr, spreadMinutes: await reminderSpread(ref.read(localDbProvider)));
  } catch (e) {
    debugPrint('Reminder scheduling failed: $e');
  }
});
