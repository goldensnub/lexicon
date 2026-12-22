# Word curation (V1)

Builds Lexichroma's word pools for **English** and **French**, each curated in its own language (English words with English definitions, French words with French definitions; never translations).

Output, bundled in the app (`lexichroma/assets/words/`):

| File | Contents |
|---|---|
| `<lang>_daily.json` | The **daily pool**: a fixed calendar of 730 words (two years), the same word for everyone on the same local date. `meta.calendar_start` anchors day 0. |
| `<lang>_bonus.json` | The **bonus pool**: ~2,400 personal words in three tiers, dealt by "I know this one". Never overlaps the calendar, so a bonus never uses up a future shared day. |
| `review_<lang>.md` | The first 60 calendar days, for a quick human check. |

## Run

```bash
pip install wordfreq orjson
python curate.py extract en          # streams ~530 MB from kaikki.org, keeps ~15 MB
python curate.py extract fr          # streams ~400 MB, keeps ~25 MB
python curate.py pools en ../../lexichroma/assets/words
python curate.py pools fr ../../lexichroma/assets/words
# or: python curate.py all ../../lexichroma/assets/words
```

The Wiktionary dumps are **streamed, never stored** (the full dumps are 3+ GB each). Extracts go to `data/` (git-ignored). `pools` takes seconds, so tune scoring freely without re-extracting.

## Sources

- **Wiktionary via kaikki.org** (wiktextract): English Wiktionary for English, French Wiktionary for French. Definitions, IPA, audio (Wikimedia Commons), etymology, examples **with literary references** (French especially), synonyms, register tags and categories.
- **wordfreq**: Zipf frequency (1 ≈ once per 100 M words; 0 = below wordfreq's floor).
- Licence: Wiktionary content is **CC BY-SA 4.0**. The app credits it and links each word's source page; the generated JSON is share-alike.

## Pipeline

**Extract** (per entry):
- Language matches the track, part of speech is noun / verb / adjective / adverb, lowercase single word of 4–15 letters (French accents allowed), not on the profanity list.
- Frequency ≤ Zipf 2.3. Rare is the point.
- Senses dropped if form-of / alt-of, or labelled obsolete, archaic, vulgar, offensive, derogatory, slang-like, misspelling or abbreviation. Labels come from tags and from categories (French "Termes familiers / vieillis / argotiques…", English "English slang / vulgarities…").
- Topics come from tags + categories (French "Lexique en français de la médecine", English topical categories).
- **Zipf-0 words** (below wordfreq's floor, where most genuinely niche words live) are kept only if well documented: etymology + pronunciation + example.
- Entries of the same word are merged into one record with one meaning per part of speech.

**Score** (pools):
- Rejected:
  - the `overexposed.txt` list ("fake niche" internet words: petrichor, sonder, vellichor…)
  - jargon glosses (genus, species, enzyme…), technical topics (medicine, chemistry, law…), sensitive topics
  - pointer definitions ("Synonym of…")
  - **transparent derivations** (the definition reuses the word's stem: "Inclined to blunder", "Action de tirailler")
  - **compounds** of two everyday words (anklebone)
  - etymologies of the "X + -suffix" type, unless they also show a learned origin
- Points for:
  - examples (+1)
  - a **quotation from a real author** (+0.8, proof of genuine literary use)
  - any etymology (+0.7), plus a **learned or old origin** (Latin, Greek, Old French… +0.8)
  - IPA, audio
  - literary / formal register
  - comfortable length, synonyms
- Penalties for very polysemous words and slang-ish senses.
- **Tiers** (shown in the app as rarity stones):

  | Tier | Zipf | Stone | Examples |
  |---|---|---|---|
  | Literate | 1.6–2.3 | Malachite | theogony, eventuate, plantureux |
  | Rare | 0.8–1.6 | Cinnabar | declivity, diegesis, impartir |
  | Deep cut | < 0.8 | Lapis | acephalous, chiliasm, vénuste |

- **Calendar:** the top 3,130 words per language. 730 go to the calendar following the pattern rare, deep, rare, literate, deep, rare, deep. The rest become the bonus pool, by tier.

## Results (V1, 2026-12-21)

| | Extracted | Eligible | Daily | Bonus (T1 / T2 / T3) |
|---|---|---|---|---|
| EN | 58,324 | 18,107 | 730 | 1,374 / 494 / 532 |
| FR | 93,911 | 25,135 | 730 | 1,017 / 354 / 1,029 |

Good picks: *declivity, theogony, sylloge, acephalous, chiliasm, spikenard, diegesis, abysm, nychthemeron* · *vénuste, cacodémon, impartir, antanaclase, mélisme, entéléchie, cimaise, asyndète*.

## Known limitations

- **Some jargon still slips through** when Wiktionary has no topic category: stéradian, calcanéum, cryosuccion, rhonchus, ichnofossil, heraldry terms.
- **Garbled etymologies (English, 65 of 730 daily words; French unaffected).** Example, *rewild*: "Latin re-der. Old French re-bor. From re- + wild." Cause: kaikki's English `etymology_text` starts with a rendered "Etymology tree" whose lines end in relation codes (`der.` derived, `bor.` borrowed, `lbor.` learned borrowing, `inh.` inherited, `uder.`, `slbor.`, `cog.`). `clean_etymology()` keeps tree lines that end with a full stop (`len(l) > 40 or l.endswith(".")`), so these codes pass. They also appear glued to words ("fossilislbor."). The word page shows them, and they confuse the AI exercises (the server now drops etymologies that look like this; see `server/ai/lib/src/tasks.dart`).
- **Gloss quality varies.** A few English glosses are lowercase fragments, and French glosses sometimes contain inline codes (e.g. a hex colour).
- **Bonus tier sizes are uneven** (English deep cuts: ~530).
- **"Interesting" is approximated** by documentation richness; there is no real taste signal yet.
- **The calendar is fixed at generation time.** Regenerating changes future days, so don't regenerate after launch without pinning past dates. Later: move the calendar server-side (Appwrite `daily_words`).

## Next improvements

1. **Fix etymologies:** in `clean_etymology()`, drop every tree line (keep only the prose after the tree, e.g. "From re- + wild."), then reject any result still matching `\b(der|bor|lbor|slbor|uder|inh|cog)\.` or a letter glued to one of these codes. Regenerate, and diff the 65 affected words by eye. Careful: etymology feeds selection (`score()` adds points for having one and for a learned origin, and `DERIVED_ETYM` rejects derived words), so the fix can change which words are picked. Pin the dates already served (improvement 6) before regenerating.
2. **Taste pass:** rate the top ~5k per language with a model (local or API, one-off batch) for interest, usefulness and appropriateness. Keep the dictionary as the source of definitions.
3. **Human swipe review** of the calendar in an admin screen.
4. **Better jargon detection:** use the sense's `links`/`wikidata`, and penalise glosses that are mostly scientific vocabulary.
5. **Gloss cleanup:** capitalise, strip codes and parenthetical labels.
6. **Pin the calendar:** store generated calendars with dates, and append rather than regenerate.
7. **Ship smaller assets:** strip unused fields and gzip; currently ~4.9 MB per language as JSON.
