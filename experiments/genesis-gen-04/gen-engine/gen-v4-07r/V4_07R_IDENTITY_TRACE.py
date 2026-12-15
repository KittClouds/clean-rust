"""V4-07R Step 0 (read-only): identity-transport trace for Q29 and its six posting-unreachable pairs.

Static reconstruction only. No engine run, no retrieval, no scoring. Emulates, from the source logic
of gen-engine/src (tokenize_qps_exact, scan_compound_spans, compound_surface_key/identity_key,
extract_compound_canonical_aliases, build_acq_groups with COMPOUND_V02, and the frozen group build)
the query groups and document-side keys, and classifies identifier variants found in the exposed
S01 corpus into the V4-07R information-contract classes.

Labels in the output: MEASURED (read from existing ledgers), SOURCE (read from code), RECONSTRUCTED
(static emulation of engine logic on the same strings; not validated against an engine trace).
"""
import json
import re
from pathlib import Path

HERE = Path(__file__).resolve().parent
NEON = HERE.parents[2] / "neon-standalone" / "instrument"
GEN = HERE.parent
LEDGER = GEN / "gen-v4-07-step0" / "V4_07_RESIDUAL_LEDGER_V01.json"

QUERY_ID = "Q29"
SIX_PAIRS = ["DOC-001", "DOC-016", "DOC-021", "DOC-022", "DOC-026", "DOC-031"]


def tokenize_qps_exact(text):
    """Port of pack_eval::tokenize_qps_exact: lowercase runs of alphanumeric or '_'."""
    out, cur = [], []
    for ch in text:
        if ch.isalnum() or ch == "_":
            cur.append(ch.lower())
        else:
            if cur:
                out.append("".join(cur))
                cur = []
    if cur:
        out.append("".join(cur))
    return out


def scan_compound_spans(text):
    """Port of acq_v01::scan_compound_spans: [A-Za-z0-9]+([_-][A-Za-z0-9]+)+ runs, 2..6 segments,
    not purely numeric, not glued to non-ASCII alphanumerics."""
    spans = []
    for m in re.finditer(r"[A-Za-z0-9_\-]+", text):
        run = m.group(0)
        s, e = m.start(), m.end()
        # trim leading/trailing separators
        while run and run[0] in "_-":
            run = run[1:]
            s += 1
        while run and run[-1] in "_-":
            run = run[:-1]
            e -= 1
        if not run:
            continue
        segs = re.split(r"[_-]", run)
        if any(seg == "" for seg in segs):
            continue
        if not (2 <= len(segs) <= 6):
            continue
        if all(seg.isdigit() for seg in segs):
            continue
        spans.append({"start": s, "end": e, "text": run, "segments": len(segs)})
    return spans


def compound_keys(span_text):
    surface = "cs:" + span_text.lower()
    identity = "cx:" + "|".join(seg.lower() for seg in re.split(r"[_-]", span_text))
    return surface, identity


def extract_aliases(text):
    """Port of engine::extract_compound_canonical_aliases (delimiters include '.')."""
    out = []
    for raw in re.split(r"[\s.,!?;:()\[\]{}\"']+", text):
        if not raw or not any(c.isalnum() for c in raw):
            continue
        parts = []
        for seg in re.split(r"[_-]", raw):
            if not seg:
                continue
            chars = list(seg)
            start = 0
            for i in range(1, len(chars)):
                prev, cur = chars[i - 1], chars[i]
                if cur.isupper() and (prev.islower() or prev.isdigit()):
                    parts.append("".join(chars[start:i]).lower())
                    start = i
            tail = "".join(chars[start:]).lower()
            if tail:
                parts.append(tail)
        if len(parts) >= 2 and all(p.isalnum() for p in parts):
            out.append("id:" + "|".join(parts))
    return out


def query_groups(query):
    """Frozen (per-token) and GEN-ACQ v02 (compound-merged) group structure for a query."""
    toks = tokenize_qps_exact(query)
    comps = scan_compound_spans(query)
    # token index of each compound span: count raw tokens before its start
    frozen = [{"group": i, "token": t, "kind": "lexical"} for i, t in enumerate(toks)]
    acq, t_idx = [], 0
    consumed = set()
    for c in comps:
        before = tokenize_qps_exact(query[: c["start"]])
        t0 = len(before)
        seg_toks = tokenize_qps_exact(c["text"])
        t1 = t0 + len(seg_toks)
        consumed.update(range(t0, t1))
        surf, ident = compound_keys(c["text"])
        acq.append({"group": t0, "token_range": [t0, t1], "kind": "compound_v02", "span": c["text"],
                    "surface_key": surf, "identity_key": ident, "fragment_credit": False,
                    "fragments_in_group": []})
    for i, t in enumerate(toks):
        if i in consumed:
            continue
        acq.append({"group": i, "token_range": [i, i + 1], "kind": "lexical", "token": t})
    acq.sort(key=lambda g: g["group"])
    return {"tokens": toks, "compound_spans": comps, "frozen_groups": frozen, "acq_v02_groups": acq}


def main():
    s01 = json.loads((NEON / "s01_exhaustive_corpus.json").read_text(encoding="utf-8"))["docs"]
    queries = {q["query_id"]: q for q in json.loads((NEON / "s01_exhaustive_queries.json").read_text(encoding="utf-8"))["queries"]}
    docs = {d["doc_id"]: d for d in s01}
    ledger = json.loads(LEDGER.read_text(encoding="utf-8"))
    measured_acq = ledger["populations"]["S01"]["pairs"]

    qtext = queries[QUERY_ID]["query_text"]
    groups = query_groups(qtext)

    pair_rows = []
    for did in SIX_PAIRS:
        text = docs[did]["title"] + " " + docs[did]["text"]
        doc_toks = tokenize_qps_exact(text)
        doc_aliases = extract_aliases(text)
        doc_comps = scan_compound_spans(text)
        # positional adjacency of the query fragments v2 and 01 in the document token stream
        adj = [i for i in range(len(doc_toks) - 1) if doc_toks[i] == "v2" and doc_toks[i + 1] == "01"]
        notation = sorted(set(m.group(0) for m in re.finditer(r"[Vv]2[.\-_ ]?0?1\b", text)))
        frag_hits = sorted({t for t in ("v2", "01") if t in doc_toks})
        acq_key_hits = []
        for g in groups["acq_v02_groups"]:
            if g["kind"] == "compound_v02":
                if g["surface_key"] in {("cs:" + c["text"].lower()) for c in doc_comps}:
                    acq_key_hits.append("surface")
                if g["identity_key"] in {compound_keys(c["text"])[1] for c in doc_comps}:
                    acq_key_hits.append("identity")
                if any(a == "id:v2|01" for a in doc_aliases):
                    acq_key_hits.append("alias")
        measured = measured_acq.get(f"GEN-ACQ-v02|{QUERY_ID}|{did}")
        pair_rows.append({
            "doc_id": did,
            "grade": measured["grade"] if measured else None,
            "relation_tag": measured["relation_tag"] if measured else None,
            "MEASURED_acq_v02_class": measured["class"] if measured else None,
            "SOURCE_acq_v02_compound_keys_hit": sorted(set(acq_key_hits)),
            "RECONSTRUCTED_doc_compound_spans": [c["text"] for c in doc_comps],
            "RECONSTRUCTED_doc_alias_keys": doc_aliases,
            "RECONSTRUCTED_frozen_fragment_tokens_present": frag_hits,
            "RECONSTRUCTED_positional_adjacent_v2_01": len(adj),
            "SURFACE_notation_forms": notation,
        })

    # Negative-control inventory: identifier-shaped variants across the S01 corpus.
    pattern = re.compile(r"(?<![A-Za-z0-9])([A-Za-z]{0,4}\d+(?:[._\-]\d+)+[A-Za-z]?)(?![A-Za-z0-9])")
    variants = {}
    for did, d in docs.items():
        for m in pattern.finditer(d["title"] + " " + d["text"]):
            v = m.group(1)
            variants.setdefault(v, set()).add(did)
    rel_docs = set(SIX_PAIRS)
    neg = []
    for v, dset in sorted(variants.items(), key=lambda kv: (-len(kv[1]), kv[0])):
        cls = classify_variant(v)
        neg.append({"variant": v, "doc_count": len(dset), "docs": sorted(dset)[:8], "class": cls,
                    "in_six_pair_docs": sorted(dset & rel_docs)})

    out = {
        "schema": "genesis.v4_07r.identity_trace/v1",
        "query": {"query_id": QUERY_ID, "text": qtext, "tokens": groups["tokens"], "compound_spans": groups["compound_spans"]},
        "frozen_group_count": len(groups["frozen_groups"]),
        "acq_v02_group_count": len(groups["acq_v02_groups"]),
        "acq_v02_groups": groups["acq_v02_groups"],
        "frozen_groups": groups["frozen_groups"],
        "six_pairs": pair_rows,
        "identifier_variants_S01": neg,
        "labels": {"MEASURED": "existing ledger rows (GEN-ACQ-v02 class)", "SOURCE": "code path read in src/direct_runtime.rs build_acq_groups and acq_v01.rs COMPOUND_V02",
                   "RECONSTRUCTED": "static emulation of tokenizer, compound scan and alias extraction on these strings; not validated against an engine trace"},
    }
    (HERE / "V4_07R_IDENTITY_TRACE_V01.json").write_text(json.dumps(out, indent=1, ensure_ascii=False), encoding="utf-8", newline="\n")
    print("frozen groups", out["frozen_group_count"], "acq v02 groups", out["acq_v02_group_count"])
    for r in pair_rows:
        print(r["doc_id"], r["MEASURED_acq_v02_class"], r["SOURCE_acq_v02_compound_keys_hit"], r["RECONSTRUCTED_frozen_fragment_tokens_present"], r["RECONSTRUCTED_positional_adjacent_v2_01"], r["SURFACE_notation_forms"])
    print("identifier variants", len(neg))


def classify_variant(v):
    """V4-07R information-contract class relative to the target identifier V2-01 (Q29).

    A bare numeric form (2.01) is a decimal value, not an identifier; only a v-prefixed form is
    an identifier candidate for notation correspondence.
    """
    t = v.lower()
    prefixed = t.startswith("v")
    if re.fullmatch(r"v2-01", t):
        return "EXACT_SURFACE_TARGET"
    if prefixed and re.fullmatch(r"v2[._\-]01", t):
        return "PLAUSIBLE_NOTATION_CORRESPONDENCE"
    if prefixed and re.fullmatch(r"v2[._\-]01[a-z]+", t):
        return "INCOMPATIBLE_RELEASE_SUFFIX"
    if prefixed and re.fullmatch(r"v2[._\-]\d+", t):
        return "ADJACENT_IDENTIFIER"
    if re.fullmatch(r"v?\d+(\.\d+){2,}", t):
        return "VERSION_NUMBER"
    if re.fullmatch(r"\d+[._\-]\d+", t):
        return "DECIMAL_OR_NUMERIC_VALUE"
    return "OTHER_IDENTIFIER_SHAPE"


if __name__ == "__main__":
    main()
