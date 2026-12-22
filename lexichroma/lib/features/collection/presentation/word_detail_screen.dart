import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/l10n.dart';
import '../../../app/providers.dart';
import '../../../app/theme.dart';
import '../../words/domain/word_entry.dart';
import '../../words/presentation/word_view.dart';
import '../application/collection_controller.dart';
import '../data/collection_repository.dart';

/// One word's full page, opened from Chroma, synonyms or a compact card.
class WordDetailScreen extends ConsumerWidget {
  const WordDetailScreen({super.key, required this.lang, required this.word});

  final WordLang lang;
  final String word;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Palette.of(context);
    final fr = L10n.of(context).fr;
    final pools = ref.watch(poolsProvider(lang));
    final record = ref.watch(collectionProvider(lang)).value?[word];

    final entry = pools.value?.lookup(word);
    final Widget body;
    Widget? actions;
    if (pools.isLoading) {
      body = const Center(child: CircularProgressIndicator.adaptive());
    } else if (entry == null) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            fr ? '« $word » n’est pas dans ce lexique.' : '“$word” isn’t in this lexicon.',
            style: LexiText.quote(p.inkSoft, size: 20),
            textAlign: TextAlign.center,
          ),
        ),
      );
    } else {
      final origin = record?.origin ?? WordOrigin.bonus;
      final collection = ref.read(collectionProvider(lang).notifier);
      actions = PinnedWordActions(
        status: record?.status,
        onSave: () => collection.toggleSaved(entry, origin),
        onKnow: () => collection.toggleKnown(entry, origin),
      );
      // extendBody: the pinned bar overlaps the list, so pad past it.
      body = ListView(
        padding: EdgeInsets.fromLTRB(24, 8, 24, PinnedWordActions.clearance(context)),
        children: [WordView(entry: entry)],
      );
    }

    return Scaffold(
      extendBody: true,
      bottomNavigationBar: actions,
      appBar: AppBar(
        backgroundColor: p.paper,
        surfaceTintColor: Colors.transparent,
        foregroundColor: p.ink,
        elevation: 0,
      ),
      body: SafeArea(top: false, child: body),
    );
  }
}
