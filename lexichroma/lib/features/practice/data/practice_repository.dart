import 'package:sqflite/sqflite.dart';

import '../../../core/day_key.dart';
import '../../../core/local_db.dart';
import '../../words/domain/word_entry.dart';

/// A finished daily sitting: the three exercises done on one word.
class Sitting {
  const Sitting({required this.day, required this.lang, required this.word, required this.theme, required this.sentence});
  final DayKey day;
  final WordLang lang;
  final String word;
  final String theme;

  /// What the user wrote for the theme.
  final String sentence;

  factory Sitting.fromRow(Map<String, Object?> r) => Sitting(
        day: DayKey.parse(r['day_key'] as String),
        lang: WordLang.parse(r['lang'] as String),
        word: r['word'] as String,
        theme: r['theme'] as String,
        sentence: r['sentence'] as String,
      );
}

/// A passed weekly quiz: the painting's credit is revealed, with the user's caption.
class Signature {
  const Signature({required this.weekStart, required this.word, required this.caption});
  final DayKey weekStart;
  final String word;
  final String caption;

  factory Signature.fromRow(Map<String, Object?> r) => Signature(
        weekStart: DayKey.parse(r['week_start'] as String),
        word: r['word'] as String,
        caption: r['caption'] as String,
      );
}

class PracticeRepository {
  PracticeRepository(this._local);
  final LocalDb _local;
  Database get _db => _local.db;

  Future<void> completeSitting(Sitting s) => _db.insert(
        'sittings',
        {
          'day_key': '${s.day}',
          'lang': s.lang.name,
          'word': s.word,
          'theme': s.theme,
          'sentence': s.sentence,
          'completed_at': DateTime.now().toIso8601String(),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  /// Sittings from [from] (inclusive), oldest first.
  Future<List<Sitting>> since(DayKey from) async {
    final rows = await _db.query('sittings', where: 'day_key >= ?', whereArgs: ['$from'], orderBy: 'completed_at');
    return [for (final r in rows) Sitting.fromRow(r)];
  }

  /// Sittings of the week starting [monday].
  Future<List<Sitting>> week(DayKey monday) async {
    final rows = await _db.query('sittings',
        where: 'day_key >= ? AND day_key <= ?', whereArgs: ['$monday', '${monday.addDays(6)}'], orderBy: 'completed_at');
    return [for (final r in rows) Sitting.fromRow(r)];
  }

  Future<void> sign(Signature s) => _db.insert(
        'signatures',
        {'week_start': '${s.weekStart}', 'word': s.word, 'caption': s.caption, 'signed_at': DateTime.now().toIso8601String()},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  Future<Map<DayKey, Signature>> signatures() async {
    final rows = await _db.query('signatures');
    return {for (final r in rows) DayKey.parse(r['week_start'] as String): Signature.fromRow(r)};
  }

  Future<void> clear() async {
    await _db.delete('sittings');
    await _db.delete('signatures');
  }
}
