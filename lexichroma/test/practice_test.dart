import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lexichroma/core/day_key.dart';
import 'package:lexichroma/features/practice/data/exercise_api.dart';
import 'package:lexichroma/features/practice/domain/exercises.dart';
import 'package:lexichroma/features/practice/domain/quiz.dart';
import 'package:lexichroma/features/words/data/word_pools.dart';
import 'package:lexichroma/features/words/domain/word_entry.dart';

WordPools loadPools(WordLang lang) {
  final daily = jsonDecode(File('assets/words/${lang.name}_daily.json').readAsStringSync()) as Map<String, dynamic>;
  final bonus = jsonDecode(File('assets/words/${lang.name}_bonus.json').readAsStringSync()) as Map<String, dynamic>;
  return WordPools(
    lang: lang,
    calendarStart: DayKey.parse((daily['meta'] as Map)['calendar_start'] as String),
    daily: (daily['words'] as List).cast<Map<String, dynamic>>().map(WordEntry.fromJson).toList(),
    bonusByTier: {
      for (final e in (bonus['tiers'] as Map<String, dynamic>).entries)
        int.parse(e.key.replaceFirst('tier', '')):
            (e.value as List).cast<Map<String, dynamic>>().map(WordEntry.fromJson).toList(),
    },
  );
}

void main() {
  final en = loadPools(WordLang.en), fr = loadPools(WordLang.fr);

  group('word matching', () {
    test('finds inflections, folds accents, keeps elisions', () {
      expect(mentionsWord('They rewilded the valley.', 'rewild'), isTrue);
      expect(mentionsWord('Des eaux céruléennes.', 'céruléen'), isTrue);
      expect(mentionsWord('A golden sunset.', 'aureate'), isFalse);
      expect(blankOut("Ils ont nourri l'égrégore du groupe.", 'égrégore'), "Ils ont nourri l'_____ du groupe.");
      expect(blankOut('They rewilded the valley.', 'rewild'), 'They _____ the valley.');
      expect(blankOut('Nothing here.', 'rewild'), isNull);
    });
  });

  group('quiz rules', () {
    final monday = DayKey(DateTime(2026, 12, 21));
    bool open(DayKey today, {bool sunday = true, int words = 5, bool signed = false}) =>
        quizOpen(monday: monday, today: today, sundayPainted: sunday, practisedWords: words, signed: signed);

    test('opens on Sunday once painted, stays open the following week', () {
      expect(open(monday.addDays(5)), isFalse); // Saturday
      expect(open(monday.addDays(6)), isTrue); // Sunday, painted
      expect(open(monday.addDays(6), sunday: false), isFalse); // Sunday, not yet
      expect(open(monday.addDays(7), sunday: false), isTrue); // next Monday: late is fine
      expect(open(quizDeadline(monday)), isTrue);
      expect(open(quizDeadline(monday).addDays(1)), isFalse);
    });

    test('needs 3 practised words and closes once signed', () {
      expect(open(monday.addDays(7), words: 2), isFalse);
      expect(open(monday.addDays(7), signed: true), isFalse);
    });

    test('builds three rounds from the week, answers in range', () {
      final words = [
        for (final w in en.daily.take(5))
          QuizWord(w, 'Yesterday I finally understood what ${w.word} meant in context.'),
      ];
      final quiz = buildQuiz(words);
      expect(quiz.rounds, contains(QuizRoundKind.match));
      expect(quiz.yours, hasLength(3));
      for (final q in [...quiz.quotes, ...quiz.yours]) {
        expect(q.prompt, contains('_____'));
        expect(q.options[q.answer], isNotEmpty);
        expect(q.options.toSet(), hasLength(q.options.length));
      }
      // Every pair points at its own definition.
      final m = quiz.match;
      expect(m.pairs.toSet(), hasLength(m.words.length));
      for (var i = 0; i < m.words.length; i++) {
        final entry = en.lookup(m.words[i])!;
        expect(m.definitions[m.pairs[i]].split(' ').first, entry.shortGloss.split(' ').first);
      }
    });

    test('a retried round is reshuffled', () {
      final words = [for (final w in en.daily.take(5)) QuizWord(w, 'I used ${w.word} at dinner today, proudly.')];
      final a = buildQuiz(words, seed: 0), b = buildQuiz(words, seed: 1);
      expect(a.match.definitions.join() == b.match.definitions.join() && a.yours.first.prompt == b.yours.first.prompt,
          isFalse);
    });
  });

  group('offline stand-in exercises', () {
    final api = LocalExerciseApi((l) async => l == WordLang.fr ? fr : en);

    test('every daily word of a month gets a valid sitting', () async {
      for (final pools in [en, fr]) {
        for (final w in pools.daily.take(30)) {
          final ex = await api.daily(w);
          final m = ex.misuse, o = ex.oddOneOut;
          if (m.answer >= 0) {
            expect(m.answer, lessThan(m.sentences.length), reason: w.word);
            expect(m.sentences.every((s) => mentionsWord(s, w.word)), isTrue, reason: '${w.word}: ${m.sentences}');
          }
          expect(o.options.length, greaterThanOrEqualTo(2), reason: w.word);
          expect(o.answer, inInclusiveRange(0, o.options.length - 1), reason: w.word);
          expect(ex.theme.theme, isNotEmpty);
        }
      }
    });

    test('grading: word required, real sentence, not the dictionary copy', () async {
      final w = en.daily.first;
      final example = w.meanings.first.senses.first.examples.first.text;
      expect((await api.grade(w, theme: 't', sentence: 'Nothing to see.')).checks['word'], isFalse);
      expect((await api.grade(w, theme: 't', sentence: '${w.word} now')).passed, isFalse);
      expect((await api.grade(w, theme: 't', sentence: example)).passed, isFalse);
      expect((await api.grade(w, theme: 't', sentence: 'On the night bus we argued about whether to ${w.word} the old quarry.')).passed,
          isTrue);
    });
  });
}
