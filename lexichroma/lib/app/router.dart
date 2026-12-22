import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/collection/presentation/chroma_screen.dart';
import '../features/collection/presentation/word_detail_screen.dart';
import '../features/easel/presentation/easel_tab_bar.dart';
import '../features/easel/presentation/arrival_view.dart';
import '../core/day_key.dart';
import '../features/painting/presentation/gallery_screen.dart';
import '../features/painting/presentation/painting_screen.dart';
import '../features/onboarding/onboarding_screen.dart';
import '../features/practice/presentation/quiz_screen.dart';
import '../features/practice/presentation/sitting_screen.dart';
import '../features/settings/application/settings.dart';
import '../features/settings/presentation/settings_screen.dart';
import '../features/words/domain/word_entry.dart';
import '../features/words/presentation/today_screen.dart';
import 'theme.dart';

/// Routes:
///   /loading               blank paper while settings load
///   /onboarding            first launch
///   /atelier, /chroma, /gallery  the tabs (state kept per tab)
///   /painting[?week=YYYY-MM-DD]  a week's painting (default: this week)
///   /today                 today's words, pushed from the Atelier
///   /settings              pushed from the Atelier or Today
///   /word/:lang/:word      a word from the collection or a synonym
///   /sitting/:lang/:word   the daily sitting on a word (paints the day)
///   /quiz?week=YYYY-MM-DD  a week's quiz (signs its painting)
final routerProvider = Provider<GoRouter>((ref) {
  final refresh = ValueNotifier(0);
  ref.listen(settingsProvider, (_, _) => refresh.value++);
  ref.onDispose(refresh.dispose);

  return GoRouter(
    initialLocation: '/loading',
    refreshListenable: refresh,
    redirect: (context, state) {
      // Widget taps arrive as lexichroma://today, lexichroma://atelier or lexichroma://word/en/aureate.
      final uri = state.uri;
      if (uri.scheme == 'lexichroma') return '/${uri.host}${uri.path}';
      final settings = ref.read(settingsProvider);
      final loc = state.matchedLocation;
      if (!settings.hasValue) return loc == '/loading' ? null : '/loading';
      final onboarded = settings.requireValue.onboarded;
      if (!onboarded) return loc == '/onboarding' ? null : '/onboarding';
      if (loc == '/onboarding' || loc == '/loading') return '/atelier';
      return null;
    },
    routes: [
      GoRoute(path: '/loading', builder: (context, state) => const _Blank()),
      GoRoute(path: '/onboarding', builder: (context, state) => const OnboardingScreen()),
      GoRoute(path: '/today', builder: (context, state) => const TodayScreen()),
      GoRoute(path: '/settings', builder: (context, state) => const SettingsScreen()),
      GoRoute(
        path: '/painting',
        builder: (context, state) {
          final week = state.uri.queryParameters['week'];
          return PaintingScreen(week: week == null ? null : DayKey.parse(week));
        },
      ),
      GoRoute(
        path: '/sitting/:lang/:word',
        builder: (context, state) => SittingScreen(
          lang: WordLang.parse(state.pathParameters['lang']!),
          word: state.pathParameters['word']!,
        ),
      ),
      GoRoute(
        path: '/quiz',
        builder: (context, state) => QuizScreen(week: DayKey.parse(state.uri.queryParameters['week']!)),
      ),
      GoRoute(
        path: '/word/:lang/:word',
        builder: (context, state) => WordDetailScreen(
          lang: WordLang.parse(state.pathParameters['lang']!),
          word: state.pathParameters['word']!,
        ),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => _TabShell(shell: shell),
        branches: [
          StatefulShellBranch(routes: [GoRoute(path: '/atelier', builder: (context, state) => const EaselScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/chroma', builder: (context, state) => const ChromaScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/gallery', builder: (context, state) => const GalleryScreen())]),
        ],
      ),
    ],
  );
});

/// The tabs. The Easel home paints its own tab bar into its scene; the other
/// tabs get the same painted bar on a sheet of paper.
class _TabShell extends StatelessWidget {
  const _TabShell({required this.shell});
  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    void select(int i) => shell.goBranch(i, initialLocation: i == shell.currentIndex);
    return Scaffold(
      body: shell,
      bottomNavigationBar: shell.currentIndex == 0
          ? null
          : ColoredBox(
              color: p.paper,
              child: SafeArea(
                top: false,
                minimum: const EdgeInsets.only(bottom: 18),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 4, 24, 0),
                  child: SizedBox(
                    height: EaselTabBar.height,
                    child: EaselTabBar(index: shell.currentIndex, onSelect: select),
                  ),
                ),
              ),
            ),
    );
  }
}

class _Blank extends StatelessWidget {
  const _Blank();

  @override
  Widget build(BuildContext context) => const Scaffold(body: SizedBox.expand());
}
