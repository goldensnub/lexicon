# AI contract

Two contracts, kept apart on purpose:

1. **Model → server** (`lib/src/tasks.dart`): what the model must return. As small as possible.
2. **Server → app** (`lib/src/exercises.dart`): the finished exercises. Built in code.

The model never decides answer keys, ordering, pass/fail or ids. It only writes what code can't: sentences, words, short notes.

## Swapping the model

Everything goes through one interface:

```dart
abstract interface class LlmClient {
  Future<Map<String, dynamic>> complete(LlmRequest request); // system, user, schema, temperature, maxTokens
}
```

`OpenAiCompatibleClient` covers Groq, OpenRouter, Cerebras, Mistral, Gemini's OpenAI endpoint and a local Ollama: change `LLM_BASE_URL`, `LLM_MODEL`, `LLM_API_KEY`. A provider with its own API needs only a new `LlmClient`. Tests run on a `FakeLlm`.

When the model supports it, the schema is sent as `response_format: json_schema` (strict) so the provider enforces it. Either way the schema is also written in the system prompt, and every reply is parsed and validated by the task. A reply that breaks the contract is retried up to 3 times, then the call fails with `ContractViolation` (the server answers 502).

## Prompt layout

- **System prompt** = shared preamble + task rules + output schema. Fixed per task and language (cache-friendly).
- **User message** = data only: the word block, then the task's inputs. User-written text is wrapped in tags with `<` and `>` removed, and the rules say to ignore instructions inside it.

Shared preamble (`{L}` = English or French):

> You write vocabulary exercises for adult native speakers of {L} who read widely. Everything you write is natural, idiomatic {L}. Reply with one JSON object matching the output schema, and nothing else. Keep every string as short as the task allows.

Word block:

```
word: aureate
definitions:
1. (adj) Golden; gilded.
dictionary example: …
etymology: …
```

Print the exact prompts for any word: `dart run bin/show_prompts.dart fr égrégore`.

## 1. Model → server

| Task | Model returns | Code adds / checks |
|---|---|---|
| `misuse` | `{"ok": [s, s], "bad": s, "why": s}` | exactly 2 ok; every sentence contains the word; ≤ 40 words. Shuffles the 3 and records which is wrong. |
| `odd_one_out` | `{"syn": [n words], "impostor": w, "why": s}` | Picks up to 3 synonyms from Wiktionary first and asks only for the missing `n`; checks the count, no repeats, no form of the word, ≤ 3 words each. Shuffles and records the impostor. |
| `theme` | `{"theme": s, "example": s}` | theme ≤ 9 words; example contains the word. |
| `grade` | `{"fail": ["meaning" \| "grammar" \| "theme"], "note": s}` | Checked **before** any call: word present, length, not a copy of a seen sentence, not graded already. Pass = no failures. Unknown codes break the contract. |
| `caption` | `{"fail": ["meaning" \| "painting"], "note": s}` | Which week's word was used is found in code. Pass = no failures. |

Output per call is a few dozen tokens: no keys like `correct: true`, no glosses for the right answers, no verdict field.

## 2. Server → app

`POST /daily {lang, word}`

```json
{
  "misuse":    {"sentences": ["…", "…", "…"], "answer": 2, "why": "…"},
  "oddOneOut": {"options": ["…", "…", "…", "…"], "answer": 0, "why": "…"},
  "theme":     {"theme": "a late train", "example": "…"}
}
```

`answer` is the index of the wrong sentence / the impostor. `example` is shown only after the user's own attempt. Same word on the same day → same exercises and order for everyone (cached per day, deterministic shuffle).

`POST /grade {lang, word, theme, sentence}`

```json
{"passed": false, "checks": {"word": true, "meaning": false, "grammar": true, "theme": true}, "note": "…"}
```

`POST /caption {lang, words, paintingTitle, medium, caption}`

```json
{"passed": true, "checks": {"word": true, "meaning": true, "painting": true}, "note": "…", "word": "aureate"}
```

Errors: `400` bad request, `404` unknown word, `502` model or store unavailable, or contract broken after retries, `503` every model rate-limited.

Daily exercises depend only on the word: they're stored per language + word and the same for everyone, every time the word comes up.
