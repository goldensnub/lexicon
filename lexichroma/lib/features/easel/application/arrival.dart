import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';

/// `--dart-define=EASEL_ARRIVAL=always` plays the arrival on every cold start.
const _always = String.fromEnvironment('EASEL_ARRIVAL') == 'always';

/// Whether today's letter is still to be delivered. Pip brings it the first
/// time the home is opened each day; opening it is what marks the day.
class ArrivalNotifier extends AsyncNotifier<bool> {
  static const _key = 'easel_arrival';
  var _playedThisRun = false;

  @override
  Future<bool> build() async {
    final today = ref.watch(todayProvider);
    if (_always && !_playedThisRun) return true;
    return await ref.read(localDbProvider).getSetting(_key) != '$today';
  }

  /// The letter was opened: no more arrivals today.
  Future<void> delivered() async {
    _playedThisRun = true;
    state = const AsyncData(false);
    await ref.read(localDbProvider).setSetting(_key, '${ref.read(todayProvider)}');
  }

  /// Developer tool: bring the letter again.
  void replay() {
    if (!kDebugMode) return;
    state = const AsyncData(true);
  }
}

final arrivalProvider = AsyncNotifierProvider<ArrivalNotifier, bool>(ArrivalNotifier.new);
