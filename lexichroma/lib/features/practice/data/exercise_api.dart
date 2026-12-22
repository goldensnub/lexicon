import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import '../../words/data/word_pools.dart';
import '../../words/domain/word_entry.dart';
import '../domain/exercises.dart';

/// Where the daily exercises and the grading come from.
abstract interface class ExerciseApi {
  /// Whether answers are judged by the live AI (false: offline stand-in rules).
  bool get live;

  Future<DailyExercises> daily(WordEntry word);
  Future<Grade> grade(WordEntry word, {required String theme, required String sentence});
  Future<Grade> caption(WordLang lang, List<String> words,
      {required String paintingTitle, required String medium, required String caption});
}

class ExerciseApiException implements Exception {
  ExerciseApiException(this.status, this.error);
  final int status;
  final String error;

  /// The AI is out of quota for now; trying again later works.
  bool get busy => status == 503;

  @override
  String toString() => 'exercise api $status: $error';
}

/// The Appwrite function in server/ai (POST /daily, /grade, /caption).
class HttpExerciseApi implements ExerciseApi {
  HttpExerciseApi(this.baseUrl, {http.Client? client}) : _http = client ?? http.Client();
  final String baseUrl;
  final http.Client _http;

  @override
  bool get live => true;

  Future<Map<String, dynamic>> _post(String path, Map<String, Object?> body) async {
    final res = await _http
        .post(Uri.parse('$baseUrl$path'), headers: {'Content-Type': 'application/json'}, body: jsonEncode(body))
        .timeout(const Duration(seconds: 40));
    final json = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    if (res.statusCode != 200) throw ExerciseApiException(res.statusCode, '${json['error']}');
    return json;
  }

  @override
  Future<DailyExercises> daily(WordEntry w) async =>
      DailyExercises.fromJson(await _post('/daily', {'lang': w.lang.name, 'word': w.word}));

  @override
  Future<Grade> grade(WordEntry w, {required String theme, required String sentence}) async =>
      Grade.fromJson(await _post('/grade', {'lang': w.lang.name, 'word': w.word, 'theme': theme, 'sentence': sentence}));

  @override
  Future<Grade> caption(WordLang lang, List<String> words,
          {required String paintingTitle, required String medium, required String caption}) async =>
      Grade.fromJson(await _post('/caption', {
        'lang': lang.name,
        'words': words,
        'paintingTitle': paintingTitle,
        'medium': medium,
        'caption': caption,
      }));
}

/// Offline stand-in until the server is deployed: builds the exercises from
/// the dictionary data and grades with the server's local rules only.
/// - misuse: the word's own dictionary examples are right; the wrong one is
///   another word's example with this word swapped in;
/// - odd one out: dictionary synonyms (or the word's own definitions when it
///   has too few) plus another word's as the impostor;
/// - grading: the word is there, it's a real sentence, not a copy. Meaning
///   and theme can't be judged without the AI, so they pass.
class LocalExerciseApi implements ExerciseApi {
  LocalExerciseApi(this.pools);
  final Future<WordPools> Function(WordLang) pools;

  @override
  bool get live => false;

  static int _seed(String s) => s.codeUnits.fold(17, (h, c) => (h * 31 + c) & 0x7fffffff);

  @override
  Future<DailyExercises> daily(WordEntry w) async {
    final rnd = Random(_seed(w.word));
    final pool = await pools(w.lang);
    final others = [...pool.daily, for (final t in pool.bonusByTier.values) ...t]..removeWhere((o) => o.word == w.word);
    final fr = w.lang == WordLang.fr;

    // Spot the misuse.
    final examples = [
      for (final m in w.meanings)
        for (final s in m.senses)
          for (final e in s.examples)
            if (e.text.split(' ').length <= 40 && mentionsWord(e.text, w.word)) e.text,
    ].take(2).toList();
    WordEntry? donor;
    String? wrong;
    for (var i = 0; i < 200 && wrong == null; i++) {
      final o = others[rnd.nextInt(others.length)];
      if (o.primaryPos != w.primaryPos) continue;
      final ex = o.meanings.expand((m) => m.senses).expand((s) => s.examples).map((e) => e.text).where((t) => t.split(' ').length <= 30);
      for (final t in ex) {
        final swapped = blankOut(t, o.word, blank: w.word);
        if (swapped != null) {
          (donor, wrong) = (o, swapped);
          break;
        }
      }
    }
    final sentences = [...examples, ?wrong]..shuffle(rnd);
    final misuse = MisuseExercise(
      sentences: sentences,
      answer: wrong == null ? -1 : sentences.indexOf(wrong),
      why: donor == null
          ? ''
          : fr
              ? 'Ici, « ${w.word} » remplace « ${donor.word} » : ${_short(donor.shortGloss)}'
              : 'Here “${w.word}” stands in for “${donor.word}”: ${_short(donor.shortGloss)}',
    );

    // Odd one out.
    final syns = w.allSynonyms.where((s) => !mentionsWord(s, w.word) && s.split(' ').length <= 3).take(3).toList();
    final useSyns = syns.length >= 2;
    final fits = useSyns ? syns : [for (final m in w.meanings) for (final s in m.senses) _short(s.gloss)].take(2).toList();
    final impostorWord = others.firstWhere((o) => useSyns ? o.allSynonyms.isNotEmpty : true, orElse: () => others.first);
    final impostor = useSyns ? impostorWord.allSynonyms.first : _short(impostorWord.shortGloss);
    final options = [...fits, impostor]..shuffle(rnd);
    final odd = OddOneOutExercise(
      options: options,
      answer: options.indexOf(impostor),
      why: fr
          ? '« $impostor » se rapporte à « ${impostorWord.word} », pas à « ${w.word} ».'
          : '“$impostor” belongs with “${impostorWord.word}”, not “${w.word}”.',
    );

    final themes = fr ? _themesFr : _themesEn;
    return DailyExercises(
      misuse: misuse,
      oddOneOut: odd,
      theme: ThemePrompt(theme: themes[rnd.nextInt(themes.length)], example: examples.firstOrNull ?? ''),
    );
  }

  @override
  Future<Grade> grade(WordEntry w, {required String theme, required String sentence}) async {
    final s = sentence.trim();
    final fr = w.lang == WordLang.fr;
    final hasWord = mentionsWord(s, w.word);
    final long = s.split(RegExp(r'\s+')).length >= 5 && s.length <= 280;
    final copied = w.meanings.expand((m) => m.senses).expand((x) => [x.gloss, ...x.examples.map((e) => e.text)]).any((o) => _similar(s, o));
    final note = !hasWord
        ? (fr ? 'Ta phrase doit contenir « ${w.word} ».' : 'Your sentence needs to use “${w.word}”.')
        : !long
            ? (fr ? 'Une vraie phrase, de cinq mots ou plus.' : 'A real sentence, five words or more.')
            : copied
                ? (fr ? 'C’est presque l’exemple du dictionnaire : écris la tienne.' : 'That’s close to the dictionary example: write your own.')
                : (fr
                    ? 'Vérifié hors ligne : le mot y est et c’est une vraie phrase. Le sens sera jugé par l’IA une fois le serveur en ligne.'
                    : 'Checked offline: the word is there and it’s a real sentence. Meaning will be judged by the AI once the server is live.');
    final ok = hasWord && long && !copied;
    return Grade(checks: {'word': hasWord, 'meaning': ok, 'grammar': ok, 'theme': ok}, note: note);
  }

  @override
  Future<Grade> caption(WordLang lang, List<String> words,
      {required String paintingTitle, required String medium, required String caption}) async {
    final c = caption.trim();
    final used = words.where((w) => mentionsWord(c, w)).firstOrNull;
    final ok = used != null && c.split(RegExp(r'\s+')).length >= 4 && c.length <= 280;
    final fr = lang == WordLang.fr;
    return Grade(
      checks: {'word': used != null, 'meaning': ok, 'painting': ok},
      word: used,
      note: used == null
          ? (fr ? 'Utilise un des mots de la semaine.' : 'Use one of this week’s words.')
          : ok
              ? (fr ? 'Belle légende.' : 'A fine caption.')
              : (fr ? 'Un peu plus : une vraie phrase.' : 'A little more: a real sentence.'),
    );
  }

  static String _short(String s, [int words = 12]) {
    final t = s.split(' ');
    return t.length <= words ? s : '${t.take(words).join(' ')}…';
  }

  static bool _similar(String a, String b) {
    Set<String> tokens(String s) => fold(s).split(RegExp(r'[^a-z0-9]+')).where((t) => t.length > 1).toSet();
    final x = tokens(a), y = tokens(b);
    return x.isNotEmpty && x.intersection(y).length / x.union(y).length >= 0.6;
  }

  static const _themesEn = [
    'a crowded night bus', 'your grandmother’s kitchen', 'the first snow of the year', 'a job interview',
    'a museum on a rainy day', 'an old letter found in a book', 'a market at dawn', 'a long train journey',
    'a power cut at dinner', 'the last day of summer', 'a noisy café', 'a garden after a storm',
  ];
  static const _themesFr = [
    'un bus de nuit bondé', 'la cuisine de ta grand-mère', 'la première neige de l’année', 'un entretien d’embauche',
    'un musée un jour de pluie', 'une vieille lettre dans un livre', 'un marché à l’aube', 'un long voyage en train',
    'une panne de courant au dîner', 'le dernier jour de l’été', 'un café bruyant', 'un jardin après l’orage',
  ];
}
