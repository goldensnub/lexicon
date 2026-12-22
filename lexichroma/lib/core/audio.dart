import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

/// Plays Wiktionary pronunciation clips. Failures (offline, dead link) are
/// swallowed: a missing sound must never break the word page.
class PronunciationPlayer {
  final AudioPlayer _player = AudioPlayer();

  Future<void> play(String url) async {
    try {
      await _player.stop();
      await _player.setUrl(url);
      await _player.play();
    } catch (_) {
      // Pronunciation is a nicety; stay silent.
    }
  }

  Future<void> dispose() => _player.dispose();
}

final audioPlayerProvider = Provider<PronunciationPlayer>((ref) {
  final player = PronunciationPlayer();
  ref.onDispose(player.dispose);
  return player;
});
