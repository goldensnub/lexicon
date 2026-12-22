import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../app/l10n.dart';
import '../../app/providers.dart';
import '../../app/theme.dart';
import '../reminders/reminders.dart';
import '../settings/application/settings.dart';
import '../words/domain/word_entry.dart';

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  Set<WordLang>? _langs;
  bool _reminder = false;
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final t = L10n.of(context);
    // Default to the device language's track.
    final langs = _langs ??= {t.fr ? WordLang.fr : WordLang.en};

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(28, 48, 28, 32),
          children: [
            Text.rich(
              TextSpan(children: [
                const TextSpan(text: 'Lexi'),
                TextSpan(text: 'chroma', style: TextStyle(fontStyle: FontStyle.italic, color: p.ultramarine)),
              ]),
              style: GoogleFonts.cormorantGaramond(fontSize: 64, fontWeight: FontWeight.w500, height: 1, color: p.ink),
            ),
            const SizedBox(height: 8),
            Text('/lɛk.si.ˈkʁo.ma/', style: LexiText.ipa(p.inkSoft)),
            const SizedBox(height: 36),
            Text(t.onboardingTitle, style: LexiText.title(p.ink, size: 34)),
            const SizedBox(height: 8),
            Text(t.onboardingBody, style: LexiText.definition(p.inkSoft)),
            const SizedBox(height: 32),
            Text(t.languagesFollowed.toUpperCase(), style: LexiText.label(p.muted)),
            const SizedBox(height: 12),
            Row(children: [
              for (final lang in WordLang.values) ...[
                Expanded(
                  child: _LangCard(
                    lang: lang,
                    selected: langs.contains(lang),
                    onTap: () => setState(() {
                      final next = {...langs};
                      next.contains(lang) ? next.remove(lang) : next.add(lang);
                      if (next.isNotEmpty) _langs = next; // at least one track
                    }),
                  ),
                ),
                if (lang != WordLang.values.last) const SizedBox(width: 12),
              ],
            ]),
            const SizedBox(height: 8),
            Text(t.languagesHint, style: LexiText.ui(p.muted, size: 13)),
            const SizedBox(height: 24),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(t.dailyReminder, style: LexiText.ui(p.ink, size: 16)),
              value: _reminder,
              onChanged: (on) => setState(() => _reminder = on),
            ),
            const SizedBox(height: 28),
            FilledButton(
              onPressed: _busy ? null : () => _start(langs),
              child: Text(t.start),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _start(Set<WordLang> langs) async {
    setState(() => _busy = true);
    final allowed = _reminder && await Reminders.requestPermission();
    await ref.read(settingsProvider.notifier).edit(
          (s) => s.copyWith(onboarded: true, languages: langs, reminderOn: allowed),
        );
    if (mounted) context.go('/atelier');
  }
}

class _LangCard extends ConsumerWidget {
  const _LangCard({required this.lang, required this.selected, required this.onTap});
  final WordLang lang;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Palette.of(context);
    final t = L10n.of(context);
    // A taste of the track: its actual word of the day.
    final sample = ref.watch(poolsProvider(lang)).value?.dailyFor(ref.watch(todayProvider)).word ?? '';
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? p.card : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: selected ? p.ink : p.border, width: selected ? 1.5 : 1),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Text(t.langShort(lang), style: LexiText.label(p.muted)),
                  const Spacer(),
                  Icon(selected ? Icons.check_circle : Icons.circle_outlined,
                      size: 20, color: selected ? p.ink : p.border),
                ]),
                const SizedBox(height: 12),
                Text(t.langName(lang), style: LexiText.ui(p.ink, size: 16, weight: FontWeight.w600)),
                const SizedBox(height: 4),
                Text(sample, style: LexiText.quote(p.ultramarine, size: 20)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
