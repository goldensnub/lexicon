import 'dart:convert';

import 'package:http/http.dart' as http;

/// What the exercises need from a model: one JSON object matching a schema.
/// Everything provider-specific lives behind this interface.
abstract interface class LlmClient {
  String get name;
  Future<Map<String, dynamic>> complete(LlmRequest request);
}

class LlmRequest {
  const LlmRequest({
    required this.system,
    required this.user,
    required this.schemaName,
    required this.schema,
    this.temperature = 0.7,
    this.maxTokens = 1000,
  });

  final String system;
  final String user;
  final String schemaName;

  /// JSON Schema of the expected reply (strict subset: objects list every
  /// property as required and forbid extra ones).
  final Map<String, Object> schema;
  final double temperature;

  /// A ceiling, not a cost: only generated tokens (reasoning included) count.
  final int maxTokens;
}

class LlmException implements Exception {
  LlmException(this.status, this.body);
  final int status;
  final String body;

  bool get rateLimited => status == 429;

  /// Worth trying another model: out of quota, or the provider is struggling.
  bool get tryElsewhere => rateLimited || status >= 500;

  @override
  String toString() => 'LLM $status: $body';
}

/// Any OpenAI-compatible chat endpoint: Groq, OpenRouter, Cerebras, Mistral,
/// Gemini's OpenAI endpoint, a local Ollama… Swap providers by changing the
/// base URL, key and model.
class OpenAiCompatibleClient implements LlmClient {
  OpenAiCompatibleClient({
    required this.baseUrl,
    required this.apiKey,
    required this.model,
    this.structuredOutputs = true,
    this.extraBody = const {},
    this.rateLimitWaits = 3,
    http.Client? httpClient,
  }) : _http = httpClient ?? http.Client();

  /// gpt-oss models reason before answering, and reasoning tokens count as
  /// output (against max tokens and the free daily budget): keep it low.
  factory OpenAiCompatibleClient.groq({required String apiKey, String model = 'openai/gpt-oss-120b', int rateLimitWaits = 3}) =>
      OpenAiCompatibleClient(
        baseUrl: 'https://api.groq.com/openai/v1',
        apiKey: apiKey,
        model: model,
        rateLimitWaits: rateLimitWaits,
        extraBody: model.startsWith('openai/gpt-oss') ? const {'reasoning_effort': 'low'} : const {},
      );

  /// How many times to wait out a 429 before giving up. 0 when a fallback
  /// model follows: switching is faster than waiting.
  final int rateLimitWaits;

  final String baseUrl;
  final String apiKey;
  final String model;

  /// Ask the server to enforce the schema (`json_schema`, strict). Turned off
  /// automatically if the model rejects it; the schema is also in the system
  /// prompt and the reply is validated either way.
  bool structuredOutputs;

  /// Provider-specific request fields (e.g. reasoning effort).
  final Map<String, Object> extraBody;
  final http.Client _http;

  @override
  String get name => model;

  @override
  Future<Map<String, dynamic>> complete(LlmRequest r) async {
    for (var attempt = 0;; attempt++) {
      final res = await _http.post(
        Uri.parse('$baseUrl/chat/completions'),
        headers: {'Authorization': 'Bearer $apiKey', 'Content-Type': 'application/json'},
        body: jsonEncode({
          ...extraBody,
          'model': model,
          'temperature': r.temperature,
          'max_completion_tokens': r.maxTokens,
          'response_format': structuredOutputs
              ? {
                  'type': 'json_schema',
                  'json_schema': {'name': r.schemaName, 'strict': true, 'schema': r.schema},
                }
              : {'type': 'json_object'},
          'messages': [
            {'role': 'system', 'content': r.system},
            {'role': 'user', 'content': r.user},
          ],
        }),
      );
      final text = utf8.decode(res.bodyBytes);
      if (res.statusCode == 400 && structuredOutputs && text.contains('json_schema')) {
        structuredOutputs = false; // this model can't enforce schemas: validate locally only
        continue;
      }
      if (res.statusCode == 429 && attempt < rateLimitWaits) {
        final wait = double.tryParse(res.headers['retry-after'] ?? '') ?? 2.0 * (attempt + 1);
        await Future<void>.delayed(Duration(milliseconds: (wait * 1000).round()));
        continue;
      }
      if (res.statusCode != 200) throw LlmException(res.statusCode, text);
      final body = jsonDecode(text) as Map<String, dynamic>;
      final content = ((body['choices'] as List).first as Map)['message']['content'] as String? ?? '';
      return jsonDecode(content) as Map<String, dynamic>; // FormatException → caller retries
    }
  }

  void close() => _http.close();
}

/// Tries each client in order, moving on when one is rate-limited or down.
/// On Groq every model has its own quota, so one key with two models gives
/// two budgets.
class FallbackClient implements LlmClient {
  FallbackClient(this.clients) : assert(clients.isNotEmpty);
  final List<LlmClient> clients;

  /// Groq models in order; all but the last switch at once instead of waiting.
  factory FallbackClient.groq({required String apiKey, required List<String> models}) => FallbackClient([
        for (final (i, m) in models.indexed)
          OpenAiCompatibleClient.groq(apiKey: apiKey, model: m, rateLimitWaits: i == models.length - 1 ? 3 : 0),
      ]);

  @override
  String get name => clients.map((c) => c.name).join(' → ');

  @override
  Future<Map<String, dynamic>> complete(LlmRequest request) async {
    for (final (i, c) in clients.indexed) {
      try {
        return await c.complete(request);
      } on LlmException catch (e) {
        if (!e.tryElsewhere || i == clients.length - 1) rethrow;
      }
    }
    throw StateError('unreachable');
  }
}
