"""FOB-0C LONGPROSE-DEV-V01 preparation (developmental; read-only inputs).

Source: the Python 3.13 standard documentation topics bundled with the installed interpreter (pydoc_data.topics;
Python Software Foundation licence; public technical documentation). It is independent of the GENESIS evaluation
populations. Firewall: no protected, sealed, custody or G0-T2 material is opened; duplicate checks compare 8-word
shingles only against the authorized exposed developmental corpora (S01 and R23 excerpts).

Segmentation: topic boundaries are section boundaries. Adjacent topics are merged until a section reaches 500 tokens
(word count x 1.3 as the token estimate); topics over 2,000 tokens are split at paragraph boundaries into chunks of
about 1,000 tokens. Every source topic and every split is recorded.

Writes: bench-dev/LONGPROSE_DEV_V01_MANIFEST.json, bench-dev/LONGPROSE_DEV_V01_STATS.json,
        bench-dev/LONGPROSE_DEV_V01_SECTIONS.json (sections with text), bench-dev/LONGPROSE_DEV_V01_SMOKE_QUERIES.json.
"""
import hashlib
import json
import re
from collections import Counter
from pathlib import Path

import pydoc_data.topics as topics_mod

HERE = Path(__file__).resolve().parent
ENG = HERE.parent
ROOT = HERE.parents[3]
D = HERE / "bench-dev"
D.mkdir(exist_ok=True)

TOK_PER_WORD = 1.3
MIN_TOK, MAX_TOK, SPLIT_TOK = 500, 2000, 1000


def tok(text):
    return int(len(text.split()) * TOK_PER_WORD)


def sha(s):
    return hashlib.sha256(s.encode("utf-8")).hexdigest()


topics = topics_mod.topics
order = sorted(topics.keys())
source_sha = sha("".join(topics[k] for k in order))

# 1. split over-long topics into paragraph chunks; keep topic provenance
pieces = []
for name in order:
    text = topics[name].strip()
    if tok(text) <= MAX_TOK:
        pieces.append({"topic": name, "part": 0, "text": text})
        continue
    paras = [p for p in re.split(r"\n\s*\n", text) if p.strip()]
    cur, part = [], 0
    for p in paras:
        cur.append(p)
        if tok("\n\n".join(cur)) >= SPLIT_TOK:
            pieces.append({"topic": name, "part": part, "text": "\n\n".join(cur)})
            cur, part = [], part + 1
    if cur:
        pieces.append({"topic": name, "part": part, "text": "\n\n".join(cur)})

# 2. merge adjacent pieces until each section is at least MIN_TOK (never beyond MAX_TOK)
sections = []
buf = []
for pc in pieces:
    cand = buf + [pc]
    joined = "\n\n".join(x["text"] for x in cand)
    if tok(joined) > MAX_TOK and buf:
        sections.append(buf)
        buf = [pc]
    else:
        buf = cand
    if tok("\n\n".join(x["text"] for x in buf)) >= MIN_TOK:
        sections.append(buf)
        buf = []
if buf:
    if sections and tok("\n\n".join(x["text"] for x in sections[-1] + buf)) <= MAX_TOK:
        sections[-1] = sections[-1] + buf
    else:
        sections.append(buf)

# 3. duplicate check: 8-word shingles against the exposed developmental corpora
def shingles(text, n=8):
    w = re.findall(r"[A-Za-z0-9_]+", text.lower())
    return {" ".join(w[i:i + n]) for i in range(len(w) - n + 1)}


exposed = set()
for path in [ROOT / "experiments" / "neon-standalone" / "instrument" / "s01_exhaustive_corpus.json",
             ENG / "gate4-v02" / "selection_v02" / "G4V2_CORPUS_V01.json"]:
    doc = json.loads(path.read_text(encoding="utf-8"))
    for d in doc["docs"]:
        exposed |= shingles(d.get("title", "") + " " + d.get("text", ""))
dup_sections = []
out_sections = []
for i, sec in enumerate(sections):
    text = "\n\n".join(x["text"] for x in sec)
    dup = len(shingles(text) & exposed)
    if dup > 0:
        dup_sections.append({"index": i, "shared_8gram_shingles": dup})
    out_sections.append({"section_id": f"LP-{i:04d}", "sources": [{"topic": x["topic"], "part": x["part"]} for x in sec],
                         "tokens_estimate": tok(text), "sha256": sha(text), "text": text})

# 4. statistics
lens = [s["tokens_estimate"] for s in out_sections]
lens_sorted = sorted(lens)
words_all = Counter()
for s in out_sections:
    words_all.update(re.findall(r"[A-Za-z_][A-Za-z0-9_]*", s["text"].lower()))
ident = sum(1 for s in out_sections if re.search(r"[A-Za-z0-9]+[-_][A-Za-z0-9]+", s["text"]))
stats = {
    "schema": "fob_v4.longprose_stats/v1", "sections": len(out_sections),
    "target_sections": "200-400 (NOT MET: source supplies 81 topics; see partial disposition)",
    "section_tokens_estimate": {"min": lens_sorted[0], "median": lens_sorted[len(lens_sorted) // 2], "max": lens_sorted[-1], "mean": round(sum(lens) / len(lens), 1)},
    "sections_in_500_2000_range": sum(1 for x in lens if MIN_TOK <= x <= MAX_TOK),
    "sections_out_of_range": [s["section_id"] for s in out_sections if not (MIN_TOK <= s["tokens_estimate"] <= MAX_TOK)],
    "distinct_terms": len(words_all), "total_term_occurrences": sum(words_all.values()),
    "top_terms": words_all.most_common(15),
    "terms_with_multi_occurrence_rate": round(sum(1 for t, c in words_all.items() if c > 1) / len(words_all), 4),
    "identifier_bearing_sections": ident,
    "pieces": len(pieces), "source_topics": len(order), "source_sha256": source_sha,
    "duplicate_check": {"against": ["S01 exposed corpus", "R23 exposed corpus"], "shingle_size_words": 8,
                        "sections_with_any_shared_shingle": dup_sections, "exposed_shingle_count": len(exposed)},
}

# 5. smoke-query instrument (structural stress; not relevance). Deterministic, from section content.
import random

rng = random.Random(20261201)
smoke = []
terms_by_sec = []
for s in out_sections:
    c = Counter(re.findall(r"[A-Za-z_][A-Za-z0-9_]{3,}", s["text"]))
    terms_by_sec.append((s["section_id"], [t for t, _ in c.most_common(40)], c))
kinds = ["multi_paragraph", "multi_occurrence", "identifier_compound", "heading_body", "high_frequency_anchor",
         "low_frequency_anchor", "mixed_group_count"]
for i in range(36):
    kind = kinds[i % len(kinds)]
    sid, top, c = terms_by_sec[(i * 7) % len(terms_by_sec)]
    rare = [t for t in c if c[t] == 1]
    if kind == "multi_occurrence":
        q = [t for t in top[:3]] + [top[5], top[9]]
    elif kind == "identifier_compound":
        cands = re.findall(r"[A-Za-z0-9]+[-_][A-Za-z0-9]+", out_sections[(i * 7) % len(out_sections)]["text"])
        q = (cands[:2] or top[:3]) + top[:3]
    elif kind == "high_frequency_anchor":
        q = top[:6]
    elif kind == "low_frequency_anchor":
        q = (rare[:3] or top[-3:]) + top[10:13]
    elif kind == "mixed_group_count":
        n = [4, 8, 12, 16, 20, 24, 28, 32][i // len(kinds) % 8]
        q = (top * 2)[:n]
    else:
        q = top[:4] + top[12:16]
    q = [x for x in q if x]
    smoke.append({"smoke_id": f"SQ-{i:02d}", "kind": kind, "section_hint": sid, "groups": len(q), "text": " ".join(q[:32]),
                  "purpose": "computational stress instrument; not a relevance judgment"})

(D / "LONGPROSE_DEV_V01_SECTIONS.json").write_text(json.dumps({"schema": "fob_v4.longprose_sections/v1", "sections": out_sections}, ensure_ascii=False, indent=1), encoding="utf-8", newline="\n")
(D / "LONGPROSE_DEV_V01_STATS.json").write_text(json.dumps(stats, indent=1), encoding="utf-8", newline="\n")
(D / "LONGPROSE_DEV_V01_SMOKE_QUERIES.json").write_text(json.dumps({"schema": "fob_v4.longprose_smoke/v1", "queries": smoke}, indent=1), encoding="utf-8", newline="\n")
manifest = {"schema": "fob_v4.longprose_manifest/v1", "developmental_only": True, "classification": "DEVELOPMENTAL_ONLY",
            "source": {"name": "Python 3.13 standard documentation topics (pydoc_data.topics)", "licence": "Python Software Foundation licence",
                       "origin": str(Path(topics_mod.__file__).name), "source_sha256": source_sha, "topics": len(order)},
            "selection_seed": 20261201, "segmentation": {"min_tokens": MIN_TOK, "max_tokens": MAX_TOK, "split_target": SPLIT_TOK, "token_estimate": "words x 1.3"},
            "sections": len(out_sections), "target_range": "200-400 (not met)",
            "sections_sha256": sha(json.dumps([s["sha256"] for s in out_sections])),
            "firewall": "no protected, sealed, custody or G0-T2 material opened; S01 and R23 exposed corpora used only for shingle duplicate checks",
            "smoke_queries": len(smoke)}
(D / "LONGPROSE_DEV_V01_MANIFEST.json").write_text(json.dumps(manifest, indent=1), encoding="utf-8", newline="\n")
print("sections", len(out_sections), "range ok", stats["sections_in_500_2000_range"], "median tokens", stats["section_tokens_estimate"]["median"],
      "dup sections", len(dup_sections), "smoke", len(smoke))
