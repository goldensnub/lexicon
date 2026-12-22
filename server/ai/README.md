# Lexichroma AI

Provider-agnostic (Groq by default). The model/server and server/app contracts are in [CONTRACT.md](CONTRACT.md).

Live AI for the daily sitting and the weekly finale. One Dart package, used two ways:
- as an **Appwrite Function** (`lib/main.dart`), which keeps the model key off the phone;
- as a **prompt test harness** (`bin/try_prompts.dart`) to judge the exercises on real words.

## Exercises

| Endpoint | Body | Returns |
|---|---|---|
| `POST /daily` | `{lang, word}` | spot the misuse (3 sentences, `answer` = the wrong one), odd one out (4 options, `answer` = the impostor), a theme + hidden model sentence |
| `POST /grade` | `{lang, word, theme, sentence}` | `passed`, `checks` (word, meaning, grammar, theme), a `note` |
| `POST /caption` | `{lang, words, paintingTitle, medium, caption}` | `passed`, `checks`, `note`, the `word` used |

Rules that live in code, not in the model:
- every generated exercise is validated (counts, exactly one wrong answer, the word really appears) and regenerated up to 3 times;
- `passed` is computed from the criteria, never taken from the model's own verdict;
- obvious misses (word absent, too short, too long) are answered locally without an API call;
- word data comes from `data/`, never from the request, so a client can't change the shared daily exercises;
- the user's sentence is passed as quoted data inside tags, and the prompt tells the model to ignore instructions in it.

The weekly revision quiz (quote, match, your own sentences) needs no AI: the app builds it from the week's words.

## Trying the prompts

1. Create a free key at console.groq.com and save it in `server/ai/.groq_key` (one line, git-ignored).
2. Run:

```bash
cd server/ai
dart run bin/sync_words.dart              # copy the word pools into data/
dart run bin/try_prompts.dart             # 10 EN + 10 FR words → reports/*.md
dart run bin/try_prompts.dart --lang fr --model llama-3.3-70b-versatile   # compare a model
dart run bin/show_prompts.dart fr égrégore   # print exactly what the model receives
```

The report shows every exercise and checks the grader against labels it should agree with (the model sentence must pass, the misuse must fail on meaning).

## Deploying (not done yet)

Appwrite Function, Dart runtime, entrypoint `lib/main.dart`. Run `dart run bin/sync_words.dart` first so `data/` is bundled.

1. **Variables:** `LLM_API_KEY` (or `GROQ_API_KEY`). Optional: `LLM_MODELS` (Groq models in fallback order, default `openai/gpt-oss-120b,openai/gpt-oss-20b`), `LLM_BASE_URL` (another OpenAI-compatible provider).
2. **Exercise store:** a collection with string attributes `lang` (2), `word` (100), `exercises` (16000). Set `EXERCISES_DATABASE_ID` and `EXERCISES_COLLECTION_ID`; give the function `documents.read` and `documents.write` scopes (or set `APPWRITE_API_KEY`). Without them the store falls back to memory.
3. **Schedule:** cron `0 2 * * *` (daily, 02:00 UTC). A scheduled run prepares the daily words of today and the next 2 days in both languages, so no user waits for generation and the morning rush only spends quota on grading. Failed words are retried the next night, or generated on demand.

## Staying inside the free quota

Groq's free tier counts tokens per minute and per day, across the whole account. What we do about it:

| | How |
|---|---|
| Exercises made once per word | Stored by language + word; reused whenever the word comes back (daily or someone's bonus). Concurrent requests share one generation. |
| Prepared at night | The schedule above; mornings only cost grading. |
| A second model when the first is full | `FallbackClient`: Groq quotas are per model, so the 20b model takes over at once on a 429 or 5xx, without waiting. |
| Spread-out reminders (app) | Each install's reminder fires 0–14 min after the chosen time (`reminderSpread`), so users don't all arrive in the same minute. |
| No call for obvious misses | Word missing, under 5 words, over 280 characters, mostly a copy of the dictionary example, a definition or the model sentence, or the exact same sentence graded before. |
| Low reasoning, short inputs | gpt-oss runs with `reasoning_effort: low`; the dictionary example is capped at 40 words; etymology is sent only where used, and dropped when garbled. |

Still to do before real users:
- a per-user daily limit (needs an anonymous Appwrite session in the app);
- the app side: the sitting screens and the weekly quiz.
