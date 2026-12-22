/// The word model, mirroring the JSON written by tools/curate_words/curate.py.
///
/// A word belongs to exactly one language track (English words carry English
/// definitions, French words French ones); the two are never translations.
library;

enum WordLang {
  en,
  fr;

  static WordLang parse(String code) => code == 'fr' ? fr : en;
}

/// Difficulty tier from the curation script, shown as a pigment-stone rarity.
enum Rarity {
  literate(1, 'Malachite'),
  rare(2, 'Cinnabar'),
  deepCut(3, 'Lapis');

  const Rarity(this.tier, this.stone);
  final int tier;
  final String stone;

  static Rarity ofTier(int tier) =>
      Rarity.values.firstWhere((r) => r.tier == tier, orElse: () => rare);
}

class Pronunciation {
  const Pronunciation({required this.ipa, this.region});
  final String ipa;
  final String? region;

  factory Pronunciation.fromJson(Map<String, dynamic> j) =>
      Pronunciation(ipa: j['ipa'] as String, region: j['region'] as String?);
}

class AudioClip {
  const AudioClip({required this.url, this.region});
  final String url;
  final String? region;

  factory AudioClip.fromJson(Map<String, dynamic> j) =>
      AudioClip(url: j['url'] as String, region: j['region'] as String?);
}

class Example {
  const Example({required this.text, this.ref});
  final String text;

  /// Author / work for literary quotations, null for plain examples.
  final String? ref;

  factory Example.fromJson(Map<String, dynamic> j) =>
      Example(text: j['text'] as String, ref: j['ref'] as String?);
}

class Sense {
  const Sense({
    required this.gloss,
    this.examples = const [],
    this.labels = const [],
    this.synonyms = const [],
  });
  final String gloss;
  final List<Example> examples;

  /// Register labels kept by curation, e.g. "literary", "littéraire", "rare".
  final List<String> labels;
  final List<String> synonyms;

  factory Sense.fromJson(Map<String, dynamic> j) => Sense(
        gloss: j['gloss'] as String,
        examples: _list(j['examples']).map(Example.fromJson).toList(),
        labels: _strings(j['labels']),
        synonyms: _strings(j['synonyms']),
      );
}

/// A part-of-speech group of senses.
class Meaning {
  const Meaning({required this.pos, required this.senses});
  final String pos; // noun | verb | adj | adv
  final List<Sense> senses;

  factory Meaning.fromJson(Map<String, dynamic> j) => Meaning(
        pos: j['pos'] as String,
        senses: _list(j['senses']).map(Sense.fromJson).toList(),
      );
}

class WordEntry {
  const WordEntry({
    required this.word,
    required this.lang,
    required this.rarity,
    required this.meanings,
    this.ipa = const [],
    this.audio = const [],
    this.etymology,
    this.synonyms = const [],
    this.antonyms = const [],
    this.source,
  });

  final String word;
  final WordLang lang;
  final Rarity rarity;
  final List<Pronunciation> ipa;
  final List<AudioClip> audio;
  final String? etymology;
  final List<Meaning> meanings;
  final List<String> synonyms;
  final List<String> antonyms;

  /// Wiktionary page, for CC BY-SA attribution.
  final String? source;

  String get primaryPos => meanings.first.pos;
  String get shortGloss => meanings.first.senses.first.gloss;

  /// All synonyms, entry level first, de-duplicated.
  List<String> get allSynonyms => {
        ...synonyms,
        for (final m in meanings)
          for (final s in m.senses) ...s.synonyms,
      }.where((s) => s != word).toList();

  factory WordEntry.fromJson(Map<String, dynamic> j) => WordEntry(
        word: j['word'] as String,
        lang: WordLang.parse(j['lang'] as String),
        rarity: Rarity.ofTier((j['tier'] as num?)?.toInt() ?? 2),
        ipa: _list(j['ipa']).map(Pronunciation.fromJson).toList(),
        audio: _list(j['audio']).map(AudioClip.fromJson).toList(),
        etymology: j['etymology'] as String?,
        meanings: _list(j['meanings']).map(Meaning.fromJson).toList(),
        synonyms: _strings(j['synonyms']),
        antonyms: _strings(j['antonyms']),
        source: j['source'] as String?,
      );
}

List<Map<String, dynamic>> _list(Object? v) =>
    (v as List? ?? const []).cast<Map<String, dynamic>>();

List<String> _strings(Object? v) => (v as List? ?? const []).cast<String>();
