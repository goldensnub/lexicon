import 'dart:convert';

import 'package:http/http.dart' as http;

/// Where generated daily exercises are kept. Exercises depend only on the
/// word, so they're keyed by language + word and reused by everyone, every
/// time the word comes up (as a daily word or someone's bonus).
abstract interface class ExerciseStore {
  Future<Map<String, dynamic>?> get(String lang, String word);
  Future<void> put(String lang, String word, Map<String, dynamic> exercises);
}

/// Lost on cold start; fine for local runs and tests.
class MemoryStore implements ExerciseStore {
  final _items = <String, Map<String, dynamic>>{};

  @override
  Future<Map<String, dynamic>?> get(String lang, String word) async => _items['$lang:$word'];

  @override
  Future<void> put(String lang, String word, Map<String, dynamic> exercises) async => _items['$lang:$word'] = exercises;
}

/// An Appwrite collection with string attributes `lang` (2), `word` (100)
/// and `exercises` (16000). Uses the REST API directly (no SDK version to track).
class AppwriteStore implements ExerciseStore {
  AppwriteStore({
    required this.endpoint,
    required this.projectId,
    required this.apiKey,
    required this.databaseId,
    required this.collectionId,
    http.Client? httpClient,
  }) : _http = httpClient ?? http.Client();

  final String endpoint;
  final String projectId;
  final String apiKey;
  final String databaseId;
  final String collectionId;
  final http.Client _http;

  Map<String, String> get _headers =>
      {'X-Appwrite-Project': projectId, 'X-Appwrite-Key': apiKey, 'Content-Type': 'application/json'};

  String get _documents => '$endpoint/databases/$databaseId/collections/$collectionId/documents';

  @override
  Future<Map<String, dynamic>?> get(String lang, String word) async {
    final res = await _http.get(Uri.parse('$_documents/${documentId(lang, word)}'), headers: _headers);
    if (res.statusCode == 404) return null;
    if (res.statusCode != 200) throw StoreException(res.statusCode, res.body);
    final doc = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    return jsonDecode(doc['exercises'] as String) as Map<String, dynamic>;
  }

  @override
  Future<void> put(String lang, String word, Map<String, dynamic> exercises) async {
    final res = await _http.post(
      Uri.parse(_documents),
      headers: _headers,
      body: jsonEncode({
        'documentId': documentId(lang, word),
        'data': {'lang': lang, 'word': word, 'exercises': jsonEncode(exercises)},
      }),
    );
    // 409: another instance stored it first; theirs is as good as ours.
    if (res.statusCode != 201 && res.statusCode != 409) throw StoreException(res.statusCode, res.body);
  }
}

class StoreException implements Exception {
  StoreException(this.status, this.body);
  final int status;
  final String body;

  @override
  String toString() => 'store $status: $body';
}

/// Appwrite ids are ≤ 36 chars of [a-zA-Z0-9._-]; words have accents and
/// spaces, so the id is the language plus a 64-bit FNV-1a hash of the word.
String documentId(String lang, String word) {
  var h = 0xcbf29ce484222325;
  for (final b in utf8.encode(word)) {
    h ^= b;
    h = (h * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF;
  }
  return '${lang}_${h.toUnsigned(64).toRadixString(16).padLeft(16, '0')}';
}
