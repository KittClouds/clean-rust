#!/usr/bin/env python3
"""Iteration 2 Step 1: Build label-blind corpus lexicon and deterministic CPU alternate queries."""
from __future__ import annotations

import json
import math
import re
import time
from collections import Counter, defaultdict
from pathlib import Path

from phoenix_safety import (
    STOPWORDS,
    has_digit_or_underscore,
    qps_tokenize_plain,
    qps_tokenize_with_protection,
    validate_alternate_query,
)

ROOT = Path(r"c:\code land\clean-rust")
IT0_ARTIFACTS = ROOT / "experiments" / "phoenix-contextual-retrieval-00" / "artifacts"
IT2_DIR = Path(__file__).resolve().parent
CACHE_DIR = IT2_DIR / "cache"

# Question / title scaffolding phrases stripped by distillation / phrase normalization
SCAFFOLDING_PREFIXES = (
    "what are the best ways to ",
    "what is the best way to ",
    "what is the difference between ",
    "what are some ways to ",
    "what are some good ",
    "how do i ",
    "how can i ",
    "how can you ",
    "how do you ",
    "how would you ",
    "how does ",
    "how do ",
    "what is the ",
    "what are the ",
    "what was the ",
    "which of the ",
    "can you ",
    "could you ",
    "why do ",
    "why does ",
    "why is ",
    "why are ",
    "find runs that ",
    "show notes about ",
    "where is ",
)

TITLE_SCAFFOLD_PHRASES = (
    "an experience report",
    "a case study",
    "a comprehensive review",
    "a literature review",
    "a systematic review",
    "a brief review",
    "a review of",
    "a review",
    "a survey of",
    "a study of",
)

# Strictly inflectional suffixes (plural / tense / aspect) for clean A1 morphological normalization;
# excludes derivational POS shifts like -ize/-ly/-ment/-er/-ation that turned 'modern'->'modernize' or 'financial'->'financially'.
INFLECTION_SUFFIXES = ("ies", "ied", "ing", "ed", "es", "s")


def conservative_stem(word: str) -> str:
    if not word.isalpha() or len(word) < 4:
        return word
    for suf in INFLECTION_SUFFIXES:
        if word.endswith(suf):
            base = word[: -len(suf)]
            if len(base) >= 3:
                return base
    # Handle trailing '-y' for len >= 5 after consonant (e.g. country -> countr <-> countries)
    if len(word) >= 5 and word.endswith("y") and word[-2] not in "aeiou":
        return word[:-1]
    return word


def build_inflection_buckets(df_map: dict[str, int]) -> dict[str, list[list]]:
    stems: dict[str, list[list]] = defaultdict(list)
    for w, c in df_map.items():
        if c >= 5 and w.isalpha() and len(w) >= 4 and w not in STOPWORDS:
            st = conservative_stem(w)
            if len(st) >= 3:
                stems[st].append([w, c])
    out = {}
    for st, items in stems.items():
        if len(items) >= 2:
            items.sort(key=lambda x: (-x[1], x[0]))
            out[st] = items[:6]
    return out


def load_or_build_corpus_lexicon() -> dict:
    """Read ONLY corpus JSONL files (zero queries or qrels read) to build label-blind DF/IDF & stem buckets."""
    lex_path = CACHE_DIR / "corpus_lexicon.json"
    if lex_path.is_file():
        cached = json.loads(lex_path.read_text(encoding="utf-8"))
        # Recompute strict inflectional buckets in ~0.5s without re-reading raw corpus JSONLs
        for ds_lex in cached["datasets"].values():
            ds_lex["stems"] = build_inflection_buckets(ds_lex["df"])
        return cached

    t0 = time.perf_counter()
    # Read strictly corpus_path strings per dataset (never touch queries/relevant_docs)
    manifest = json.loads((IT0_ARTIFACTS / "partition_manifest.json").read_text(encoding="utf-8"))
    datasets_out: dict[str, dict] = {}
    global_df: Counter[str] = Counter()
    global_docs = 0

    for ds_name, meta in manifest["selected_corpora"].items():
        corpus_path = meta["corpus_path"]
        df: Counter[str] = Counter()
        n_docs = 0
        with open(corpus_path, "r", encoding="utf-8") as f:
            for line in f:
                if not line.strip():
                    continue
                row = json.loads(line)
                n_docs += 1
                toks = set(qps_tokenize_plain(row.get("title", "") + " " + row.get("text", "")))
                df.update(toks)
        global_docs += n_docs
        global_df.update(df)

        df_filtered = {w: c for w, c in df.items() if c >= 2}
        idf = {w: math.log((n_docs + 1.0) / (c + 1.0)) + 1.0 for w, c in df_filtered.items()}
        stem_buckets = build_inflection_buckets(df_filtered)

        datasets_out[ds_name] = {
            "n_docs": n_docs,
            "df": df_filtered,
            "idf": idf,
            "stems": stem_buckets,
        }
        print(f"  Lexicon {ds_name:10s}: n_docs={n_docs:6d}, vocab(df>=2)={len(idf):6d}, stem_buckets={len(stem_buckets):5d}", flush=True)

    global_idf = {w: math.log((global_docs + 1.0) / (c + 1.0)) + 1.0 for w, c in global_df.items() if c >= 2}
    lex_doc = {
        "schema": "phoenix.contextual_retrieval_02.corpus_lexicon/v2",
        "elapsed_seconds": round(time.perf_counter() - t0, 2),
        "datasets": datasets_out,
        "global_idf": global_idf,
    }
    CACHE_DIR.mkdir(parents=True, exist_ok=True)
    lex_path.write_text(json.dumps(lex_doc), encoding="utf-8")
    return lex_doc


def find_morph_siblings(word: str, ds_lex: dict) -> list[str]:
    """Return attested corpus inflectional siblings sharing stem, 4-char prefix, and strong attestation."""
    if not word.isalpha() or len(word) < 4 or word in STOPWORDS:
        return []
    st = conservative_stem(word)
    items = ds_lex["stems"].get(st)
    if not items:
        return []
    df_self = ds_lex["df"].get(word, 0)
    pref4 = word[:4]
    # Keep siblings that are either base/short form OR reasonably common (>= max(5, 0.2*df_self))
    out = [
        w for w, c in items
        if w != word and len(w) >= 4 and w[:4] == pref4 and (len(w) <= len(word) or c >= max(10, int(0.2 * df_self)))
    ]
    return out


# Compound split/join candidates detected via raw text hyphens or attested corpus compounds
COMPOUND_RE = re.compile(r"\b([a-zA-Z]{2,})-([a-zA-Z]{2,})\b")


def gen_a1_morph_decompound(orig_text: str, ds_lex: dict) -> list[str]:
    tok_objs = qps_tokenize_with_protection(orig_text)[:128]
    toks = [t["token"] for t in tok_objs]
    if not toks:
        return []

    df_map = ds_lex["df"]
    idf_map = ds_lex["idf"]

    # Map attested hyphenated compounds in raw text -> merged compound (if in corpus df>=2)
    hyphen_merges: dict[tuple[str, str], str] = {}
    for m in COMPOUND_RE.finditer(orig_text.lower()):
        a, b = m.group(1), m.group(2)
        joined = a + b
        if joined in df_map:
            hyphen_merges[(a, b)] = joined

    # Also detect single long compound tokens >= 8 chars that split into 2 attested tokens (df>=10)
    split_map: dict[str, tuple[str, str]] = {}
    for t in toks:
        if t.isalpha() and len(t) >= 8 and t not in split_map:
            best_split = None
            best_score = 0
            for k in range(3, len(t) - 2):
                left, right = t[:k], t[k:]
                if left not in STOPWORDS and right not in STOPWORDS:
                    dl, dr = df_map.get(left, 0), df_map.get(right, 0)
                    if dl >= 10 and dr >= 10:
                        sc = min(dl, dr)
                        if sc > best_score:
                            best_score = sc
                            best_split = (left, right)
            if best_split is not None and df_map.get(t, 0) < 200:
                split_map[t] = best_split

    # Build Alt 1: join hyphenated compounds if attested + replace top content tokens with highest-DF sibling
    alt1 = []
    i = 0
    changed1 = False
    while i < len(toks):
        if i + 1 < len(toks) and (toks[i], toks[i + 1]) in hyphen_merges:
            alt1.append(hyphen_merges[(toks[i], toks[i + 1])])
            changed1 = True
            i += 2
            continue
        t = toks[i]
        is_prot = tok_objs[i]["protected"]
        if not is_prot:
            sibs = find_morph_siblings(t, ds_lex)
            if sibs and sibs[0] != t:
                alt1.append(sibs[0])
                changed1 = True
            elif t in split_map:
                alt1.extend(split_map[t])
                changed1 = True
            else:
                alt1.append(t)
        else:
            alt1.append(t)
        i += 1

    # Build Alt 2: secondary shortest/base morphological sibling (or split compounds only)
    alt2 = []
    changed2 = False
    for idx, t in enumerate(toks):
        if tok_objs[idx]["protected"]:
            alt2.append(t)
            continue
        sibs = find_morph_siblings(t, ds_lex)
        # Prefer shortest sibling distinct from alt1 choice
        if len(sibs) >= 2:
            pick = min(sibs[1:], key=lambda w: (len(w), -df_map.get(w, 0)))
            alt2.append(pick)
            changed2 = True
        elif sibs and not changed1:
            alt2.append(sibs[0])
            changed2 = True
        elif t in split_map and split_map[t][0] not in alt1:
            alt2.extend(split_map[t])
            changed2 = True
        else:
            alt2.append(t)

    # For very long queries (>25 toks), strip stopwords from alternate so BM25F coverage doesn't dilute
    out: list[str] = []
    for cand_toks, ch in ((alt1, changed1), (alt2, changed2)):
        if not ch:
            continue
        if len(toks) > 25:
            # Keep protected tokens + high-IDF content tokens (top 14 by idf)
            kept = [
                w for w in cand_toks
                if has_digit_or_underscore(w) or (w not in STOPWORDS and len(w) > 1)
            ]
            # Rank by corpus idf while preserving order of top 14 unique
            seen = set()
            uniq = []
            for w in kept:
                if w not in seen:
                    seen.add(w)
                    uniq.append(w)
            top_w = set(sorted(uniq, key=lambda w: -(100.0 if has_digit_or_underscore(w) else idf_map.get(w, 1.0)))[:14])
            cand_toks = [w for w in uniq if w in top_w]
        txt = " ".join(cand_toks[:128])
        ok, _, norm = validate_alternate_query(orig_text, txt, allow_named_disease_aliases=False)
        if ok and norm not in out:
            out.append(norm)
    return out[:2]


def strip_scaffolding(lower_text: str) -> str:
    s = lower_text.strip()
    for p in SCAFFOLDING_PREFIXES:
        if s.startswith(p):
            s = s[len(p):]
            break
    for tp in TITLE_SCAFFOLD_PHRASES:
        s = s.replace(tp, " ")
    return s


def gen_a2_salient_distill(orig_text: str, ds_lex: dict) -> list[str]:
    tok_objs = qps_tokenize_with_protection(orig_text)[:128]
    toks = [t["token"] for t in tok_objs]
    if not toks:
        return []
    idf_map = ds_lex["idf"]
    df_map = ds_lex["df"]

    # Distill strictly from the first 128 QPS tokens (matching L0's window) while honoring scaffolding removal
    if len(qps_tokenize_with_protection(orig_text)) <= 128:
        stripped_toks = qps_tokenize_plain(strip_scaffolding(orig_text.lower()))
    else:
        stripped_toks = list(toks)
    tf = Counter(t for t in stripped_toks if t not in STOPWORDS and len(t) > 1)
    if not tf:
        tf = Counter(t for t in toks if t not in STOPWORDS and len(t) > 1)
    if not tf:
        return []

    prot_set = {t["token"] for t in tok_objs if t["protected"]}
    n_orig = len(toks)
    k_keep = 10 if n_orig > 25 else (6 if n_orig >= 9 else len(tf))

    # Score unique tokens by protected boost + tf*idf
    uniq_ordered = []
    seen = set()
    for w in stripped_toks:
        if w in tf and w not in seen:
            seen.add(w)
            uniq_ordered.append(w)
    # Ensure all protected tokens from orig included
    for pt in prot_set:
        if pt not in seen:
            seen.add(pt)
            uniq_ordered.append(pt)

    ranked = sorted(
        uniq_ordered,
        key=lambda w: (-(1000.0 if w in prot_set else tf[w] * idf_map.get(w, 4.0)), uniq_ordered.index(w)),
    )
    keep_set = set(ranked[:k_keep]) | prot_set
    alt1_toks = [w for w in uniq_ordered if w in keep_set]
    alt1_txt = " ".join(alt1_toks)

    # Alt 2: for long (>25) queries: first sentence content + top-6 IDF from remainder;
    # for short/medium (<=25): salient core normalized to highest-DF morph siblings (or top-4 narrow core)
    alt2_txt = ""
    if n_orig > 25:
        first_sent = re.split(r"[.!?\n]+", orig_text, maxsplit=1)[0]
        fs_toks = [w for w in qps_tokenize_plain(first_sent) if w not in STOPWORDS and len(w) > 1]
        fs_seen = set(fs_toks)
        extra = [w for w in ranked if w not in fs_seen][:6]
        alt2_toks = fs_toks[:12] + extra
        # Ensure protected preserved
        for pt in prot_set:
            if pt not in alt2_toks:
                alt2_toks.append(pt)
        alt2_txt = " ".join(alt2_toks[:128])
    else:
        alt2_toks = []
        changed_morph = False
        for w in alt1_toks:
            if w in prot_set:
                alt2_toks.append(w)
            else:
                sibs = find_morph_siblings(w, ds_lex)
                if sibs and sibs[0] != w:
                    alt2_toks.append(sibs[0])
                    changed_morph = True
                else:
                    alt2_toks.append(w)
        if not changed_morph and len(alt1_toks) >= 5:
            # Narrow core: top 4 highest-IDF tokens
            top4 = set(ranked[:4]) | prot_set
            alt2_toks = [w for w in alt1_toks if w in top4]
        alt2_txt = " ".join(alt2_toks)

    out: list[str] = []
    for cand in (alt1_txt, alt2_txt):
        if cand:
            ok, _, norm = validate_alternate_query(orig_text, cand, allow_named_disease_aliases=False)
            if ok and norm not in out:
                out.append(norm)
    return out[:2]


# Clean, auditable phrase & domain terminology rewrite table (zero BEIR qrel inspection)
PHRASE_RULES_STRICT: list[tuple[re.Pattern[str], list[str]]] = [
    # Iteration 0 phrase_proposals.json
    (re.compile(r"\bafter[- ]tax\b"), ["net"]),
    (re.compile(r"\be[- ]commerce\b"), ["e trade", "ecommerce"]),
    (re.compile(r"\be[- ]trade\b"), ["e commerce"]),
    (re.compile(r"\bno one\b"), ["none"]),
    # Phoenix engineering phrasal verbs (Workstream A multiword paraphrases)
    (re.compile(r"\brolled back\b"), ["reverted"]),
    (re.compile(r"\bout of memory\b"), ["oom"]),
    (re.compile(r"\bshut down\b"), ["terminated"]),
    (re.compile(r"\bgave up\b"), ["aborted"]),
    (re.compile(r"\bspin up\b"), ["launch"]),
    (re.compile(r"\btear down\b"), ["destroy"]),
    (re.compile(r"\bfall back\b"), ["revert"]),
    (re.compile(r"\bcheck in\b"), ["commit"]),
    # General English & CS/SciDocs multiword terminology
    (re.compile(r"\bdifference between\b"), ["vs comparison"]),
    (re.compile(r"\bpros and cons\b"), ["advantages disadvantages"]),
    (re.compile(r"\blose weight\b"), ["weight loss"]),
    (re.compile(r"\bside effects?\b"), ["adverse effects"]),
    (re.compile(r"\bremote sensing\b"), ["remotely sensed"]),
    (re.compile(r"\bremotely sensed\b"), ["remote sensing"]),
    (re.compile(r"\bsentiment analysis\b"), ["opinion mining"]),
    (re.compile(r"\bmachine learning\b"), ["ml"]),
    (re.compile(r"\bnatural language processing\b"), ["nlp"]),
    (re.compile(r"\bartificial intelligence\b"), ["ai"]),
    (re.compile(r"\bdeep learning\b"), ["neural network"]),
    (re.compile(r"\bsoftware defects?\b"), ["software bugs"]),
    (re.compile(r"\bpredicting defects?\b"), ["defect prediction bug"]),
    (re.compile(r"\bcross[- ]protection\b"), ["cross immunity"]),
    (re.compile(r"\bsocial distancing\b"), ["physical distancing"]),
    (re.compile(r"\bface masks?\b"), ["respirator"]),
    (re.compile(r"\bself[- ]driving\b"), ["autonomous vehicle"]),
    (re.compile(r"\bglobal warming\b"), ["climate change"]),
    (re.compile(r"\bclimate change\b"), ["global warming"]),
    (re.compile(r"\bsolar power\b"), ["photovoltaic energy"]),
    (re.compile(r"\bcapital punishment\b"), ["death penalty"]),
    (re.compile(r"\bdeath penalty\b"), ["capital punishment"]),
    (re.compile(r"\bgun control\b"), ["firearm regulation"]),
    (re.compile(r"\bsame[- ]sex marriage\b"), ["gay marriage"]),
    (re.compile(r"\bgay marriage\b"), ["same sex marriage"]),
    (re.compile(r"\bhealth care\b"), ["healthcare"]),
    (re.compile(r"\bhealthcare\b"), ["health care"]),
    (re.compile(r"\bvegetarianism\b"), ["vegetarian diet"]),
    (re.compile(r"\bgoing veggie\b"), ["vegetarian"]),
    (re.compile(r"\bmortality rate\b"), ["death rate"]),
    (re.compile(r"\bcell phone\b"), ["mobile phone smartphone"]),
]

PHRASE_RULES_BIO_ALIASES: list[tuple[re.Pattern[str], list[str]]] = [
    (re.compile(r"\bcovid[- ]?19\b"), ["sars cov 2 coronavirus", "coronavirus"]),
    (re.compile(r"\bsars[- ]?cov[- ]?2\b"), ["covid 19 coronavirus", "coronavirus"]),
    (re.compile(r"\bsars[- ]?cov2\b"), ["covid 19 coronavirus", "coronavirus"]),
    (re.compile(r"\bcoronavirus\b"), ["covid 19 sars cov 2", "sars cov 2"]),
]


def distill_with_phrase_rewrites(
    orig_text: str,
    ds_lex: dict,
    allow_named_disease_aliases: bool,
) -> list[str]:
    tok_objs = qps_tokenize_with_protection(orig_text)[:128]
    if not tok_objs:
        return []
    # Restrict rewrite text window to the leading ~128 QPS tokens so long essays don't rewrite trailing footnotes
    words_prefix = re.findall(r"\S+", orig_text)
    prefix_text = orig_text if len(tok_objs) < 128 else " ".join(words_prefix[:140])
    lower = prefix_text.lower()
    rules = PHRASE_RULES_STRICT + (PHRASE_RULES_BIO_ALIASES if allow_named_disease_aliases else [])

    prot_toks = [t["token"] for t in tok_objs if t["protected"]]
    orig_set = {t["token"] for t in tok_objs}
    idf_map = ds_lex["idf"]

    # Check if any rule fires; single-pass non-chaining replacement via temporary placeholders!
    rewritten_variants: list[str] = []
    for opt_idx in (0, 1):
        txt = lower
        placeholders: dict[str, str] = {}
        for r_idx, (pat, reps) in enumerate(rules):
            if pat.search(txt):
                ph = f" __phr_{r_idx}__ "
                rep = reps[min(opt_idx, len(reps) - 1)]
                placeholders[f"__phr_{r_idx}__"] = rep
                txt = pat.sub(ph, txt)
        if not placeholders:
            continue
        for ph_key, rep in placeholders.items():
            txt = txt.replace(ph_key, f" {rep} ")

        cleaned = strip_scaffolding(txt)
        ctoks = qps_tokenize_plain(cleaned)
        kept = [w for w in ctoks if w not in STOPWORDS and (len(w) > 1 or w.isdigit())]
        for pt in prot_toks:
            if pt not in kept and (not allow_named_disease_aliases or pt not in {"covid", "19", "sars", "cov2", "cov", "2", "coronavirus"}):
                kept.append(pt)
        if len(kept) > 14:
            seen = set()
            uniq = [w for w in kept if not (w in seen or seen.add(w))]
            top_w = set(sorted(uniq, key=lambda w: -(50.0 if w not in orig_set else idf_map.get(w, 4.0)))[:14])
            kept = [w for w in uniq if w in top_w]
        cand = " ".join(kept[:128])
        ok, _, norm = validate_alternate_query(orig_text, cand, allow_named_disease_aliases=allow_named_disease_aliases)
        if ok and norm not in rewritten_variants:
            rewritten_variants.append(norm)
    return rewritten_variants[:2]


def build_union_adv_lexicon(lex_doc: dict) -> dict:
    df_sum: Counter[str] = Counter()
    stems: dict[str, dict[str, int]] = defaultdict(dict)
    for ds_lex in lex_doc["datasets"].values():
        df_sum.update(ds_lex["df"])
        for st, items in ds_lex["stems"].items():
            for w, c in items:
                stems[st][w] = stems[st].get(w, 0) + c
    stems_sorted = {st: sorted([[w, c] for w, c in mp.items()], key=lambda x: (-x[1], x[0])) for st, mp in stems.items()}
    return {
        "df": dict(df_sum),
        "idf": lex_doc["global_idf"],
        "stems": stems_sorted,
    }


def main() -> int:
    t0 = time.perf_counter()
    print("1/3 Building/loading label-blind corpus lexicon...", flush=True)
    lex_doc = load_or_build_corpus_lexicon()
    adv_lex = build_union_adv_lexicon(lex_doc)

    # Read ONLY DEVELOPMENT query texts & IDs (never touch qrels/relevant_docs)
    dev = json.loads((IT0_ARTIFACTS / "dev_queries_and_qrels.json").read_text(encoding="utf-8"))
    adv_cases = []
    with (IT0_ARTIFACTS / "phoenix_dev_adversarial_suite.jsonl").open("r", encoding="utf-8") as f:
        for line in f:
            if line.strip():
                adv_cases.append(json.loads(line))

    arms = {
        "A1_Morph_Decompound": defaultdict(list),
        "A2_Salient_Distill": defaultdict(list),
        "A3_Phrase_Term_Strict": defaultdict(list),
        "A3_Phrase_Term_Bio": defaultdict(list),
        "A123_Combined_CPU": defaultdict(list),
    }
    timings_ms = {k: 0.0 for k in arms}
    per_ds_fired = {k: Counter() for k in arms}

    print("2/3 Generating deterministic alternate queries on 10,363 BEIR DEV queries...", flush=True)
    for ds_name in ["arguana", "quora", "trec-covid", "scidocs"]:
        ds_lex = lex_doc["datasets"][ds_name]
        for q in dev["datasets"][ds_name]["queries"]:
            qid = q["query_id"]
            text = q["text"]

            ta = time.perf_counter()
            a1 = gen_a1_morph_decompound(text, ds_lex)
            timings_ms["A1_Morph_Decompound"] += (time.perf_counter() - ta) * 1000.0

            tb = time.perf_counter()
            a2 = gen_a2_salient_distill(text, ds_lex)
            timings_ms["A2_Salient_Distill"] += (time.perf_counter() - tb) * 1000.0

            tc = time.perf_counter()
            a3s = distill_with_phrase_rewrites(text, ds_lex, allow_named_disease_aliases=False)
            timings_ms["A3_Phrase_Term_Strict"] += (time.perf_counter() - tc) * 1000.0

            td = time.perf_counter()
            a3b = distill_with_phrase_rewrites(text, ds_lex, allow_named_disease_aliases=True)
            timings_ms["A3_Phrase_Term_Bio"] += (time.perf_counter() - td) * 1000.0

            # A123_Combined_CPU: prioritize A3_Bio rewrite + A2_Salient_Distill (or A1 if A2 empty)
            comb: list[str] = []
            for cand in (a3b[:1] + a2[:2] + a1[:1]):
                if cand and cand not in comb:
                    comb.append(cand)
                if len(comb) >= 2:
                    break

            for aname, cands in (
                ("A1_Morph_Decompound", a1),
                ("A2_Salient_Distill", a2),
                ("A3_Phrase_Term_Strict", a3s),
                ("A3_Phrase_Term_Bio", a3b),
                ("A123_Combined_CPU", comb),
            ):
                if cands:
                    per_ds_fired[aname][ds_name] += 1
                    arms[aname][ds_name].append((qid, cands))

    timings_ms["A123_Combined_CPU"] = timings_ms["A2_Salient_Distill"] + timings_ms["A3_Phrase_Term_Bio"]

    # Also generate and save alternates on the 36 Phoenix adversarial DEV cases
    adv_out: dict[str, list[dict]] = {k: [] for k in arms}
    for c in adv_cases:
        qtxt = c["query"]
        a1 = gen_a1_morph_decompound(qtxt, adv_lex)
        a2 = gen_a2_salient_distill(qtxt, adv_lex)
        a3s = distill_with_phrase_rewrites(qtxt, adv_lex, allow_named_disease_aliases=False)
        a3b = distill_with_phrase_rewrites(qtxt, adv_lex, allow_named_disease_aliases=True)
        comb = []
        for cand in (a3b[:1] + a2[:2] + a1[:1]):
            if cand and cand not in comb:
                comb.append(cand)
            if len(comb) >= 2:
                break
        for aname, cands in (
            ("A1_Morph_Decompound", a1),
            ("A2_Salient_Distill", a2),
            ("A3_Phrase_Term_Strict", a3s),
            ("A3_Phrase_Term_Bio", a3b),
            ("A123_Combined_CPU", comb),
        ):
            adv_out[aname].append({
                "id": c["id"],
                "category": c["category"],
                "expected_gate": c["expected_gate"],
                "query": qtxt,
                "alternates": cands,
            })

    print("3/3 Writing alternate JSONL files & receipt...", flush=True)
    receipt = {
        "schema": "phoenix.contextual_retrieval_02.cpu_alts_receipt/v1",
        "elapsed_seconds": round(time.perf_counter() - t0, 2),
        "total_dev_queries": 10363,
        "arms": {},
    }
    for aname, ds_map in arms.items():
        out_path = CACHE_DIR / f"alts_{aname}.jsonl"
        n_rows = 0
        n_alts = 0
        with out_path.open("w", encoding="utf-8", newline="\n") as f:
            for ds_name in ["arguana", "quora", "trec-covid", "scidocs"]:
                for qid, cands in ds_map.get(ds_name, ()):
                    n_rows += 1
                    n_alts += len(cands)
                    f.write(json.dumps({"dataset": ds_name, "query_id": qid, "alternates": cands}) + "\n")
        gen_us_per_q = (timings_ms[aname] * 1000.0) / 10363.0
        receipt["arms"][aname] = {
            "path": str(out_path),
            "firing_queries": n_rows,
            "total_alternates": n_alts,
            "per_dataset_firing": dict(per_ds_fired[aname]),
            "cpu_gen_ms_total": round(timings_ms[aname], 1),
            "cpu_gen_us_per_query": round(gen_us_per_q, 1),
        }
        print(f"  {aname:22s}: fired={n_rows:5d}/10363, alts={n_alts:5d}, per_ds={dict(per_ds_fired[aname])}, gen={gen_us_per_q:.1f} us/q", flush=True)

    (CACHE_DIR / "adv_36_cpu_alts.json").write_text(json.dumps(adv_out, indent=2), encoding="utf-8")
    (CACHE_DIR / "cpu_alts_receipt.json").write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
