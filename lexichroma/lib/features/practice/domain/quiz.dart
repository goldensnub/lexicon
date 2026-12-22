import 'dart:math';

import '../../../core/day_key.dart';
import '../../words/domain/word_entry.dart';
import 'exercises.dart';

/// The weekly quiz ("the signature"): pass it to reveal who painted the
/// week's watercolour. Built entirely from the week: no AI until the caption.

/// Fewer practised words than this and there's no quiz: the painting stays unsigned.
const minQuizWords = 3;

/// At most this many mistakes per round; more and the round starts over.
const maxMistakesPerRound = 1;

/// When the quiz of the week starting [monday] can be taken: on its Sunday
/// once that day's sitting is done, and all through the following week.
bool quizOpen({
  required DayKey monday,
  required DayKey today,
  required bool sundayPainted,
  required int practisedWords,
  required bool signed,
}) {
  if (signed || practisedWords < minQuizWords) return false;
  final sunday = monday.addDays(6);
  if (today == sunday) return sundayPainted;
  return today.compareTo(sunday) > 0 && today.compareTo(sunday.addDays(7)) <= 0;
}

/// Last day the quiz of [monday]'s week can be taken.
DayKey quizDeadline(DayKey monday) => monday.addDays(13);

/// A word practised this week, with the sentence the user wrote for it.
class QuizWord {
  const QuizWord(this.entry, this.sentence);
  final WordEntry entry;
  final String sentence;
}

/// Pick the missing word in a text ([prompt] has a blank).
class FillQuestion {
  const FillQuestion({required this.prompt, required this.options, required this.answer, this.source});
  final String prompt;
  final List<String> options;
  final int answer;

  /// Author / work of a quotation.
  final String? source;
}

class MatchRound {
  const MatchRound({required this.words, required this.definitions, required this.pairs});
  final List<String> words;
  final List<String> definitions;

  /// words[i] ↔ definitions[pairs[i]].
  final List<int> pairs;
}

enum QuizRoundKind { quote, match, yours }

class Quiz {
  const Quiz({required this.quotes, required this.match, required this.yours});

  /// Round 1: real quotations from the dictionary, word removed.
  final List<FillQuestion> quotes;

  /// Round 2: words ↔ definitions.
  final MatchRound match;

  /// Round 3: the user's own sentences from the week, word removed.
  final List<FillQuestion> yours;

  List<QuizRoundKind> get rounds => [
        if (quotes.isNotEmpty) QuizRoundKind.quote,
        QuizRoundKind.match,
        if (yours.isNotEmpty) QuizRoundKind.yours,
      ];
}

/// Builds the quiz from the week's words. [seed] reshuffles a retried round.
Quiz buildQuiz(List<QuizWord> words, {int seed = 0, int perRound = 3, int matchPairs = 5}) {
  final rnd = Random(seed);
  final pool = [...words]..shuffle(rnd);

  List<String> optionsFor(QuizWord w) {
    // Prefer distractors from the same language track.
    final others = pool.where((o) => o.entry.word != w.entry.word).toList()
      ..sort((a, b) => (a.entry.lang == w.entry.lang ? 0 : 1).compareTo(b.entry.lang == w.entry.lang ? 0 : 1));
    return [w.entry.word, ...others.take(3).map((o) => o.entry.word)]..shuffle(rnd);
  }

  FillQuestion fill(QuizWord w, String prompt, {String? source}) {
    final options = optionsFor(w);
    return FillQuestion(prompt: prompt, options: options, answer: options.indexOf(w.entry.word), source: source);
  }

  final quotes = <FillQuestion>[];
  for (final w in pool) {
    if (quotes.length == perRound) break;
    // Literary quotations first, then plain examples.
    final examples = [for (final m in w.entry.meanings) for (final s in m.senses) ...s.examples]
      ..sort((a, b) => (a.ref == null ? 1 : 0).compareTo(b.ref == null ? 1 : 0));
    for (final e in examples) {
      if (e.text.split(' ').length > 45) continue;
      final blanked = blankOut(e.text, w.entry.word);
      if (blanked != null) {
        quotes.add(fill(w, blanked, source: e.ref));
        break;
      }
    }
  }

  final matched = pool.take(matchPairs).toList();
  final definitions = [for (final w in matched) _shortGloss(w.entry)];
  final order = List.generate(matched.length, (i) => i)..shuffle(rnd);
  final match = MatchRound(
    words: [for (final w in matched) w.entry.word],
    definitions: [for (final i in order) definitions[i]],
    pairs: [for (var i = 0; i < matched.length; i++) order.indexOf(i)],
  );

  final yours = <FillQuestion>[
    for (final w in pool)
      if (blankOut(w.sentence, w.entry.word) case final blanked?) fill(w, blanked),
  ].take(perRound).toList();

  return Quiz(quotes: quotes, match: match, yours: yours);
}

String _shortGloss(WordEntry e) {
  final g = e.shortGloss;
  final words = g.split(' ');
  return words.length <= 16 ? g : '${words.take(16).join(' ')}…';
}
