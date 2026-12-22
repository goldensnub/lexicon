import 'dart:async';
import 'dart:math';

import 'llm.dart';
import 'tasks.dart';
import 'words.dart';

/// Server → app contract (see CONTRACT.md). Built in code from the model's
/// minimal replies: ordering, answer keys and checks never come from the model.

/// Spot the misuse: 3 sentences, [answer] is the misused one.
class MisuseExercise {
  const MisuseExercise(this.sentences, this.answer, this.why);
  final List<String> sentences;
  final int answer;
  final String why;

  Map<String, dynamic> toJson() => {'sentences': sentences, 'answer': answer, 'why': why};
}

/// Odd one out: 4 options, [answer] is the impostor.
class OddOneOutExercise {
  const OddOneOutExercise(this.options, this.answer, this.why);
  final List<String> options;
  final int answer;
  final String why;

  Map<String, dynamic> toJson() => {'options': options, 'answer': answer, 'why': why};
}

class DailyExercises {
  const DailyExercises({required this.misuse, required this.oddOneOut, required this.theme});
  final MisuseExercise misuse;
  final OddOneOutExercise oddOneOut;
  final ThemeOut theme;

  Map<String, dynamic> toJson() => {
        'misuse': misuse.toJson(),
        'oddOneOut': oddOneOut.toJson(),
        'theme': {'theme': theme.theme, 'example': theme.example},
      };
}

/// A graded sentence or caption. [checks] maps every check to whether it
/// passed, including the ones decided locally (the word is present).
class Grade {
  const Grade(this.checks, this.note, {this.word});
  final Map<String, bool> checks;
  final String note;

  /// For captions: the week's word the caption used.
  final String? word;

  bool get passed => checks.values.every((ok) => ok);

  Map<String, dynamic> toJson() => {'passed': passed, 'checks': checks, 'note': note, if (word != null) 'word': word};
}

const maxSentenceLength = 280;

class ExerciseService {
  ExerciseService(this.llm);
  final LlmClient llm;

  static const misuseTask = MisuseTask();
  static const oddTask = OddOneOutTask();
  static const themeTask = ThemeTask();
  static const gradeTask = GradeTask();
  static const captionTask = CaptionTask();

  /// The day's three exercises: three small calls in parallel.
  Future<DailyExercises> daily(Word w) async {
    // Same order for everyone and every server instance (String.hashCode isn't stable).
    final rnd = Random(w.word.codeUnits.fold<int>(17, (h, c) => (h * 31 + c) & 0x7fffffff));
    final known = _knownSynonyms(w);
    final (MisuseOut, OddOut, ThemeOut) results;
    try {
      results = await (
        run(misuseTask, w, w),
        run(oddTask, OddInput(w, known), w),
        run(themeTask, w, w),
      ).wait;
    } on ParallelWaitError catch (e) {
      // Surface the first real failure (ContractViolation, LlmException…).
      final errors = e.errors as (AsyncError?, AsyncError?, AsyncError?);
      final first = [errors.$1, errors.$2, errors.$3].nonNulls.first;
      Error.throwWithStackTrace(first.error, first.stackTrace);
    }
    final (misuse, odd, theme) = results;

    final sentences = [...misuse.ok, misuse.bad]..shuffle(rnd);
    final options = [...known, ...odd.synonyms, odd.impostor]..shuffle(rnd);
    return DailyExercises(
      misuse: MisuseExercise(sentences, sentences.indexOf(misuse.bad), misuse.why),
      oddOneOut: OddOneOutExercise(options, options.indexOf(odd.impostor), odd.why),
      theme: theme,
    );
  }

  /// Grades the user's sentence. Cheap checks run here first, so obvious
  /// misses never cost a call. [avoid]: texts the user has seen and must not
  /// hand back (the theme's model sentence, shown after a first attempt).
  Future<Grade> grade(Word w, String theme, String sentence, {List<String> avoid = const []}) async {
    final s = sentence.trim();
    final local = _localCheck(w, s) ?? _copyCheck(w, s, avoid);
    if (local != null) return local;
    // Re-sending the same sentence (double tap, retry without changes) is free.
    final key = '${w.lang}|${w.word}|$theme|${fold(s).replaceAll(RegExp(r'\W+'), ' ').trim()}';
    final cached = _graded[key];
    if (cached != null) return cached;
    final v = await run(gradeTask, GradeInput(w, theme, s), w);
    final grade = Grade({
      'word': true,
      for (final c in SentenceCheck.values) c.name: !v.failed.contains(c),
    }, v.note);
    if (_graded.length >= 2000) _graded.remove(_graded.keys.first); // oldest first
    _graded[key] = grade;
    return grade;
  }

  final _graded = <String, Grade>{};

  /// A sentence that mostly repeats a dictionary example, a definition or the
  /// model sentence isn't the user's own.
  Grade? _copyCheck(Word w, String s, List<String> avoid) {
    final mine = _tokens(s);
    for (final other in [...avoid, ...w.senses.expand((x) => [x.gloss, ...x.examples])]) {
      final theirs = _tokens(other);
      final shared = mine.intersection(theirs).length;
      if (mine.isNotEmpty && shared / mine.union(theirs).length >= 0.6) {
        final fr = w.lang == 'fr';
        return Grade({'word': true, 'meaning': false, 'grammar': true, 'theme': false},
            fr ? 'C’est presque une phrase déjà vue : écris la tienne.' : 'That’s close to a sentence you’ve seen: write your own.');
      }
    }
    return null;
  }

  static Set<String> _tokens(String s) => fold(s).split(RegExp(r'[^a-z0-9]+')).where((t) => t.length > 1).toSet();

  /// The weekly caption: must use one of [weekWords] (found here, not by the model).
  Future<Grade> caption(List<Word> weekWords, {required String title, required String medium, required String caption}) async {
    final c = caption.trim();
    final w = weekWords.where((w) => mentionsWord(c, w.word)).firstOrNull;
    final fr = weekWords.first.lang == 'fr';
    if (w == null || c.length > maxSentenceLength) {
      return Grade({'word': false, 'meaning': false, 'painting': false},
          fr ? 'Utilise un des mots de la semaine, en une phrase.' : 'Use one of this week’s words, in one sentence.');
    }
    final v = await run(captionTask, CaptionInput(word: w, title: title, medium: medium, caption: c), w);
    return Grade({'word': true, for (final k in CaptionCheck.values) k.name: !v.failed.contains(k)}, v.note, word: w.word);
  }

  /// One task call, validated against its contract; retried up to 3 times.
  Future<O> run<I, O>(Task<I, O> task, I input, Word w) async {
    final request = LlmRequest(
      system: task.system(w),
      user: task.user(input),
      schemaName: task.name,
      schema: task.schema,
      temperature: task.temperature,
      maxTokens: task.maxTokens,
    );
    late Object last;
    for (var i = 0; i < 3; i++) {
      try {
        return task.parse(await llm.complete(request), input);
      } on ContractViolation catch (e) {
        last = e;
      } on FormatException catch (e) {
        last = ContractViolation(task.name, ['reply is not JSON: ${e.message}']);
      }
    }
    throw last;
  }

  Grade? _localCheck(Word w, String s) {
    final fr = w.lang == 'fr';
    Grade fail(String en, String frNote, {bool word = true}) =>
        Grade({'word': word, 'meaning': false, 'grammar': false, 'theme': false}, fr ? frNote : en);
    if (s.length > maxSentenceLength) return fail('One sentence is enough; keep it shorter.', 'Une seule phrase suffit, plus courte.');
    if (!mentionsWord(s, w.word)) {
      return fail('Your sentence needs to use “${w.word}”.', 'Ta phrase doit contenir « ${w.word} ».', word: false);
    }
    if (s.split(RegExp(r'\s+')).length < 5) return fail('A bit short: give it some real context.', 'Un peu court : donne-lui un vrai contexte.');
    return null;
  }

  /// Up to 3 dictionary synonyms usable as odd-one-out options.
  static List<String> _knownSynonyms(Word w) {
    final seen = <String>{};
    return [
      for (final s in w.synonyms)
        if (!mentionsWord(s, w.word) && s.split(' ').length <= 3 && seen.add(fold(s))) s,
    ].take(3).toList();
  }
}
