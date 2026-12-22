"""Curate Lexichroma's word pools from Wiktionary (kaikki.org) + wordfreq.

Pipeline, per language (en, fr), each language curated in its own language
(English words with English definitions, French words with French ones):

  extract  Stream the kaikki.org dump (never stored on disk), keep plausible
           headwords (lowercase single words, noun/verb/adj/adv, known to
           wordfreq), drop unusable senses (obsolete, vulgar, form-of...),
           merge entries of the same word, write data/extract_<lang>.jsonl.gz.
  pools    Score every word, keep the best, assign difficulty tiers and split
           them into two non-overlapping pools:
             daily  the shared calendar (same word for everyone each day)
             bonus  personal words for "I know this one", by tier
           Writes <out>/<lang>_daily.json, <lang>_bonus.json and a review file.

Usage:
  python curate.py extract en
  python curate.py pools en ../../lexichroma/assets/words
  python curate.py all ../../lexichroma/assets/words      # both languages
"""

import gzip
import io
import json
import random
import re
import sys
import urllib.request
from datetime import date
from pathlib import Path

try:
    import orjson
    loads = orjson.loads
except ImportError:  # pragma: no cover
    loads = json.loads

from wordfreq import zipf_frequency

HERE = Path(__file__).parent
DATA = HERE / "data"

SOURCES = {
    "en": "https://kaikki.org/dictionary/English/kaikki.org-dictionary-English.jsonl.gz",
    "fr": "https://kaikki.org/frwiktionary/Fran%C3%A7ais/kaikki.org-dictionary-Fran%C3%A7ais.jsonl.gz",
}
WORD_RE = {
    "en": re.compile(r"^[a-z]{4,15}$"),
    "fr": re.compile(r"^[a-zàâäæçéèêëîïôœöùûüÿ]{4,15}$"),
}
POS = {"noun", "verb", "adj", "adv"}

# Senses carrying any of these are dropped (tags are normalised English;
# raw_tags are the French labels kept verbatim by the French extractor).
HARD_BAD = {
    "obsolete", "archaic", "vulgar", "offensive", "derogatory", "slur", "ethnic", "pejorative",
    "misspelling", "nonstandard", "abbreviation", "initialism", "acronym", "form-of", "alt-of",
    "obsolete-form", "censored", "sexual", "sex",
    "vieilli", "désuet", "vulgaire", "injurieux", "péjoratif", "argot", "obsolète", "très familier",
    "par plaisanterie", "abréviation", "sigle", "acronyme", "orthographe alternative",
}
# Kept, but a word whose senses are all like this is penalised.
SOFT_BAD = {"slang", "informal", "colloquial", "dated", "regional", "dialectal", "familiar",
            "familier", "populaire", "régionalisme", "rare", "technical", "jargon"}
LITERARY = {"literary", "formal", "poetic", "littéraire", "soutenu", "poétique"}
# Senses whose topics are all technical make poor everyday enrichment words.
TECHNICAL = {"biology", "chemistry", "organic-chemistry", "biochemistry", "taxonomy", "zoology",
             "botany", "mineralogy", "medicine", "pathology", "anatomy", "pharmacology", "genetics",
             "physics", "mathematics", "computing", "programming", "engineering", "law", "finance",
             "military", "sports", "ichthyology", "entomology", "mycology", "ornithology", "geology",
             "biologie", "chimie", "zoologie", "botanique", "minéralogie", "médecine", "pathologie",
             "anatomie", "pharmacologie", "physique", "mathématiques", "informatique", "droit",
             "géologie", "entomologie", "ichtyologie", "ornithologie", "mycologie", "militaire",
             "cytologie", "technique", "mécanique", "métrologie", "électricité", "électronique",
             "biochimie", "génétique", "virologie", "microbiologie", "astronomie", "métallurgie",
             "pharmacie", "chirurgie", "médicaments", "maladies", "dermatologie", "neurologie",
             "medical", "surgery", "diseases", "cell biology", "microbiology", "astronomy", "electronics",
             "statistics", "economics", "accounting", "anatomy", "physiology", "veterinary", "pharmacy"}
# Topics we never want as a word of the day, whatever else the entry says.
SENSITIVE_RE = re.compile(r"genital|penis|pénis|vagin|vulva|vulve|clitor|testic|sexual|sexuel|érection|"
                          r"erection|intercourse|coït|rape\b|viol\b|mutilation|feces|faeces|excrément", re.I)


def is_technical(topic):
    return any(t in topic for t in TECHNICAL)
PROFANITY = {"fuck", "shit", "cunt", "bitch", "bastard", "whore", "slut", "nigger", "faggot", "retard",
             "putain", "merde", "connard", "salope", "pute", "enculé", "bite", "couille", "chier"}

# Real niche words are mostly *below* wordfreq's floor (zipf 0: apricity, susurrus,
# callipygian) while internet-famous "rare words" sit around 1.4-3 (petrichor 1.6).
# So we keep zipf 0, gated on quality, and cap the top end low.
ZIPF_MAX = 2.3
TIERS = ((1.6, 9.9, 1), (0.8, 1.6, 2), (0.0, 0.8, 3))  # 1 literate, 2 rare, 3 deep cut
# Words with a learned or old origin are the ones worth collecting...
LEARNED_ETYM = re.compile(r"\b(Latin|Greek|Old French|Middle French|Anglo-Norman|Old English|Old Norse|"
                          r"Italian|Sanskrit|Arabic|Persian|latin|grec|ancien français|moyen français|"
                          r"italien|occitan|arabe|provençal|francique)\b")
# ...whereas "blunder + -ful", compounds and blends are self-explanatory.
DERIVED_ETYM = re.compile(r"(^|\bFrom )[\w-]+ \+ -\w+|\b(compound of|blend of|clipping of)\b|"
                          r"^[\w-]+ \+ [\w-]+\W*$|\b(Dérivé de|Composé de|Mot-valise)\b|avec le suffixe", re.I)
POINTER_GLOSS = re.compile(r"^(Synonym of|Alternative|Variant of|Synonyme de|Variante de|Autre forme|"
                           r"Relatif à [A-Z]|Relating to [A-Z]|Of or relating to [A-Z])", re.I)
TIER_NAMES = {1: "literate", 2: "rare", 3: "deep cut"}
# Gloss patterns that mark taxonomy / chemistry / jargon rather than enrichment.
JARGON_RE = re.compile(r"\b(genus|species|family of|order of|compound|enzyme|mineral|alkaloid|"
                       r"protein|bacteri|fungus|moth|beetle|snail|fish of|plant of|genre|espèce|"
                       r"famille|composé|minéral|enzyme|protéine|bactérie)\b", re.I)
OVEREXPOSED = {w.strip() for w in (HERE / "overexposed.txt").read_text().split() if w.strip() and not w.startswith("#")} \
    if (HERE / "overexposed.txt").exists() else set()
DAILY_SIZE = 730           # two years of shared words per language
BONUS_SIZE = 2400
CALENDAR_START = date(2026, 1, 1)


# --- extract ------------------------------------------------------------------

def stream_lines(url):
    req = urllib.request.Request(url, headers={"User-Agent": "Lexichroma word curation"})
    with urllib.request.urlopen(req, timeout=120) as res:
        with gzip.GzipFile(fileobj=res) as gz:
            for line in io.BufferedReader(gz, buffer_size=1 << 20):
                yield line


FR_TERM_CAT = re.compile(r"^Termes (\w+) en français$")
FR_TOPIC_CAT = re.compile(r"^Lexique en français (?:de la |du |de l’|de l'|des )(.+)$")
FR_TERM_LABEL = {"familiers": "familier", "vieillis": "vieilli", "désuets": "désuet", "argotiques": "argot",
                 "péjoratifs": "péjoratif", "vulgaires": "vulgaire", "injurieux": "injurieux", "rares": "rare",
                 "littéraires": "littéraire", "soutenus": "soutenu", "poétiques": "poétique",
                 "populaires": "populaire", "obsolètes": "obsolète", "informels": "familier"}
EN_LABEL_CAT = {"slang": "slang", "vulgarities": "vulgar", "swear words": "vulgar", "offensive terms": "offensive",
                "derogatory terms": "derogatory", "ethnic slurs": "slur", "humorous terms": "slang",
                "informal terms": "informal", "nonce words": "nonstandard", "neologisms": "slang",
                "internet slang": "slang", "childish terms": "slang", "euphemisms": "slang",
                "literary terms": "literary", "formal terms": "formal", "poetic terms": "poetic",
                "obsolete terms": "obsolete", "archaic terms": "archaic", "dated terms": "dated"}


def category_names(sense):
    return [(c if isinstance(c, str) else c.get("name", ""), None if isinstance(c, str) else c.get("kind"))
            for c in sense.get("categories") or []]


def labels(sense, lang):
    out = {t.lower() for t in (sense.get("tags") or []) + (sense.get("raw_tags") or [])}
    for name, _ in category_names(sense):
        if lang == "fr":
            m = FR_TERM_CAT.match(name)
            if m and m.group(1) in FR_TERM_LABEL:
                out.add(FR_TERM_LABEL[m.group(1)])
        else:
            low = name.lower()
            if low.startswith("english "):
                out.update(v for k, v in EN_LABEL_CAT.items() if low == f"english {k}")
    return out


def topics(sense, lang):
    out = {t.lower() for t in sense.get("topics") or []}
    for name, kind in category_names(sense):
        if lang == "fr":
            m = FR_TOPIC_CAT.match(name)
            if m:
                out.add(m.group(1).lower())
        elif kind == "topical" and ":" in name:
            out.add(name.split(":", 1)[1].lower())
    return out


def clean_etymology(entry, lang):
    text = entry.get("etymology_text") if lang == "en" else " ".join(entry.get("etymology_texts") or [])
    if not text:
        return None
    lines = [l.strip() for l in text.split("\n") if l.strip()]
    if lines and lines[0].lower().startswith("etymology tree"):
        lines = [l for l in lines[1:] if len(l) > 40 or l.endswith(".")]
    text = re.sub(r"\s+", " ", " ".join(lines)).strip()
    return text[:420] if len(text) > 12 else None


def pick_sounds(entry, lang):
    ipa, audio = [], []
    for s in entry.get("sounds") or []:
        tags = " ".join((s.get("tags") or []) + (s.get("raw_tags") or []))
        if s.get("ipa") and len(ipa) < 2:
            value = s["ipa"].strip()
            if lang == "fr":
                value = "/" + value.strip("\\") + "/"
            if value not in [i["ipa"] for i in ipa]:
                ipa.append({"ipa": value, "region": tags[:40] or None})
        if s.get("mp3_url") and len(audio) < 2:
            audio.append({"url": s["mp3_url"], "region": tags[:40] or None})
    return ipa, audio


def clean_examples(sense, lang):
    out = []
    for ex in sense.get("examples") or []:
        text = re.sub(r"\s+", " ", (ex.get("text") or "")).strip()
        if not text or len(text) > 240 or len(text) < 12:
            continue
        ref = (ex.get("ref") or "").strip() or None
        out.append({"text": text, "ref": ref[:90] if ref else None})
        if len(out) == 2:
            break
    return out


def compact_entry(entry, lang):
    senses = []
    for s in entry.get("senses") or []:
        if s.get("form_of") or s.get("alt_of"):
            continue
        lab = labels(s, lang)
        if lab & HARD_BAD:
            continue
        glosses = s.get("glosses") or []
        if not glosses:
            continue
        gloss = re.sub(r"\s+", " ", glosses[-1]).strip()
        if len(gloss) < 4 or gloss.lower().startswith(("plural of", "pluriel de", "féminin", "participe")):
            continue
        senses.append({
            "gloss": gloss[:300],
            "examples": clean_examples(s, lang),
            "labels": sorted(lab & (SOFT_BAD | LITERARY)),
            "topics": sorted(topics(s, lang)),
            "synonyms": [x["word"] for x in (s.get("synonyms") or []) if " " not in x.get("word", "")][:6],
        })
    return senses


def extract(lang):
    DATA.mkdir(exist_ok=True)
    words = {}
    seen = kept = 0
    for line in stream_lines(SOURCES[lang]):
        seen += 1
        if seen % 200000 == 0:
            print(f"  {lang}: {seen:,} entries read, {len(words):,} words kept", flush=True)
        e = loads(line)
        word = e.get("word", "")
        if e.get("lang_code") != lang or e.get("pos") not in POS or not WORD_RE[lang].match(word):
            continue
        if word in PROFANITY:
            continue
        z = zipf_frequency(word, lang)
        if z > ZIPF_MAX:
            continue
        senses = compact_entry(e, lang)
        if not senses:
            continue
        # Below wordfreq's floor lives both treasure and junk: keep only entries
        # documented well enough to be real words (etymology + pronunciation + example).
        if z == 0 and not ((e.get("etymology_text") or e.get("etymology_texts")) and e.get("sounds")
                           and any(s["examples"] for s in senses)):
            continue
        kept += 1
        ipa, audio = pick_sounds(e, lang)
        w = words.setdefault(word, {"word": word, "lang": lang, "zipf": z, "ipa": [], "audio": [],
                                    "etymology": None, "meanings": [], "synonyms": [], "antonyms": []})
        w["ipa"] = w["ipa"] or ipa
        w["audio"] = w["audio"] or audio
        w["etymology"] = w["etymology"] or clean_etymology(e, lang)
        w["meanings"].append({"pos": e["pos"], "senses": senses[:5]})
        for key in ("synonyms", "antonyms"):
            for x in e.get(key) or []:
                xw = x.get("word", "")
                if xw and " " not in xw and xw != word and xw not in w[key] and len(w[key]) < 8:
                    w[key].append(xw)
    path = DATA / f"extract_{lang}.jsonl.gz"
    with gzip.open(path, "wt", encoding="utf-8") as f:
        for w in words.values():
            f.write(json.dumps(w, ensure_ascii=False) + "\n")
    print(f"{lang}: read {seen:,} entries, kept {kept:,} entries -> {len(words):,} words in {path}")


# --- score & pools ------------------------------------------------------------

def tier_of(z):
    for lo, hi, tier in TIERS:
        if lo <= z < hi:
            return tier
    return 3


def is_transparent(word, gloss):
    """The definition just reuses the word's own stem ("Inclined to blunder",
    "Action de tirailler", "Quelqu'un qui pince")."""
    stem = word[:5]
    return any(t != word and t.startswith(stem) for t in re.findall(r"[\wàâäæçéèêëîïôœöùûüÿ]+", gloss.lower()))


def is_compound(word, lang):
    """anklebone, woolwear, placename: two everyday words glued together."""
    return any(zipf_frequency(word[:i], lang) >= 3.0 and zipf_frequency(word[i:], lang) >= 3.0
               for i in range(3, len(word) - 2))


def score(w):
    z = w["zipf"]
    word, lang = w["word"], w["lang"]
    if z > ZIPF_MAX or word in OVEREXPOSED:
        return None
    senses = [s for m in w["meanings"] for s in m["senses"]]
    first = senses[0]["gloss"]
    if all(JARGON_RE.search(s["gloss"]) for s in senses):
        return None
    if all(set(s["labels"]) & SOFT_BAD for s in senses):
        return None
    if any(SENSITIVE_RE.search(s["gloss"]) for s in senses):
        return None
    technical = sum(1 for s in senses if s["topics"] and all(is_technical(t) for t in s["topics"]))
    if technical * 2 >= len(senses) or (z == 0 and technical):
        return None
    if POINTER_GLOSS.match(first) or is_transparent(word, first) or is_compound(word, lang):
        return None
    etym = w["etymology"] or ""
    if DERIVED_ETYM.search(etym) and not LEARNED_ETYM.search(etym):
        return None
    # Words that are mostly inflected forms elsewhere sneak in through other senses;
    # require at least one sense with a real gloss of some substance.
    if max(len(s["gloss"]) for s in senses) < 18:
        return None
    sc = 1.0
    sc += 1.0 if any(s["examples"] for s in senses) else -0.5
    # A quotation from a real author proves genuine literary use (and filters
    # invented "obscure sorrows" words that only exist online).
    sc += 0.8 if any(ex.get("ref") for s in senses for ex in s["examples"]) else 0
    sc += 0.7 if etym else 0
    sc += 0.8 if LEARNED_ETYM.search(etym) else 0
    sc += 0.5 if w["ipa"] else -0.5
    sc += 0.3 if w["audio"] else 0
    sc += 0.6 if any(set(s["labels"]) & LITERARY for s in senses) else 0
    sc += 0.3 if 6 <= len(w["word"]) <= 11 else 0
    sc += 0.2 if w["synonyms"] or any(s["synonyms"] for s in senses) else 0
    sc -= 0.3 * max(0, len(senses) - 8) / 4                   # very polysemous words are less crisp
    sc -= 0.4 * sum(1 for s in senses if set(s["labels"]) & SOFT_BAD) / len(senses)
    return round(sc, 3)


def app_entry(w, tier):
    """The shape the app reads (see lexichroma/lib/features/words/domain)."""
    return {
        "word": w["word"],
        "lang": w["lang"],
        "tier": tier,
        "ipa": w["ipa"],
        "audio": w["audio"],
        "etymology": w["etymology"],
        "meanings": [{"pos": m["pos"], "senses": [
            {k: s[k] for k in ("gloss", "examples", "labels", "synonyms")} for s in m["senses"]]}
            for m in w["meanings"]],
        "synonyms": w["synonyms"],
        "antonyms": w["antonyms"],
        "source": f"https://{'en' if w['lang'] == 'en' else 'fr'}.wiktionary.org/wiki/{w['word']}",
    }


def pools(lang, out_dir):
    out = Path(out_dir)
    out.mkdir(parents=True, exist_ok=True)
    with gzip.open(DATA / f"extract_{lang}.jsonl.gz", "rt", encoding="utf-8") as f:
        words = [json.loads(l) for l in f]
    scored = [(score(w), w) for w in words]
    scored = sorted([(s, w) for s, w in scored if s is not None], key=lambda x: -x[0])
    best = scored[: DAILY_SIZE + BONUS_SIZE]
    print(f"{lang}: {len(words):,} extracted, {len(scored):,} eligible, keeping {len(best):,}")

    by_tier = {1: [], 2: [], 3: []}
    for s, w in best:
        by_tier[tier_of(w["zipf"])].append(w)
    rng = random.Random(f"lexichroma-{lang}")
    for t in by_tier.values():
        rng.shuffle(t)

    # Daily calendar leans niche: rare and deep cuts, with a literate word now and then.
    pattern = [2, 3, 2, 1, 3, 2, 3]
    daily, i = [], 0
    while len(daily) < DAILY_SIZE and any(by_tier.values()):
        tier = pattern[i % len(pattern)]
        i += 1
        if not by_tier[tier]:
            tier = next(t for t in (2, 3, 1) if by_tier[t])
        daily.append(app_entry(by_tier[tier].pop(), tier))
    bonus = {f"tier{t}": [app_entry(w, t) for w in ws] for t, ws in by_tier.items()}

    meta = {"lang": lang, "calendar_start": CALENDAR_START.isoformat(), "count": len(daily),
            "license": "Wiktionary content, CC BY-SA 4.0 (via kaikki.org / wiktextract). Frequencies: wordfreq.",
            "generated": date.today().isoformat()}
    (out / f"{lang}_daily.json").write_text(json.dumps({"meta": meta, "words": daily}, ensure_ascii=False, separators=(",", ":")))
    (out / f"{lang}_bonus.json").write_text(json.dumps({"meta": {**meta, "count": sum(map(len, bonus.values()))}, "tiers": bonus},
                                                       ensure_ascii=False, separators=(",", ":")))

    review = [f"# {lang.upper()} — first 60 days of the calendar\n",
              "| # | word | tier | zipf | pos | first definition |", "|---|---|---|---|---|---|"]
    zipf_of = {w["word"]: w["zipf"] for _, w in best}
    for n, e in enumerate(daily[:60], 1):
        m = e["meanings"][0]
        review.append(f"| {n} | {e['word']} | {e['tier']} | {zipf_of[e['word']]:.2f} | {m['pos']} | {m['senses'][0]['gloss'][:90]} |")
    review.append(f"\nBonus pool sizes: " + ", ".join(f"{k}: {len(v)}" for k, v in bonus.items()))
    (HERE / f"review_{lang}.md").write_text("\n".join(review) + "\n")
    print(f"{lang}: daily {len(daily)} words, bonus " + ", ".join(f"{k} {len(v)}" for k, v in bonus.items()))


if __name__ == "__main__":
    args = sys.argv[1:]
    if args[:1] == ["extract"] and len(args) == 2:
        extract(args[1])
    elif args[:1] == ["pools"] and len(args) == 3:
        pools(args[1], args[2])
    elif args[:1] == ["all"] and len(args) == 2:
        for lang in ("en", "fr"):
            extract(lang)
            pools(lang, args[1])
    else:
        sys.exit(__doc__)
