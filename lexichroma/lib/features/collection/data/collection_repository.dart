import 'package:sqflite/sqflite.dart';

import '../../../core/day_key.dart';
import '../../../core/local_db.dart';
import '../../words/domain/word_entry.dart';

/// V1 collection states. Mastery layers (sketch → wash → layered → gold)
/// arrive with practice; `known` / `saved` map onto them later.
enum WordStatus {
  seen,
  saved,
  known;

  static WordStatus parse(String s) => values.firstWhere((v) => v.name == s, orElse: () => seen);
}

/// Whether a word reached the user through the shared calendar or as a
/// personal bonus ("I know this one").
enum WordOrigin { daily, bonus }

class CollectedWord {
  const CollectedWord({
    required this.lang,
    required this.word,
    required this.status,
    required this.origin,
    required this.firstSeen,
    required this.updatedAt,
  });

  final WordLang lang;
  final String word;
  final WordStatus status;
  final WordOrigin origin;
  final DayKey firstSeen;
  final DateTime updatedAt;

  factory CollectedWord.fromRow(Map<String, Object?> r) => CollectedWord(
        lang: WordLang.parse(r['lang'] as String),
        word: r['word'] as String,
        status: WordStatus.parse(r['status'] as String),
        origin: r['origin'] == 'bonus' ? WordOrigin.bonus : WordOrigin.daily,
        firstSeen: DayKey.parse(r['first_seen'] as String),
        updatedAt: DateTime.parse(r['updated_at'] as String),
      );
}

/// Something the user did with a word on a given day (saved it, knew it).
class Activity {
  const Activity({required this.day, required this.lang, required this.word, required this.action});
  final DayKey day;
  final WordLang lang;
  final String word;
  final WordStatus action;

  factory Activity.fromRow(Map<String, Object?> r) => Activity(
        day: DayKey.parse(r['day_key'] as String),
        lang: WordLang.parse(r['lang'] as String),
        word: r['word'] as String,
        action: WordStatus.parse(r['action'] as String),
      );
}

class CollectionRepository {
  CollectionRepository(this._local);
  final LocalDb _local;
  Database get _db => _local.db;

  Future<Map<String, CollectedWord>> all(WordLang lang) async {
    final rows = await _db.query('collection', where: 'lang = ?', whereArgs: [lang.name]);
    return {for (final r in rows) r['word'] as String: CollectedWord.fromRow(r)};
  }

  /// Records that a word was shown, without downgrading a saved/known word.
  Future<void> markSeen(WordLang lang, String word, WordOrigin origin, DayKey day) => _db.insert(
        'collection',
        _row(lang, word, WordStatus.seen, origin, day),
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );

  Future<void> setStatus(WordLang lang, String word, WordStatus status, WordOrigin origin, DayKey day) async {
    final updated = await _db.update(
      'collection',
      {'status': status.name, 'updated_at': DateTime.now().toIso8601String()},
      where: 'lang = ? AND word = ?',
      whereArgs: [lang.name, word],
    );
    if (updated == 0) await _db.insert('collection', _row(lang, word, status, origin, day));
  }

  Future<List<String>> bonusWords(WordLang lang, DayKey day) async {
    final rows = await _db.query('bonus_assignments',
        where: 'lang = ? AND day_key = ?', whereArgs: [lang.name, '$day'], orderBy: 'position');
    return [for (final r in rows) r['word'] as String];
  }

  Future<Set<String>> allBonusWords(WordLang lang) async {
    final rows = await _db.query('bonus_assignments', columns: ['word'], where: 'lang = ?', whereArgs: [lang.name]);
    return {for (final r in rows) r['word'] as String};
  }

  Future<void> assignBonus(WordLang lang, DayKey day, String word, int position) => _db.insert(
        'bonus_assignments',
        {'lang': lang.name, 'day_key': '$day', 'word': word, 'position': position},
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );

  Future<void> logActivity(WordLang lang, String word, WordStatus action, DayKey day) => _db.insert('activity', {
        'day_key': '$day',
        'lang': lang.name,
        'word': word,
        'action': action.name,
        'at': DateTime.now().toIso8601String(),
      });

  /// Activities from [from] (inclusive), oldest first.
  Future<List<Activity>> activitySince(DayKey from) async {
    final rows = await _db.query('activity', where: 'day_key >= ?', whereArgs: ['$from'], orderBy: 'at');
    return [for (final r in rows) Activity.fromRow(r)];
  }

  /// Every distinct day with activity, ascending (for streaks).
  Future<List<DayKey>> activeDays() async {
    final rows = await _db.rawQuery('SELECT DISTINCT day_key FROM activity ORDER BY day_key');
    return [for (final r in rows) DayKey.parse(r['day_key'] as String)];
  }

  Map<String, Object?> _row(WordLang lang, String word, WordStatus status, WordOrigin origin, DayKey day) => {
        'lang': lang.name,
        'word': word,
        'status': status.name,
        'origin': origin.name,
        'first_seen': '$day',
        'updated_at': DateTime.now().toIso8601String(),
      };
}
