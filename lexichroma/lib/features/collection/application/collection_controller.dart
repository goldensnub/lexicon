import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../settings/application/settings.dart';
import '../../words/domain/word_entry.dart';
import '../../atelier/application/hub_stats.dart';
import '../data/collection_repository.dart';

/// The user's Chroma for one language track.
class CollectionController extends AsyncNotifier<Map<String, CollectedWord>> {
  CollectionController(this.lang);
  final WordLang lang;

  CollectionRepository get _repo => ref.read(collectionRepositoryProvider);

  @override
  Future<Map<String, CollectedWord>> build() => ref.watch(collectionRepositoryProvider).all(lang);

  Future<void> markSeen(WordEntry entry, WordOrigin origin) async {
    if (state.value?.containsKey(entry.word) ?? false) return;
    await _repo.markSeen(lang, entry.word, origin, ref.read(todayProvider));
    ref.invalidateSelf();
  }

  /// Saved ⇄ seen. Saving a known word leaves it known.
  Future<void> toggleSaved(WordEntry entry, WordOrigin origin) async {
    final current = (await future)[entry.word]?.status;
    if (current == WordStatus.known) return;
    final next = current == WordStatus.saved ? WordStatus.seen : WordStatus.saved;
    final day = ref.read(todayProvider);
    await _repo.setStatus(lang, entry.word, next, origin, day);
    if (next == WordStatus.saved) await _repo.logActivity(lang, entry.word, next, day);
    ref.invalidateSelf();
    ref.invalidate(activityRevisionProvider);
  }

  /// Known ⇄ saved (un-knowing a word keeps it in the collection).
  Future<void> toggleKnown(WordEntry entry, WordOrigin origin) async {
    final current = (await future)[entry.word]?.status;
    final next = current == WordStatus.known ? WordStatus.saved : WordStatus.known;
    final day = ref.read(todayProvider);
    await _repo.setStatus(lang, entry.word, next, origin, day);
    if (next == WordStatus.known) {
      await _repo.logActivity(lang, entry.word, next, day);
      await ref.read(settingsProvider.notifier).knewWordAtTier(lang, entry.rarity.tier);
    }
    ref.invalidateSelf();
    ref.invalidate(activityRevisionProvider);
  }
}

final collectionProvider =
    AsyncNotifierProvider.family<CollectionController, Map<String, CollectedWord>, WordLang>(CollectionController.new);
