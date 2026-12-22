import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/l10n.dart';
import '../../../app/providers.dart';
import '../../../app/theme.dart';
import '../../words/domain/word_entry.dart';
import '../../words/presentation/lang_toggle.dart';
import '../../words/presentation/wash.dart';
import '../application/collection_controller.dart';
import '../data/collection_repository.dart';

/// The user's collection for the active language track.
class ChromaScreen extends ConsumerStatefulWidget {
  const ChromaScreen({super.key});

  @override
  ConsumerState<ChromaScreen> createState() => _ChromaScreenState();
}

class _ChromaScreenState extends ConsumerState<ChromaScreen> {
  WordStatus? _filter; // null = all

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final l = L10n.of(context);
    final lang = activeLang(ref);
    final collection = ref.watch(collectionProvider(lang));
    final pools = ref.watch(poolsProvider(lang)).value;

    final all = (collection.value?.values.toList() ?? [])..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    final shown = _filter == null ? all : all.where((w) => w.status == _filter).toList();
    final knownCount = all.where((w) => w.status == WordStatus.known).length;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: CustomScrollView(
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Semantics(header: true, child: Text(l.chroma, style: LexiText.title(p.ink, size: 38)))),
                        const LangToggle(),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(l.collectionCount(all.length, knownCount), style: LexiText.ui(p.inkSoft, size: 14)),
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final (status, label) in [
                          (null, l.filterAll),
                          (WordStatus.saved, l.filterSaved),
                          (WordStatus.known, l.filterKnown),
                          (WordStatus.seen, l.filterSeen),
                        ])
                          ChoiceChip(
                            label: Text(label),
                            selected: _filter == status,
                            onSelected: (_) => setState(() => _filter = status),
                            labelStyle: LexiText.ui(_filter == status ? p.paper : p.ink, size: 13, weight: FontWeight.w600),
                            selectedColor: p.ink,
                            backgroundColor: p.card,
                            side: BorderSide(color: p.border),
                            shape: const StadiumBorder(),
                            showCheckmark: false,
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                  ],
                ),
              ),
            ),
            if (collection.isLoading && collection.value == null)
              const SliverFillRemaining(child: Center(child: CircularProgressIndicator.adaptive()))
            else if (shown.isEmpty)
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                sliver: SliverToBoxAdapter(child: _EmptyChroma(text: l.emptyChroma)),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
                sliver: SliverList.separated(
                  itemCount: shown.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, i) => _CollectedCard(
                    item: shown[i],
                    entry: pools?.lookup(shown[i].word),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _CollectedCard extends StatelessWidget {
  const _CollectedCard({required this.item, required this.entry});
  final CollectedWord item;

  /// Null if the word is no longer in the bundled pools.
  final WordEntry? entry;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final l = L10n.of(context);
    final pos = entry?.primaryPos ?? 'noun';
    final (icon, statusLabel) = switch (item.status) {
      WordStatus.known => (Icons.check_circle, l.known),
      WordStatus.saved => (Icons.bookmark, l.filterSaved),
      WordStatus.seen => (Icons.visibility_outlined, l.filterSeen),
    };
    return Material(
      color: p.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: p.border)),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => context.push('/word/${item.lang.name}/${Uri.encodeComponent(item.word)}'),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(color: p.posColor(pos), shape: BoxShape.circle),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.word, style: LexiText.headword(p.ink, size: 28)),
                    if (entry != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        entry!.shortGloss,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: LexiText.definition(p.inkSoft, size: 17),
                      ),
                      const SizedBox(height: 6),
                      Text(l.rarity(entry!.rarity), style: LexiText.ui(p.muted, size: 12)),
                    ],
                  ],
                ),
              ),
              Semantics(
                label: statusLabel,
                child: Padding(
                  padding: const EdgeInsets.only(top: 6, left: 8),
                  child: Icon(icon, size: 20, color: item.status == WordStatus.known ? p.viridian : p.inkSoft),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyChroma extends StatelessWidget {
  const _EmptyChroma({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const WashPanel(seed: 'chroma', pos: 'noun', height: 140, intensity: 0.45),
        const SizedBox(height: 16),
        Text(text, style: LexiText.quote(p.inkSoft, size: 19), textAlign: TextAlign.center),
      ],
    );
  }
}
