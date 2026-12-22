import 'package:lexichroma_ai/lexichroma_ai.dart';
import 'package:test/test.dart';

import 'contract_test.dart' show FakeLlm, word;

/// Fails with [status] a set number of times, then answers.
class FlakyLlm implements LlmClient {
  FlakyLlm(this.name, this.status, {this.failures = 1 << 30});
  @override
  final String name;
  final int status;
  int failures;
  int calls = 0;

  @override
  Future<Map<String, dynamic>> complete(LlmRequest r) async {
    calls++;
    if (failures-- > 0) throw LlmException(status, 'nope');
    return {'theme': 'a late train', 'example': 'The aureate lamps of the late train glowed.'};
  }
}

const request = LlmRequest(system: 's', user: 'u', schemaName: 'theme', schema: {});

void main() {
  group('fallback model', () {
    test('moves on when the first model is rate-limited', () async {
      final a = FlakyLlm('a', 429), b = FlakyLlm('b', 429, failures: 0);
      expect(await FallbackClient([a, b]).complete(request), contains('theme'));
      expect((a.calls, b.calls), (1, 1));
    });

    test('does not hide real errors', () async {
      final a = FlakyLlm('a', 400), b = FlakyLlm('b', 429, failures: 0);
      await expectLater(FallbackClient([a, b]).complete(request), throwsA(isA<LlmException>()));
      expect(b.calls, 0);
    });
  });

  group('stored daily exercises and the nightly job', () {
    test('the server calendar matches the app (Mon 21 Dec 2026)', () {
      expect(WordBank.load('data', 'en').dailyFor(DateTime(2026, 12, 21)).word, 'squamulose');
      expect(WordBank.load('data', 'fr').dailyFor(DateTime(2026, 12, 21)).word, 'broussin');
    });

    test('a word is generated once, then served from the store', () async {
      final llm = _goodLlm();
      final source = DailyExercisesSource(ExerciseService(llm), MemoryStore());
      final first = await source.get(word);
      final calls = llm.calls.length;
      expect(await source.get(word), first);
      expect(llm.calls.length, calls);
    });

    test('concurrent requests share one generation', () async {
      final llm = _goodLlm();
      final source = DailyExercisesSource(ExerciseService(llm), MemoryStore());
      await Future.wait([source.get(word), source.get(word), source.get(word)]);
      expect(llm.calls.length, 3); // misuse + odd one out + theme, once
    });

    test('pregenerate prepares today and the next 2 days, then has nothing to do', () async {
      final bank = WordBank(
        [word, Word(word: 'gilt', lang: 'en', senses: word.senses, synonyms: const [], etymology: '')],
        {},
        DateTime.utc(2026),
      );
      final source = DailyExercisesSource(ExerciseService(_goodLlm(acceptAnyWord: true)), MemoryStore());
      final first = await source.pregenerate({'en': bank}, DateTime.utc(2026, 1, 1));
      expect(first, hasLength(3));
      final again = await source.pregenerate({'en': bank}, DateTime.utc(2026, 1, 1));
      expect(again.every((l) => l.endsWith('ready')), isTrue, reason: again.join('\n'));
    });

    test('a failing exercise surfaces its own error, not a wrapper', () async {
      final llm = FakeLlm({
        'misuse': [
          {'ok': <String>[], 'bad': '', 'why': ''}
        ],
        'odd_one_out': [
          {'syn': ['gilt'], 'impostor': 'aural', 'why': 'x'}
        ],
        'theme': [
          {'theme': 'a late train', 'example': 'The aureate lamps glowed.'}
        ],
      });
      await expectLater(ExerciseService(llm).daily(word), throwsA(isA<ContractViolation>()));
    });

    test('store ids are short, safe and stable', () {
      final id = documentId('fr', 'à la volée');
      expect(id, matches(RegExp(r'^[a-z]{2}_[0-9a-f]{16}$')));
      expect(documentId('fr', 'à la volée'), id);
      expect(documentId('fr', 'à la volee'), isNot(id));
    });
  });

  group('checks without the model', () {
    test('handing back a seen sentence fails locally', () async {
      final llm = FakeLlm({});
      final g = await ExerciseService(llm).grade(word, 'a late train', 'The aureate lamps of the late train glowed softly.',
          avoid: ['The aureate lamps of the late train glowed.']);
      expect(g.passed, isFalse);
      expect(llm.calls, isEmpty);
    });

    test('the same sentence is graded once', () async {
      final llm = FakeLlm({
        'grade': [
          {'fail': <String>[], 'note': 'Good.'}
        ]
      });
      final service = ExerciseService(llm);
      await service.grade(word, 'a late train', 'Her aureate scarf caught the light on the platform.');
      await service.grade(word, 'a late train', '  her aureate scarf caught the light on the platform!');
      expect(llm.calls, hasLength(1));
    });
  });
}

/// Valid replies for every daily task.
FakeLlm _goodLlm({bool acceptAnyWord = false}) => _MultiWordLlm(acceptAnyWord);

class _MultiWordLlm extends FakeLlm {
  _MultiWordLlm(this.anyWord) : super({});
  final bool anyWord;

  @override
  Future<Map<String, dynamic>> complete(LlmRequest r) async {
    calls.add(r);
    final w = RegExp(r'word: (\S+)').firstMatch(r.user)!.group(1)!;
    return switch (r.schemaName) {
      'misuse' => {
          'ok': ['The $w light of dusk filled the old nave.', 'Her $w prose wearied the critics quickly.'],
          'bad': 'She ${w}ed the frame with cheap paint.',
          'why': 'Not a verb.',
        },
      'odd_one_out' => {
          'syn': ['shining', 'gleaming', 'lustrous'].take(int.parse(RegExp(r'needed: (\d)').firstMatch(r.user)!.group(1)!)).toList(),
          'impostor': 'aural',
          'why': 'About hearing.',
        },
      _ => {'theme': 'a late train', 'example': 'The $w lamps of the late train glowed.'},
    };
  }
}
