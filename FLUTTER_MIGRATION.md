# Lexicon — Domain Rules & Flutter Migration Spec

> Extracted from the Expo / React Native codebase at commit `ebb679d` ("Connection to appwrite for Authentication").
> Goal: rebuild the app **to parity** in Flutter/Dart, fix what was broken on purpose rather than by accident, and leave clean seams for the next phase (personal lexicon, AI-native features).

Source files this was extracted from (everything that matters, the codebase is small):

| File | What it holds |
|---|---|
| `Lexicon/app/(tabs)/index.tsx` | **All word-of-the-day logic**: fetching, retry, caching, fallback, swipe navigation, animations |
| `Lexicon/app/auth.tsx` | Sign-in / sign-up screen |
| `Lexicon/lib/auth-context.tsx` | Auth service (Appwrite `account.create`, `createEmailPasswordSession`) |
| `Lexicon/lib/appwrite.ts` | Appwrite client config (env-driven) |
| `Lexicon/app/_layout.tsx` | Root stack + (stubbed) route guard |
| `Lexicon/app/(tabs)/_layout.tsx` | Bottom tab bar (Home / Profile) |
| `Lexicon/app/(tabs)/profile.tsx` | Placeholder |
| `Lexicon/app.json`, `package.json` | App identity, platforms, dependencies |

Legend used below: **[RULE]** = intended behaviour, port it. **[BUG]** = accidental behaviour, do *not* port. **[DECIDE]** = needs a product decision before/while porting.

---

## 1. Product snapshot (what exists today)

Lexicon is a **"word of the day"** mobile app (README: *"dispensing diurnal verbal ambrosia"*).

Working today:
- Home tab shows one English word per day: the word, its phonetic transcription, a part of speech and one definition.
- Swiping navigates through the word's parts of speech (vertical) and definitions (horizontal), with slide/fade animations.
- The day's word is cached on-device so it stays the same all day.
- An auth screen (email + password, sign-in / sign-up toggle) wired to Appwrite.

Not working / not built yet:
- Auth is **not enforced**: the route guard is hard-coded to "authenticated" and the auth screen is unreachable from the UI.
- No session restore, no current-user state, no sign-out.
- Profile tab is a placeholder ("Profile test").
- **No database usage at all.** `Databases` is imported in `lib/appwrite.ts` but never instantiated. Everything persisted lives in device local storage.
- Synonyms, antonyms and examples are fetched (they're in the API response and in the TS types) but **never displayed**.

---

## 2. Domain glossary / model

The model mirrors the Free Dictionary API (dictionaryapi.dev) because that's where the data comes from. Keep these names in Dart; they're good domain words.

```
WordOfTheDay
├── date        : DayKey  ("YYYY-MM-DD")   — which day this word belongs to
├── word        : String                  — the headword, e.g. "lexicon"
├── phonetic    : String?                 — IPA, e.g. "/ˈlɛk.sɪ.kən/" (may be empty/missing)
└── meanings    : List<Meaning>           — ordered, at least 1 for a valid word
     └── Meaning
         ├── partOfSpeech : String        — "noun", "verb", "adjective", ...
         └── definitions  : List<Definition>  — ordered, at least 1
              └── Definition
                  ├── definition : String
                  ├── example    : String?
                  ├── synonyms   : List<String>  (default [])
                  └── antonyms   : List<String>  (default [])
```

Terms:
- **Word of the Day (WotD)** — the single word assigned to a given DayKey.
- **DayKey** — the calendar date string a WotD is keyed by. See rule W1 for timezone.
- **Meaning** — a part-of-speech group. The UI calls navigating between them "changing meaning".
- **Definition** — one sense within a meaning.
- **Fallback word** — the hard-coded "Tuff" entry shown when no real word can be obtained.

Suggested Dart (freezed + json_serializable, or plain classes):

```dart
@freezed
class WordOfTheDay with _$WordOfTheDay {
  const factory WordOfTheDay({
    required String date,          // DayKey
    required String word,
    @Default('') String phonetic,
    required List<Meaning> meanings,
    @Default(WordSource.dictionaryApi) WordSource source, // new, see §6
  }) = _WordOfTheDay;
  factory WordOfTheDay.fromJson(Map<String, dynamic> json) => _$WordOfTheDayFromJson(json);
}

@freezed
class Meaning with _$Meaning {
  const factory Meaning({
    required String partOfSpeech,
    required List<Definition> definitions,
  }) = _Meaning;
  factory Meaning.fromJson(Map<String, dynamic> json) => _$MeaningFromJson(json);
}

@freezed
class Definition with _$Definition {
  const factory Definition({
    required String definition,
    String? example,
    @Default([]) List<String> synonyms,
    @Default([]) List<String> antonyms,
  }) = _Definition;
  factory Definition.fromJson(Map<String, dynamic> json) => _$DefinitionFromJson(json);
}
```

Data present in the API but **currently dropped** (worth keeping in the Dart model for later): `phonetics[]` (multiple transcriptions + **audio mp3 URLs**), meaning-level `synonyms`/`antonyms`, `origin` (sometimes), `license`, `sourceUrls`, and any entries after `data[0]` (homographs).

---

## 3. Domain rules

### 3.1 Word of the Day lifecycle

| # | Rule | Source |
|---|---|---|
| W1 | **[RULE]** One word per day. The day is identified by a `YYYY-MM-DD` DayKey. | `index.tsx:58` |
| W1a | **[BUG/DECIDE]** The DayKey is computed with `new Date().toISOString()`, i.e. the **UTC** date. In Montréal (UTC−5/−4) the word changes at 19:00/20:00 local time, not at midnight. Almost certainly unintended. Port with the **local** date unless you pick a global-UTC model on purpose (see §6.3). | `index.tsx:58` |
| W2 | **[RULE]** On load, if a cached WotD exists **and** `cached.date == today`, show it and do nothing else (no network). | `index.tsx:61-69` |
| W3 | **[RULE]** Otherwise obtain a new word: pick a random word, look it up in the dictionary; if the dictionary doesn't know it, pick another. **Max 10 attempts.** | `index.tsx:71-106` |
| W4 | **[RULE]** A word counts as "found" as soon as the dictionary lookup returns 2xx. The first entry (`data[0]`) is used. `phonetic` defaults to `""`, `meanings` defaults to `[]`. | `index.tsx:89-97` |
| W4a | **[BUG]** A 2xx with empty `meanings` is accepted as found, leading to an empty "Unknown / No definition available." screen. Port: treat `meanings.isEmpty` (or any meaning with zero definitions) as *not found* and retry. | |
| W5 | **[RULE]** A found word is persisted to the cache together with today's DayKey, overwriting the previous one. Only one WotD is kept (no history). | `index.tsx:108-112` |
| W6 | **[RULE]** If 10 attempts all fail → show the **fallback word** and **do not cache it**, so the next app start tries again. | `index.tsx:113-131` |
| W7 | **[BUG]** Any lookup failure (404 *or* network error / timeout) consumes an attempt; there's no distinction. Port: retry on 404 only; on network failure stop early and go to fallback/offline state. | `index.tsx:98-105` |
| W8 | **[BUG]** If the *random-word* request fails (it's outside the inner try), the whole load aborts to the outer catch → `wordData = null` → fallback screen. No retry for that request. | `index.tsx:82, 132-134` |
| W9 | **[RULE]** Load runs once when the Home screen mounts. **[BUG]** It never re-runs if the app stays open/backgrounded past midnight. Port: also re-check on app resume (`AppLifecycleState.resumed`) and when the DayKey changes. | `index.tsx:52-54` |
| W10 | **[RULE]** While loading, show a centered spinner. | `index.tsx:277-286` |
| W11 | **[RULE]** The word is currently **per device and random**: two users (or two devices) get different "words of the day". **[DECIDE]** whether to keep this or move to a single global word (recommended, §6.3). | |

Fallback word (exact content — port verbatim, including the joke; the phonetic is missing its closing slash, fix to `/tʌf/` if you want):

```json
{
  "word": "Tuff",
  "phonetic": "/'tʌf",
  "meanings": [{
    "partOfSpeech": "noun",
    "definitions": [{
      "definition": "To express compassion following an unfortunate event, e.g. the word of the day cannot be fetched."
    }]
  }],
  "date": "<today>"
}
```

It is defined **twice** in the source (`index.tsx:115-130` and `290-305`). Define it once as a constant.

### 3.2 Navigating a word (meaning / definition cursor)

State: `meaningIndex` (default 0) and `definitionIndex` (default 0). Think of it as a 2-D cursor: rows = meanings, columns = definitions within the current meaning.

| # | Rule | Source |
|---|---|---|
| N1 | **[RULE]** Swipe **up** → next meaning (`meaningIndex + 1`). Swipe **down** → previous meaning. | `index.tsx:254-263, 212-228` |
| N2 | **[RULE]** Swipe **left** → next definition (`definitionIndex + 1`). Swipe **right** → previous definition. | `index.tsx:264-273, 161-170` |
| N3 | **[RULE]** Indices **clamp** at both ends. No wrap-around. | `index.tsx:166-168, 215-222` |
| N4 | **[RULE]** When the meaning actually changes, `definitionIndex` resets to 0. Clamped (no-op) swipes don't reset it. | `index.tsx:224-226` |
| N5 | **[RULE]** Direction is decided by the dominant axis at gesture end: `|dy| > |dx|` → vertical, else horizontal (ties go horizontal). | `index.tsx:254` |
| N6 | **[BUG]** No distance/velocity threshold: a 1 px drag counts as a swipe. Port: require e.g. ≥ 40 px or a fling velocity (`onPanEnd` with `velocity.pixelsPerSecond`). | |
| N7 | **[BUG]** The exit/enter animation plays even when the index is clamped, so the same content slides out and back in. Port: at a boundary, play a small "rubber-band"/shake instead (and optionally a light haptic, `expo-haptics` is already a dependency so it was probably planned). | |
| N8 | **[RULE]** Cursor resets to (0, 0) whenever a new word is loaded. | `index.tsx:326-327` |
| N9 | **[DECIDE]** There's no affordance showing that more meanings/definitions exist. Port suggestion: dots/counter ("2 / 7"). | |

### 3.3 Display rules (Home)

Rendered top-to-bottom, all centered:

1. **Word** — 32 pt, bold, margin-bottom 7.
2. **Phonetic** — only if non-empty. 18 pt, italic, opacity 0.7, margin-bottom 10.
3. **Part of speech** of `meanings[meaningIndex]` — 18 pt, color `#888`, margin-left 10. Missing → `"Unknown"`.
4. **Definition** `meanings[meaningIndex].definitions[definitionIndex].definition` — 18 pt, centered, in a container with horizontal padding 20 and **min height 100** (so the layout doesn't jump). Missing → `"No definition available."`.
5. **"Reset Storage" button** — **[BUG/debug only]** clears *all* local storage and reloads the word. Port behind `kDebugMode` or a dev menu, never in release.

Not displayed (yet): example, synonyms, antonyms, audio. **[DECIDE]** — they're one widget away in Flutter.

Screen container: flex 1, centered both axes, padding 20.

### 3.4 Animations

| Change | Out | Swap | In |
|---|---|---|---|
| Definition (horizontal) | `translateX` → `−screenWidth` (swipe left) or `+screenWidth` (swipe right) **and** opacity → 0, both 200 ms, in parallel | update index, jump to opposite side (`+W` for left, `−W` for right) | `translateX` → 0 and opacity → 1, 200 ms |
| Meaning (vertical) | `translateY` → −50 (up) / +50 (down) and opacity → 0, 200 ms | update index (and reset definition to 0) | from +50 (up) / −50 (down) → 0, opacity → 1, 200 ms |

Easing is RN's default (`Easing.inOut(Easing.ease)`) → use `Curves.easeInOut`. Only the part-of-speech text moves on a meaning change; the definition text just swaps (it reset to index 0). Commit `d324a6c` was specifically about smoothness, so it matters to you.

Flutter: an `AnimatedSwitcher` keyed by `(meaningIndex, definitionIndex)` with a custom `transitionBuilder` (SlideTransition + FadeTransition, direction-aware) reproduces this without manual controllers. No `runOnJS` equivalent needed: gestures and animation are on the same isolate in Flutter.

### 3.5 Authentication

| # | Rule | Source |
|---|---|---|
| A1 | **[RULE]** Email + password only. Provider: Appwrite Account. | `auth-context.tsx` |
| A2 | **[RULE]** Single screen with two modes, default **Sign in**. Toggle link switches mode. | `auth.tsx:9, 19-21` |
| A3 | **[RULE]** Texts: title `"Welcome back!"` (sign in) / `"Create an account"` (sign up). Toggle: `"Don't have an account? Sign Up"` / `"Already have an account? Sign In"`. Button: `"Submit"`. Email field placeholder `example@gmail.com`, email keyboard, no autocapitalize. Password obscured. | `auth.tsx` |
| A4 | **[RULE]** Client validation: both fields non-empty, else `"Please fill in all fields."`. Error clears on next submit. | `auth.tsx:24-28` |
| A5 | **[RULE]** Sign up = create account with a unique ID (`ID.unique()`), then immediately sign in (create email/password session). | `auth-context.tsx:15-30` |
| A6 | **[BUG]** In sign-up, the result of the follow-up `signIn` is ignored (signIn returns an error string, it doesn't throw), so sign-up reports success even if session creation fails. Port: propagate it. | `auth-context.tsx:22` |
| A7 | **[RULE]** Errors from the backend are shown as-is (raw Appwrite message), else `"An unknown error occurred."`. **[DECIDE]** map Appwrite error `type`s (`user_already_exists`, `user_invalid_credentials`, `general_argument_invalid` for short passwords, `general_rate_limit_exceeded`) to friendly copy. Appwrite's default minimum password length is 8. | `auth-context.tsx:25-28, 40-43` |
| A8 | **[RULE]** On success → replace the route with Home (`/`), so Back doesn't return to auth. | `auth.tsx:44` |
| A9 | **[BUG]** Missing entirely, must be built for the port: restore session on startup (`account.get()`), expose current user, sign-out (`account.deleteSession(sessionId: 'current')`), loading state on Submit (double-tap creates double requests today). | |

### 3.6 Navigation / routing

| # | Rule | Source |
|---|---|---|
| R1 | **[RULE]** Root: stack with two routes, `(tabs)` and `auth`, both header-less. | `_layout.tsx:29-32` |
| R2 | **[RULE]** Tabs: **Home** (icon FontAwesome6 `feather`) and **Profile** (icon FontAwesome6 `book`), header-less. Active tint `#080808`, inactive `#808080`, bar height 80, padding-top 8, white background, 1 px top border `#F0F0F0`, label 12 pt, icon 28×28. | `(tabs)/_layout.tsx` |
| R3 | **[RULE, intended]** Unauthenticated users → `/auth`; authenticated → tabs. | `_layout.tsx:8-21` comments |
| R3a | **[BUG]** The guard is hard-coded `userIsAuthenticated = true`, calls `useRouter()` inside `useEffect` (hook-rule violation), and redirecting before the navigator mounts crashed the app (hence the comment "App wont start if set to …"). Port: `go_router` `redirect` + `refreshListenable` bound to auth state. No crash class to worry about. | |
| R4 | **[DECIDE]** Is the word of the day readable **without** an account? Today it effectively is. Recommendation: yes (guest mode) and require auth only for Profile / saving words. It's better for onboarding and the WotD needs no user. | |

### 3.7 Profile

Placeholder only. The `book` icon suggests the intended direction: **the user's personal lexicon** (saved / learned words). The proposed schema in §6.3 anticipates it.

---

## 4. External word data, the *current* approach (keep as reference/fallback)

Two unauthenticated public APIs, called directly from the client via axios.

### 4.1 Random word: `random-word-api.herokuapp.com`

```
GET https://random-word-api.herokuapp.com/word
200 → ["barogram"]          // JSON array with one lowercase string
```
- No key. Hosted on Heroku, slow cold starts and has had outages.
- Its word list is huge and includes many obscure/inflected words the dictionary doesn't know → that's why the 10-retry loop exists (commit `6fc3d09`).

### 4.2 Dictionary: Free Dictionary API, `api.dictionaryapi.dev`

```
GET https://api.dictionaryapi.dev/api/v2/entries/en/{word}
```
200 (verified live, trimmed):
```json
[{
  "word": "lexicon",
  "phonetic": "/ˈlɛk.sɪ.kən/",
  "phonetics": [
    {"text": "/ˈlɛk.sɪ.kən/", "audio": ""},
    {"text": "/ˈlɛk.sɪ.kɑn/", "audio": "https://api.dictionaryapi.dev/media/pronunciations/en/lexicon-us.mp3",
     "sourceUrl": "https://commons.wikimedia.org/w/index.php?curid=1446702",
     "license": {"name": "BY-SA 3.0", "url": "https://creativecommons.org/licenses/by-sa/3.0"}}
  ],
  "meanings": [{
    "partOfSpeech": "noun",
    "definitions": [
      {"definition": "The vocabulary of a language.", "synonyms": ["word-hoard","word-stock"], "antonyms": []},
      {"definition": "A vocabulary specific to a certain subject.", "synonyms": [], "antonyms": [], "example": "a baseball lexicon"}
    ],
    "synonyms": ["word-hoard","word-stock","wordbook"],
    "antonyms": []
  }],
  "license": {"name": "CC BY-SA 3.0", "url": "https://creativecommons.org/licenses/by-sa/3.0"},
  "sourceUrls": ["https://en.wiktionary.org/wiki/lexicon"]
}]
```
404 (unknown word):
```json
{"title":"No Definitions Found","message":"Sorry pal, we couldn't find definitions for the word you were looking for.","resolution":"You can try the search again at later time or head to the web instead."}
```
Notes:
- No key, free, Wiktionary-derived. **Content is CC BY-SA 3.0, so the app should show attribution** (source link + license). It doesn't today.
- Top-level `phonetic` is sometimes absent even when `phonetics[].text` has values. Port: `phonetic ?? phonetics.firstWhere(text non-empty)?.text ?? ''`.
- Response is an **array** of entries; the app uses only `[0]`.
- Synonyms/antonyms exist at two levels (per definition and per meaning).
- Remember to URL-encode the word (`Uri.encodeComponent`).

---

## 5. Alternatives for obtaining words (recommended path)

The weak link is the *random word* source, not the dictionary. Options, best first:

1. **Curated word list + Free Dictionary API (recommended for parity).**
   Ship or host a curated list of "good" words (interesting, not too obscure, known by dictionaryapi.dev). Pick the day's word **deterministically** from the list (e.g. `list[hash(dayKey) % list.length]` or a shuffled sequence) and look it up. That removes the retry loop and the Heroku dependency, and lets every user get the same word without a backend. Pre-validate the list once with a script against dictionaryapi.dev so lookups never 404.
2. **Server-side daily job (recommended once a DB exists, see §6.3).**
   An Appwrite Function on a cron schedule picks tomorrow's word (from the curated list or any source below), fetches/enriches the definition, and writes one `daily_words` row. Clients just read the row for their DayKey. One global word, offline-cacheable, sources swappable without an app release.
3. **Wordnik API** — has a real `wordOfTheDay` endpoint and `randomWord?hasDictionaryDef=true` (which solves the "random word not in dictionary" problem). Needs an API key, so call it from the server function and keep the key out of the app.
4. **AI-generated/curated word (AI-native direction).** An LLM picks a word matching the user's level/interests and writes definitions, examples and mnemonics. Do this **server-side** too (API key secrecy, cost control, caching per day/level). Ground it in a real dictionary lookup (dictionaryapi.dev / Wordnik) to avoid made-up definitions, and use the LLM for selection and enrichment.
5. **Keep the current approach** (random-word-api + dictionaryapi.dev, max 10 attempts) as the **last-resort fallback** behind the same interface.

Whatever you pick, hide it behind one interface so the UI never knows:

```dart
abstract interface class WordOfTheDaySource {
  /// Returns the word for [dayKey], or throws WordUnavailable.
  Future<WordOfTheDay> fetch(String dayKey);
}

// Implementations: AppwriteDailyWordSource, CuratedListSource,
// RandomWordApiSource (legacy, §4), AiWordSource (later).
// Compose with a FallbackChainSource([...]) that tries each in order,
// ending in the hard-coded "Tuff" fallback.
```

---

## 6. Persistence & backend

### 6.1 Current local storage (exact)

- Library: `@react-native-async-storage/async-storage` (unencrypted key-value).
- **One key:** `"wordOfTheDay"` → JSON string of `WordData`:
  ```json
  {"word": "...", "phonetic": "...", "meanings": [ ...dictionaryapi meanings... ], "date": "YYYY-MM-DD"}
  ```
- Not namespaced per user. The debug "Reset Storage" button calls `AsyncStorage.clear()` (wipes everything).
- No migration needed: users won't carry data across (different app binary/storage). If you ship under the same bundle ID and care, the Flutter app can simply ignore old storage; worst case the word re-fetches once.

Flutter equivalent: `shared_preferences` for this single key is enough for parity. If you'll keep history/saved words offline, go straight to **Drift** (SQLite) or **Isar/Hive** and treat this as the `cached_daily_word` table.

### 6.2 Current backend (Appwrite): auth only

```ts
new Client()
  .setEndpoint(process.env.EXPO_PUBLIC_APPWRITE_ENDPOINT!)
  .setProject(process.env.EXPO_PUBLIC_APPWRITE_PROJECT_ID!)
  .setPlatform(process.env.EXPO_PUBLIC_APPWRITE_PLATFORM!);   // bundle id
export const account = new Account(client);
```
- Env vars (in untracked `Lexicon/.env`): `EXPO_PUBLIC_APPWRITE_ENDPOINT`, `EXPO_PUBLIC_APPWRITE_PROJECT_ID`, `EXPO_PUBLIC_APPWRITE_PLATFORM`.
- Calls used: `account.create({userId, email, password})`, `account.createEmailPasswordSession({email, password})`.
- `react-native-appwrite@0.13` uses object-style params, which matches Appwrite server **1.8.x**. In 1.8, the Databases API was renamed **TablesDB** (tables / rows / columns) next to the legacy collections/documents naming. Use whichever your server and the Dart SDK version expose; the model below works in either.
- **No databases, collections, buckets or functions are used yet.**

Flutter (`appwrite` package on pub.dev):
```dart
final client = Client()
  ..setEndpoint(Env.appwriteEndpoint)
  ..setProject(Env.appwriteProjectId);
// No setPlatform in Flutter: register the Flutter app (Android package name /
// iOS bundle ID) as a platform in the Appwrite console instead.
final account = Account(client);

await account.create(userId: ID.unique(), email: email, password: password);
await account.createEmailPasswordSession(email: email, password: password);
final user = await account.get();                         // session restore
await account.deleteSession(sessionId: 'current');        // sign-out
// Errors: AppwriteException { message, code, type }
```
Config: pass via `--dart-define-from-file=env.json` (keep `env.json` git-ignored, commit an `env.example.json`). These values are public identifiers, not secrets, but keep them out of git for environment switching.

### 6.3 Proposed data model (new, the "DB" part of the port)

Designed so the **daily word is global and server-owned**, and **user data is private per user**. Names in `snake_case`; Appwrite adds `$id`, `$createdAt`, `$updatedAt`, `$permissions` automatically.

**`daily_words`**: one row per day.

| Column | Type | Notes |
|---|---|---|
| `day_key` | string(10), **unique index** | `YYYY-MM-DD` |
| `word` | string(64), index | |
| `phonetic` | string(128), nullable | |
| `audio_url` | url, nullable | from `phonetics[].audio` |
| `meanings_json` | string(~16k) | JSON-encoded `List<Meaning>` (Appwrite has no JSON column; nested data as a string is simplest and is always read whole) |
| `source` | enum: `curated`, `dictionaryapi`, `wordnik`, `ai`, `fallback` | provenance |
| `source_url` / `license` | string, nullable | for CC BY-SA attribution |

Permissions: **read = `any`** (or `users` if no guest mode); create/update/delete = none for clients (only the server function via API key).

**`profiles`**: one per user (Profile tab).

| Column | Type | Notes |
|---|---|---|
| `user_id` | string(36), unique | = Appwrite account `$id`; also use it as the row `$id` |
| `display_name` | string(64), nullable | |
| `timezone` | string(64) | IANA, e.g. `America/Toronto`, for DayKey & reminders |
| `current_streak` / `longest_streak` | integer | optional, future |
| `level` | enum / int, nullable | future AI personalisation |

Permissions: row-level `read/update("user:{id}")`. Enable **row security** on the table.

**`saved_words`**: the user's personal lexicon (what the `book` icon points to).

| Column | Type | Notes |
|---|---|---|
| `user_id` | string(36), index | |
| `word` | string(64) | |
| `daily_word_id` | string(36), nullable | relation to `daily_words` if saved from WotD |
| `snapshot_json` | string, nullable | the `WordOfTheDay` as seen when saved (definitions can change upstream) |
| `status` | enum: `new`, `learning`, `known` | |
| `note` | string(1000), nullable | |
| `saved_at` | datetime | |

Unique index `(user_id, word)`. Row-level permissions as above.

Optional **`word_views`** (`user_id`, `day_key`, `viewed_at`, unique `(user_id, day_key)`) if you want streaks / history.

**Server function `generate-daily-word`** (Appwrite Function, Dart or Node runtime, cron e.g. `0 */6 * * *`):
1. For `day_key` in [today, tomorrow] (UTC±14 covers every timezone): if no row exists → pick word (§5) → fetch dictionary → validate (non-empty meanings) → insert.
2. On total failure insert nothing; clients fall back to local sources.

**Timezone decision [DECIDE]:** clients query `daily_words` with **their local DayKey**. Pre-generating today *and* tomorrow (UTC) means a row always exists, whichever local date a user is on. Users in different timezones briefly see different words around midnight; that's normal for a WotD app.

**Client read flow (replaces W2–W6):**
```
dayKey = localDateKey(now)
cache hit for dayKey?           → show (instant), done
else try sources in order:
  1. Appwrite daily_words where day_key == dayKey
  2. Curated list + dictionaryapi (deterministic by dayKey)
  3. Legacy random-word + dictionaryapi (≤10 attempts, 404-only retry)
  4. Fallback "Tuff" (not cached)
on success → write cache (dayKey, word)
```

---

## 7. App identity & config to carry over

| Item | Value |
|---|---|
| Display name | `Lexicon` |
| URL scheme | `lexicon` (deep links; reuse for Appwrite OAuth callbacks later) |
| Orientation | portrait only |
| Tablet | supported (iOS) |
| Theme | `userInterfaceStyle: automatic`, but **all colors are hard-coded light**. **[DECIDE]** Proper dark mode in Flutter is cheap: define a `ThemeData` light/dark pair. |
| Icon | `assets/images/d3f15790b8aba23eab60c4a4464cb968.jpg` (rename it, e.g. `app_icon.jpg`). Use `flutter_launcher_icons`. |
| Android adaptive icon | foreground `assets/images/adaptive-icon.png`, bg `#ffffff`; edge-to-edge enabled |
| Splash | `assets/images/splash-icon.png`, width 200, contain, bg `#ffffff`. Use `flutter_native_splash`. |
| Font | `assets/fonts/SpaceMono-Regular.ttf` is bundled but **unused** (Expo template leftover) |
| Unused template assets | `react-logo*.png`, `partial-react-logo.png`, `icon.png` → drop |
| Bundle ID / package | not set in `app.json` (Expo default). Set explicitly in Flutter (e.g. `com.<you>.lexicon`) and **register it as a platform in Appwrite**. |

---

## 8. Package mapping (Expo → Flutter)

| Concern | Current | Flutter |
|---|---|---|
| Routing + guard | expo-router (file-based, typed routes) | `go_router` (`StatefulShellRoute.indexedStack` for tabs, `redirect` for auth) |
| State | React `useState` + Context | `flutter_riverpod` (or `bloc`); one `AuthController`, one `WordOfTheDayController` |
| HTTP | axios | `dio` (timeouts, interceptors) or `http` |
| Local KV | AsyncStorage | `shared_preferences` (parity) → `drift` when history/offline saved words arrive |
| Backend | react-native-appwrite | `appwrite` |
| UI kit (auth) | react-native-paper (Material 3) | built-in Material 3 (`useMaterial3: true`): `TextField(decoration: OutlineInputBorder)`, `FilledButton`, `TextButton` |
| Icons | FontAwesome6 `feather`, `book` | `font_awesome_flutter` (`FontAwesomeIcons.feather`, `FontAwesomeIcons.book`) |
| Gestures | react-native-gesture-handler Pan | `GestureDetector(onPanEnd:)` |
| Animation | RN Animated | `AnimatedSwitcher` / implicit animations |
| Haptics (unused dep) | expo-haptics | `HapticFeedback` (built-in) |
| Models / JSON | TS interfaces | `freezed` + `json_serializable` |
| Env | `EXPO_PUBLIC_*` | `--dart-define-from-file` |

Suggested structure (feature-first):
```
lib/
  main.dart
  app/            router.dart, theme.dart, env.dart
  core/           appwrite_client.dart, day_key.dart, result/errors
  features/
    word_of_the_day/
      domain/     word_of_the_day.dart (models), word_of_the_day_source.dart
      data/       appwrite_daily_word_source.dart, curated_list_source.dart,
                  legacy_random_word_source.dart, dictionary_api_client.dart,
                  word_cache.dart, fallback_word.dart
      application/ word_of_the_day_controller.dart (load, cursor, swipe)
      presentation/ home_screen.dart, word_card.dart
    auth/
      data/       auth_repository.dart
      application/ auth_controller.dart (AsyncValue<User?>)
      presentation/ auth_screen.dart
    profile/      presentation/profile_screen.dart (placeholder → saved words)
```
Keep **cursor logic (N1–N4) as pure Dart** in the controller (`nextMeaning()`, `prevMeaning()`, `nextDefinition()`, `prevDefinition()` returning whether it moved), so N3/N4/N7 are unit-testable without widgets.

---

## 9. Parity checklist (acceptance tests)

Word of the Day
- [ ] Fresh install, network OK → spinner, then a real word with ≥1 meaning and definition; persisted.
- [ ] Relaunch same day → same word, **zero** network calls.
- [ ] Day rolls over (local midnight) → new word on next launch **and** on resume.
- [ ] Dictionary returns 404 → next candidate tried; ≤10 attempts on the legacy source.
- [ ] Response with empty meanings is rejected (W4a).
- [ ] Offline, no cache → "Tuff" fallback, **not** cached; next online launch fetches a real word.
- [ ] Offline with today's cache → cached word shown.
- [ ] Missing top-level `phonetic` → falls back to `phonetics[].text`; empty → phonetic line hidden.

Navigation
- [ ] Up/down change part of speech; left/right change definition; clamped at ends, no wrap.
- [ ] Changing meaning resets definition to first; a clamped swipe doesn't.
- [ ] Tiny drags do nothing; boundary swipes give boundary feedback, not a fake transition.
- [ ] Animations: 200 ms out + 200 ms in, horizontal full-width slide + fade for definitions, ±50 px vertical + fade for meanings.

Auth
- [ ] Empty field → "Please fill in all fields."
- [ ] Sign up creates the account **and** a session; a failing session surfaces an error.
- [ ] Sign in with wrong password → error shown; Submit disabled while in flight.
- [ ] App restart keeps the session; sign-out works; route guard redirects correctly (R3/R4).

Release hygiene
- [ ] "Reset Storage" absent in release builds.
- [ ] CC BY-SA attribution visible for dictionary content.
- [ ] No API keys (Wordnik / AI) in the app binary.

---

## 10. Open decisions (answer before/during the port)

1. **Global vs per-device word** (W11). Recommendation: global, via `daily_words` + server function; curated list as the no-backend fallback.
2. **DayKey timezone** (W1a). Recommendation: user's local date.
3. **Guest access to Home** (R4). Recommendation: yes; auth needed for Profile/saving.
4. **Show examples / synonyms / antonyms / audio** now or later? They're already in the data.
5. **Dark mode** now? Cheap in Flutter.
6. **Appwrite version**: confirm the server version (1.8 TablesDB vs legacy Databases) before writing the data layer.

---

## 11. Forward notes: making it AI-native (not part of parity)

Seams the structure above already leaves open:
- `WordOfTheDaySource` → an `AiWordSource` (server-side) that picks a word for the user's level/interests, grounded in a dictionary lookup.
- Per-definition **enrichment** (better examples, etymology, mnemonics, "use it in a sentence" feedback) as a server function that caches results in `daily_words` (shared) or `saved_words` (personal).
- **Spaced repetition / quizzes** over `saved_words` (status `new → learning → known`), with the LLM generating distractors and grading free-text answers.
- Run all LLM calls through Appwrite Functions (or your own backend): key secrecy, rate limiting per user, and caching so the same daily enrichment is generated once, not once per user.
