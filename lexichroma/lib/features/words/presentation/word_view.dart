import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/l10n.dart';
import '../../../app/providers.dart';
import '../../../app/theme.dart';
import '../../../core/audio.dart';
import '../../collection/data/collection_repository.dart';
import '../domain/word_entry.dart';
import 'wash.dart';

/// A full dictionary entry, laid out like the style tile's word card.
class WordView extends ConsumerWidget {
  const WordView({super.key, required this.entry, this.washHeight = 150});

  final WordEntry entry;
  final double washHeight;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Palette.of(context);
    final l = L10n.of(context);
    final pools = ref.watch(poolsProvider(entry.lang)).value;
    final audio = entry.audio.isEmpty ? null : entry.audio.first;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        WashPanel(
          seed: entry.word,
          pos: entry.primaryPos,
          height: washHeight,
          badge: RarityBadge(rarity: entry.rarity),
        ),
        const SizedBox(height: 16),
        Semantics(
          header: true,
          child: Text(entry.word, style: LexiText.headword(p.ink)),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: Text(
                entry.ipa.map((i) => i.ipa).join('  ·  '),
                style: LexiText.ipa(p.inkSoft),
              ),
            ),
            if (audio != null)
              _RoundIconButton(
                icon: Icons.volume_up_outlined,
                tooltip: l.playPronunciation,
                onPressed: () => ref.read(audioPlayerProvider).play(audio.url),
              ),
          ],
        ),
        for (final meaning in entry.meanings) ...[
          const SizedBox(height: 18),
          Text(
            posName(meaning.pos, entry.lang).toUpperCase(),
            style: LexiText.label(p.posColor(meaning.pos)),
          ),
          for (final (i, sense) in meaning.senses.indexed) _SenseTile(index: i + 1, sense: sense, many: meaning.senses.length > 1),
        ],
        if (entry.allSynonyms.isNotEmpty) ...[
          const SizedBox(height: 18),
          _WordChips(title: l.synonyms, words: entry.allSynonyms.take(10).toList(), lang: entry.lang, isKnown: (w) => pools?.lookup(w) != null),
        ],
        if (entry.antonyms.isNotEmpty) ...[
          const SizedBox(height: 14),
          _WordChips(title: l.antonyms, words: entry.antonyms, lang: entry.lang, isKnown: (w) => pools?.lookup(w) != null),
        ],
        if (entry.etymology != null) ...[
          const SizedBox(height: 18),
          _MarginNote(title: l.etymology, text: entry.etymology!),
        ],
        const SizedBox(height: 18),
        Text(l.sourceCredit, style: LexiText.ui(p.muted, size: 12)),
      ],
    );
  }
}

/// The rarity grade as a small stone chip, e.g. "Lapis · deep cut".
class RarityBadge extends StatelessWidget {
  const RarityBadge({super.key, required this.rarity});
  final Rarity rarity;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final stone = switch (rarity) {
      Rarity.literate => p.viridian,
      Rarity.rare => p.vermilion,
      Rarity.deepCut => p.ultramarine,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: p.card.withValues(alpha: 0.88),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: p.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.hexagon, size: 12, color: stone),
          const SizedBox(width: 6),
          Text(L10n.of(context).rarity(rarity), style: LexiText.ui(p.inkSoft, size: 12, weight: FontWeight.w600)),
        ],
      ),
    );
  }
}

class _SenseTile extends StatelessWidget {
  const _SenseTile({required this.index, required this.sense, required this.many});
  final int index;
  final Sense sense;
  final bool many;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (many)
            SizedBox(
              width: 22,
              child: Text('$index', style: LexiText.definition(p.muted)),
            ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (sense.labels.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        for (final label in sense.labels)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: p.paperDeep,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(label, style: LexiText.quote(p.inkSoft, size: 14)),
                          ),
                      ],
                    ),
                  ),
                Text(sense.gloss, style: LexiText.definition(p.ink)),
                for (final ex in sense.examples)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text.rich(
                      TextSpan(children: [
                        TextSpan(text: '“${ex.text}”', style: LexiText.quote(p.inkSoft)),
                        if (ex.ref != null) TextSpan(text: '  — ${ex.ref}', style: LexiText.ui(p.muted, size: 12)),
                      ]),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _WordChips extends StatelessWidget {
  const _WordChips({required this.title, required this.words, required this.lang, required this.isKnown});
  final String title;
  final List<String> words;
  final WordLang lang;

  /// Whether the word exists in Lexichroma's pools (and so can be opened).
  final bool Function(String) isKnown;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    // Only words Lexichroma can open look like buttons; the rest are plain text,
    // so nothing looks tappable that isn't.
    final openable = words.where(isKnown).toList();
    final plain = words.where((w) => !isKnown(w)).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title.toUpperCase(), style: LexiText.label(p.muted)),
        const SizedBox(height: 8),
        if (openable.isNotEmpty)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final w in openable)
                ActionChip(
                  label: Text(w, style: LexiText.ui(p.ultramarine, weight: FontWeight.w600)),
                  backgroundColor: p.card,
                  side: BorderSide(color: p.ultramarine.withValues(alpha: 0.5)),
                  shape: const StadiumBorder(),
                  onPressed: () => context.push('/word/${lang.name}/${Uri.encodeComponent(w)}'),
                ),
            ],
          ),
        if (openable.isNotEmpty && plain.isNotEmpty) const SizedBox(height: 10),
        if (plain.isNotEmpty) Text(plain.join(' · '), style: LexiText.definition(p.inkSoft, size: 18)),
      ],
    );
  }
}

/// Etymology, written in sepia like a note in the margin.
class _MarginNote extends StatelessWidget {
  const _MarginNote({required this.title, required this.text});
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Container(
      padding: const EdgeInsets.only(left: 14, top: 2, bottom: 2),
      decoration: BoxDecoration(border: Border(left: BorderSide(color: p.sepia.withValues(alpha: 0.5), width: 1.5))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title.toUpperCase(), style: LexiText.label(p.sepia)),
          const SizedBox(height: 4),
          Text(text, style: LexiText.quote(p.sepia, size: 17)),
        ],
      ),
    );
  }
}

class _RoundIconButton extends StatelessWidget {
  const _RoundIconButton({required this.icon, required this.tooltip, required this.onPressed});
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon, size: 20, color: p.ink),
      style: IconButton.styleFrom(
        minimumSize: const Size(44, 44),
        backgroundColor: p.card,
        side: BorderSide(color: p.border),
      ),
    );
  }
}

/// Save / "I know this one" row for a word.
class WordActions extends StatelessWidget {
  const WordActions({super.key, required this.status, required this.onSave, required this.onKnow});

  /// Current collection status, null if the word isn't collected yet.
  final WordStatus? status;
  final VoidCallback onSave;
  final VoidCallback onKnow;

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final saved = status == WordStatus.saved;
    final known = status == WordStatus.known;
    return Row(
      children: [
        Expanded(
          flex: 6,
          child: FilledButton.icon(
            onPressed: known ? null : onSave,
            icon: Icon(saved ? Icons.bookmark : Icons.bookmark_border, size: 20),
            label: Text(saved ? l.savedInChroma : l.saveToChroma, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          flex: 5,
          child: OutlinedButton.icon(
            onPressed: onKnow,
            icon: Icon(known ? Icons.check_circle : Icons.check_circle_outline, size: 20),
            label: Text(known ? l.known : l.iKnowThis, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
        ),
      ],
    );
  }
}

/// [WordActions] pinned to the bottom of the screen, above the safe area, so
/// Save / "I know this one" stay reachable however long the entry is.
/// Use as `Scaffold.bottomNavigationBar`.
class PinnedWordActions extends StatelessWidget {
  const PinnedWordActions({super.key, required this.status, required this.onSave, required this.onKnow});

  final WordStatus? status;
  final VoidCallback onSave;
  final VoidCallback onKnow;

  /// Bottom padding a scroll view under this bar needs so its last line stays
  /// readable (fade + border + buttons + safe area + breathing room).
  static double clearance(BuildContext context) =>
      16 + 1 + 12 + 48 + (MediaQuery.paddingOf(context).bottom > 12 ? MediaQuery.paddingOf(context).bottom : 12) + 24;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // A short fade so text scrolling underneath dissolves into the paper.
        IgnorePointer(
          child: Container(
            height: 16,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [p.paper.withValues(alpha: 0), p.paper],
              ),
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(color: p.paper, border: Border(top: BorderSide(color: p.border))),
          child: SafeArea(
            top: false,
            minimum: const EdgeInsets.only(bottom: 12),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
              child: WordActions(status: status, onSave: onSave, onKnow: onKnow),
            ),
          ),
        ),
      ],
    );
  }
}
