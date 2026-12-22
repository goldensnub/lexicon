/// The server → app contract (server/ai/CONTRACT.md), as Dart types.
library;

/// Spot the misuse: [answer] is the index of the misused sentence.
class MisuseExercise {
  const MisuseExercise({required this.sentences, required this.answer, required this.why});

  factory MisuseExercise.fromJson(Map<String, dynamic> j) => MisuseExercise(
        sentences: (j['sentences'] as List).cast<String>(),
        answer: j['answer'] as int,
        why: j['why'] as String,
      );

  final List<String> sentences;
  final int answer;
  final String why;
}

/// Odd one out: [answer] is the index of the impostor.
class OddOneOutExercise {
  const OddOneOutExercise({required this.options, required this.answer, required this.why});

  factory OddOneOutExercise.fromJson(Map<String, dynamic> j) => OddOneOutExercise(
        options: (j['options'] as List).cast<String>(),
        answer: j['answer'] as int,
        why: j['why'] as String,
      );

  final List<String> options;
  final int answer;
  final String why;
}

/// The theme for the user's sentence. [example] is shown only after a first attempt.
class ThemePrompt {
  const ThemePrompt({required this.theme, required this.example});

  factory ThemePrompt.fromJson(Map<String, dynamic> j) =>
      ThemePrompt(theme: j['theme'] as String, example: j['example'] as String);

  final String theme;
  final String example;
}

class DailyExercises {
  const DailyExercises({required this.misuse, required this.oddOneOut, required this.theme});

  factory DailyExercises.fromJson(Map<String, dynamic> j) => DailyExercises(
        misuse: MisuseExercise.fromJson(j['misuse'] as Map<String, dynamic>),
        oddOneOut: OddOneOutExercise.fromJson(j['oddOneOut'] as Map<String, dynamic>),
        theme: ThemePrompt.fromJson(j['theme'] as Map<String, dynamic>),
      );

  final MisuseExercise misuse;
  final OddOneOutExercise oddOneOut;
  final ThemePrompt theme;
}

/// A graded sentence or caption. [checks]: every check and whether it passed
/// (`word`, `meaning`, `grammar`, `theme` for sentences; `word`, `meaning`,
/// `painting` for captions).
class Grade {
  const Grade({required this.checks, required this.note, this.word});

  factory Grade.fromJson(Map<String, dynamic> j) => Grade(
        checks: (j['checks'] as Map).cast<String, bool>(),
        note: j['note'] as String,
        word: j['word'] as String?,
      );

  final Map<String, bool> checks;
  final String note;

  /// For captions: the week's word it used.
  final String? word;

  bool get passed => checks.values.every((ok) => ok);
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

bool _isForm(String token, String word) {
  final t = fold(token.contains("'") ? token.split("'").last : token.contains('’') ? token.split('’').last : token);
  final w = fold(word);
  final stem = w.length > 5 ? w.substring(0, w.length - 2) : w;
  return t == w || (t.length >= stem.length && t.startsWith(stem));
}

/// Whether [text] uses [word] or a plausible inflection of it (same rule as the server).
bool mentionsWord(String text, String word) {
  if (word.contains(' ')) return fold(text).contains(fold(word));
  return RegExp(r"[\p{L}'’-]+", unicode: true).allMatches(text).any((m) => _isForm(m.group(0)!, word));
}

/// [text] with every form of [word] replaced by a blank, for fill-in questions.
/// Null when the word doesn't appear.
String? blankOut(String text, String word, {String blank = '_____'}) {
  if (word.contains(' ')) {
    final i = fold(text).indexOf(fold(word));
    return i < 0 ? null : text.replaceRange(i, i + word.length, blank);
  }
  var found = false;
  final out = text.replaceAllMapped(RegExp(r"[\p{L}'’-]+", unicode: true), (m) {
    final token = m.group(0)!;
    if (!_isForm(token, word)) return token;
    found = true;
    // Keep an elided article: l'égrégore → l'_____.
    final cut = token.lastIndexOf(RegExp("['’]"));
    return cut < 0 ? blank : '${token.substring(0, cut + 1)}$blank';
  });
  return found ? out : null;
}
