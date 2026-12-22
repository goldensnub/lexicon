import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/l10n.dart';
import '../../../app/providers.dart';
import '../../../app/theme.dart';
import '../../settings/application/settings.dart';
import '../domain/word_entry.dart';

/// Followed language tracks, English before French.
List<WordLang> followedLangs(WidgetRef ref) {
  final langs = ref.watch(settingsProvider).value?.languages ?? {WordLang.en};
  return WordLang.values.where(langs.contains).toList();
}

/// The language track shown on Today / Chroma: the user's pick if still
/// followed, else the first followed one.
WordLang activeLang(WidgetRef ref) {
  final followed = followedLangs(ref);
  final picked = ref.watch(activeLangProvider);
  return picked != null && followed.contains(picked) ? picked : followed.first;
}

/// EN | FR pill toggle. Renders nothing when only one track is followed.
class LangToggle extends ConsumerWidget {
  const LangToggle({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final followed = followedLangs(ref);
    if (followed.length < 2) return const SizedBox.shrink();
    final p = Palette.of(context);
    final l = L10n.of(context);
    final active = activeLang(ref);
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: p.paperDeep, borderRadius: BorderRadius.circular(22)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final lang in followed)
            Semantics(
              selected: lang == active,
              button: true,
              label: l.langName(lang),
              child: ExcludeSemantics(
                child: TextButton(
                  onPressed: () => ref.read(activeLangProvider.notifier).select(lang),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(48, 38),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    backgroundColor: lang == active ? p.ink : Colors.transparent,
                    foregroundColor: lang == active ? p.paper : p.inkSoft,
                    shape: const StadiumBorder(),
                    textStyle: LexiText.ui(p.ink, size: 13, weight: FontWeight.w600),
                  ),
                  child: Text(l.langShort(lang)),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
