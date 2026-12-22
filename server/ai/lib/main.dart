import 'dart:convert';
import 'dart:io';

import 'lexichroma_ai.dart';

/// Appwrite Function entry point (Dart runtime). The app calls it with a JSON
/// body; the model key lives only in the function's variables.
///
///   POST /daily    {lang, word}                         → the 3 exercises
///   POST /grade    {lang, word, theme, sentence}        → Grade
///   POST /caption  {lang, words: [...], paintingTitle, medium, caption} → Grade
///   schedule       (nightly cron)                       → prepares the next days' daily words
///
/// Variables:
///   LLM_API_KEY (or GROQ_API_KEY)   required
///   LLM_MODELS                      Groq models in fallback order (default gpt-oss-120b, gpt-oss-20b)
///   LLM_BASE_URL                    another OpenAI-compatible provider instead of Groq (uses the first model)
///   EXERCISES_DATABASE_ID, EXERCISES_COLLECTION_ID   persistent store (else in memory)
///   APPWRITE_API_KEY                for the store, if the runtime doesn't pass a dynamic key
///
/// Word data comes from the bundled data/ copy, never from the request, so a
/// client can't make the shared daily exercises say something else.
final _banks = <String, WordBank>{};
DailyExercisesSource? _source;

WordBank _bank(String lang) => _banks[lang] ??= WordBank.load('data', lang);

DailyExercisesSource _init(dynamic context, Map<String, String> env) {
  final key = env['LLM_API_KEY'] ?? env['GROQ_API_KEY'];
  if (key == null || key.isEmpty) throw StateError('LLM_API_KEY is not set');
  final models = (env['LLM_MODELS'] ?? 'openai/gpt-oss-120b,openai/gpt-oss-20b').split(',').map((m) => m.trim()).toList();
  final base = env['LLM_BASE_URL'];
  final LlmClient llm = base == null
      ? FallbackClient.groq(apiKey: key, models: models)
      : OpenAiCompatibleClient(baseUrl: base, apiKey: key, model: models.first);

  final db = env['EXERCISES_DATABASE_ID'], collection = env['EXERCISES_COLLECTION_ID'];
  String? header(String name) {
    try {
      return (context.req.headers as Map)[name] as String?;
    } catch (_) {
      return null;
    }
  }

  final appwriteKey = env['APPWRITE_API_KEY'] ?? header('x-appwrite-key');
  final ExerciseStore store = db != null && collection != null && appwriteKey != null
      ? AppwriteStore(
          endpoint: env['APPWRITE_FUNCTION_API_ENDPOINT'] ?? 'https://cloud.appwrite.io/v1',
          projectId: env['APPWRITE_FUNCTION_PROJECT_ID'] ?? '',
          apiKey: appwriteKey,
          databaseId: db,
          collectionId: collection,
        )
      : MemoryStore();
  return DailyExercisesSource(ExerciseService(llm), store);
}

Future<dynamic> main(final context) async {
  final DailyExercisesSource source;
  try {
    source = _source ??= _init(context, Platform.environment);
  } on StateError catch (e) {
    context.error(e.message);
    return context.res.json({'error': 'not configured'}, 500);
  }

  // Nightly cron (Appwrite marks scheduled runs with this header).
  String? trigger;
  try {
    trigger = (context.req.headers as Map)['x-appwrite-trigger'] as String?;
  } catch (_) {}
  if (trigger == 'schedule') {
    final log = await source.pregenerate({for (final l in ['en', 'fr']) l: _bank(l)}, DateTime.now().toUtc());
    context.log(log.join('\n'));
    return context.res.json({'prepared': log});
  }

  Map<String, dynamic> body;
  try {
    final raw = context.req.bodyText as String;
    body = raw.isEmpty ? {} : jsonDecode(raw) as Map<String, dynamic>;
  } catch (_) {
    return context.res.json({'error': 'bad json'}, 400);
  }
  final lang = body['lang'];
  if (lang != 'en' && lang != 'fr') return context.res.json({'error': 'bad lang'}, 400);
  final bank = _bank(lang as String);
  Word? word(Object? w) => w is String ? bank[w] : null;

  try {
    switch (context.req.path as String) {
      case '/daily':
        final w = word(body['word']);
        if (w == null) return context.res.json({'error': 'unknown word'}, 404);
        return context.res.json(await source.get(w));
      case '/grade':
        final w = word(body['word']);
        final theme = body['theme'], sentence = body['sentence'];
        if (w == null || theme is! String || sentence is! String) return context.res.json({'error': 'bad request'}, 400);
        // The model sentence was shown after the first attempt: don't accept it back.
        final example = ((await source.peek(w))?['theme'] as Map?)?['example'];
        final grade = await source.service.grade(w, theme, sentence, avoid: [if (example is String) example]);
        return context.res.json(grade.toJson());
      case '/caption':
        final words = [for (final x in (body['words'] as List? ?? const [])) ?word(x)];
        final title = body['paintingTitle'], medium = body['medium'], caption = body['caption'];
        if (words.isEmpty || title is! String || medium is! String || caption is! String) {
          return context.res.json({'error': 'bad request'}, 400);
        }
        final grade = await source.service.caption(words, title: title, medium: medium, caption: caption);
        return context.res.json(grade.toJson());
      default:
        return context.res.json({'error': 'not found'}, 404);
    }
  } on LlmException catch (e) {
    context.error(e.toString());
    return context.res.json({'error': e.rateLimited ? 'busy' : 'ai unavailable'}, e.rateLimited ? 503 : 502);
  } on ContractViolation catch (e) {
    context.error(e.toString());
    return context.res.json({'error': 'generation failed'}, 502);
  } on StoreException catch (e) {
    context.error(e.toString());
    return context.res.json({'error': 'store unavailable'}, 502);
  }
}
