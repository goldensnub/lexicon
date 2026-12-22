import 'package:lexichroma_ai/lexichroma_ai.dart';
import 'package:test/test.dart';

void main() {
  test('finds a word and its inflections, accents folded', () {
    expect(mentionsWord('The prose was aureately overwrought.', 'aureate'), isTrue);
    expect(mentionsWord('Des eaux céruléennes.', 'céruléen'), isTrue);
    expect(mentionsWord("Ils ont nourri l'égrégore du groupe.", 'égrégore'), isTrue);
    expect(mentionsWord('They rewilded the valley.', 'rewild'), isTrue);
    expect(mentionsWord('Une pensée à la volée.', 'à la volée'), isTrue);
  });

  test('does not match other words', () {
    expect(mentionsWord('A golden sunset.', 'aureate'), isFalse);
    expect(mentionsWord('The woods were dark.', 'woad'), isFalse);
  });

  test('garbled etymologies are recognised, real ones kept', () {
    expect(usableEtymology('Latin re-der. Old French re-bor. From re- + wild.'), isFalse);
    expect(usableEtymology('Ancient Greek φίλος (phílos)bor. Latin -philalbor.'), isFalse);
    expect(usableEtymology('From Latin aureus (“golden”), from aurum (“gold”).'), isTrue);
    expect(usableEtymology('Borrowed from Old French bordure.'), isTrue);
  });

  test('loads the curated pools', () {
    final bank = WordBank.load('data', 'en');
    expect(bank.daily, isNotEmpty);
    final w = bank.daily.first;
    expect(bank[w.word], isNotNull);
    expect(w.describe(), contains('1.'));
  });
}
