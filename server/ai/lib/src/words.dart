import 'dart:convert';
import 'dart:io';

/// The slice of a curated word the prompts need (same JSON as the app's
/// assets/words, copied into data/ by `dart run bin/sync_words.dart`).
class Word {
  Word({required this.word, required this.lang, required this.senses, required this.synonyms, required this.etymology});

  factory Word.fromJson(Map<String, dynamic> j) {
    final senses = <Sense>[];
    final synonyms = <String>{...((j['synonyms'] as List?) ?? const []).cast<String>()};
    for (final m in (j['meanings'] as List).cast<Map<String, dynamic>>()) {
      for (final s in (m['senses'] as List).cast<Map<String, dynamic>>()) {
        senses.add(Sense(
          pos: m['pos'] as String,
          gloss: s['gloss'] as String,
          examples: [for (final e in (s['examples'] as List? ?? const [])) (e as Map)['text'] as String],
        ));
        synonyms.addAll(((s['synonyms'] as List?) ?? const []).cast<String>());
      }
    }
    return Word(
      word: j['word'] as String,
      lang: j['lang'] as String,
      senses: senses,
      synonyms: synonyms.toList(),
      etymology: j['etymology'] as String? ?? '',
    );
  }

  final String word;
  final String lang;
  final List<Sense> senses;
  final List<String> synonyms;
  final String etymology;

  String get language => lang == 'fr' ? 'French' : 'English';

  /// Numbered senses for a prompt, at most [max].
  String describe({int max = 3}) => [
        for (final (i, s) in senses.take(max).indexed) '${i + 1}. (${s.pos}) ${s.gloss}',
      ].join('\n');

  String? get firstExample => senses.expand((s) => s.examples).firstOrNull;
}

class Sense {
  const Sense({required this.pos, required this.gloss, required this.examples});
  final String pos;
  final String gloss;
  final List<String> examples;
}

/// Both pools of a language, indexed by headword.
class WordBank {
  WordBank(this.daily, this.byWord, this.calendarStart);

  static WordBank load(String dir, String lang) {
    DateTime? start;
    List<Word> read(String pool) {
      final f = File('$dir/${lang}_$pool.json');
      if (!f.existsSync()) return [];
      final j = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
      start ??= DateTime.tryParse('${(j['meta'] as Map?)?['calendar_start']}');
      // Daily: {"words": [...]}; bonus: {"tiers": {"tier1": [...], ...}}.
      final raw = j['words'] as List? ?? [for (final t in (j['tiers'] as Map).values) ...(t as List)];
      return [for (final w in raw) Word.fromJson(w as Map<String, dynamic>)];
    }

    final daily = read('daily');
    final all = {for (final w in [...daily, ...read('bonus')]) w.word: w};
    return WordBank(daily, all, start ?? DateTime.utc(2026));
  }

  final List<Word> daily;
  final Map<String, Word> byWord;
  final DateTime calendarStart;

  /// The shared daily word of a calendar day: same rule as the app's
  /// WordPools.dailyFor (days since the start, the calendar repeating).
  Word dailyFor(DateTime day) {
    final d = DateTime.utc(day.year, day.month, day.day)
        .difference(DateTime.utc(calendarStart.year, calendarStart.month, calendarStart.day))
        .inDays;
    return daily[d % daily.length];
  }

  Word? operator [](String word) => byWord[word];
}

/// Lower-case, accents folded: compare words the way a reader would.
String fold(String s) {
  const from = 'àâäáãåçéèêëíìîïñóòôöõúùûüýÿœæ';
  const to = 'aaaaaaceeeeiiiinooooouuuuyyoa';
  final b = StringBuffer();
  for (final c in s.toLowerCase().split('')) {
    final i = from.indexOf(c);
    b.write(i < 0 ? c : to[i]);
  }
  return b.toString();
}

/// Whether [text] contains [word] or a plausible inflection of it
/// (aureate → aureately, céruléen → céruléennes, rewild → rewilded).
bool mentionsWord(String text, String word) {
  final w = fold(word);
  if (w.contains(' ')) return fold(text).contains(w);
  final stem = w.length > 5 ? w.substring(0, w.length - 2) : w;
  return fold(text).split(RegExp(r"[^a-z0-9'-]+")).any((t) {
    final token = t.contains("'") ? t.split("'").last : t; // l'égrégore
    return token == w || token.startsWith(stem);
  });
}
