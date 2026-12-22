import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../atelier/application/hub_stats.dart';
import '../domain/weekly_painting.dart';

final paintingCatalogProvider = FutureProvider<List<WeeklyPainting>>((ref) async {
  final json = jsonDecode(await rootBundle.loadString('assets/paintings/catalog.json')) as Map<String, dynamic>;
  return [for (final p in json['paintings'] as List) WeeklyPainting.fromJson(p as Map<String, dynamic>)];
});

/// The painting of the week containing today.
final weeklyPaintingProvider = FutureProvider<WeeklyPainting>((ref) async {
  final catalog = await ref.watch(paintingCatalogProvider.future);
  return paintingForWeek(catalog, weekStartOf(ref.watch(todayProvider)));
});

/// Decoded layers and time maps, Monday first.
class PaintingImages {
  const PaintingImages(this.layers, this.times);
  final List<ui.Image> layers;
  final List<ui.Image> times;
}

Future<ui.Image> _decode(String asset) async {
  final data = await rootBundle.load(asset);
  final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
  return (await codec.getNextFrame()).image;
}

/// Full-size layers (~28 MB decoded per painting), released when nothing shows them.
final paintingImagesProvider = FutureProvider.autoDispose.family<PaintingImages, WeeklyPainting>((ref, painting) async {
  final all = await Future.wait([
    for (var d = 0; d < 7; d++) _decode(painting.layerAsset(d)),
    for (var d = 0; d < 7; d++) _decode(painting.timeAsset(d)),
  ]);
  ref.onDispose(() {
    for (final i in all) {
      i.dispose();
    }
  });
  return PaintingImages(all.sublist(0, 7), all.sublist(7));
});

final revealShaderProvider = FutureProvider<ui.FragmentProgram>(
  (ref) => ui.FragmentProgram.fromAsset('shaders/watercolor_reveal.frag'),
);

/// Days of the current week whose brush-in animation the user has already
/// watched (0 = Monday). A newly painted day animates once, the next time the
/// painting is on screen; afterwards it's simply there.
class RevealedDaysNotifier extends AsyncNotifier<Set<int>> {
  static const _key = 'painting_revealed';

  String get _week => '${weekStartOf(ref.read(todayProvider))}';

  @override
  Future<Set<int>> build() async {
    ref.watch(todayProvider);
    final raw = await ref.read(localDbProvider).getSetting(_key);
    // Stored as "<monday>|0,1,3". Another week's value means nothing revealed yet.
    final parts = raw?.split('|');
    if (parts == null || parts.length != 2 || parts[0] != _week || parts[1].isEmpty) return {};
    return parts[1].split(',').map(int.parse).toSet();
  }

  Future<void> markRevealed(int day) async {
    final next = {...?state.value, day};
    state = AsyncData(next);
    await ref.read(localDbProvider).setSetting(_key, '$_week|${(next.toList()..sort()).join(',')}');
  }
}

final revealedDaysProvider = AsyncNotifierProvider<RevealedDaysNotifier, Set<int>>(RevealedDaysNotifier.new);
