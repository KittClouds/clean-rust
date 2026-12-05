#!/usr/bin/env python3
"""ROB-01A label-blind observers (F, I, S, O, C_PARTIAL, C_WRONG, C_ORDER).

Input: a native export (raw/rob01a/export_<split>.json, from rob01a_export.rs) and the runtime worlds file
(inputs/rob01a_worlds_<split>.json: titles, texts, namespace metadata, scope on queries). Labels are NOT read.

Output: raw/rob01a/observations_<split>.json. Each record: per world, query, arm and budget, the discovered and
inspected pids, the text-only correspondence class of each inspected pid, and the full work ledger.

Work units (ROB01A_PREREGISTRATION_V01.md, section 6):
  posting_units = posting entries read + membership probes + positional probes; capped by the posting budget.
  docs cap counts unique untouched documents inspected; bytes cap counts the full UTF-8 passage bytes read.
"""
import hashlib
import json
import os
import re
import sys
from collections import defaultdict

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
SEED = "20261203-rob01a"

BUDGETS = {
    "low": {"postings": 256, "docs": 8, "bytes": 4096},
    "medium": {"postings": 1024, "docs": 32, "bytes": 16384},
    "high": {"postings": 4096, "docs": 128, "bytes": 65536},
}

CLASS_RANK = {"EXACT": 6, "NOTATION": 5, "COALESCED": 4, "COMPACT_COLLISION": 3, "REVERSED": 2, "PARTIAL": 1, "NONE": 0}


def span_segments(span):
    return [x.lower() for x in re.split(r"[-_]", span) if x]


def bounded(s, flags=0):
    """Token-level bounded match (alphanumeric boundaries). Used for individual segments."""
    return re.compile(r"(?<![A-Za-z0-9])" + re.escape(s) + r"(?![A-Za-z0-9])", flags)


# Whole-span boundaries also refuse a continuation by a separator followed by an alphanumeric, so that
# "NWT-398" does not match inside "NWT-398-BX" (found on development split, before any audit run).
LEFT_STRICT = r"(?<![A-Za-z0-9])(?<![A-Za-z0-9][-_./])"
RIGHT_STRICT = r"(?![A-Za-z0-9])(?![-_./][A-Za-z0-9])"


def strict_span(s, flags=0):
    return re.compile(LEFT_STRICT + re.escape(s) + RIGHT_STRICT, flags)


def chain_exists(occs):
    """True if one occurrence of each segment exists at strictly increasing offsets."""
    last = -1
    for lst in occs:
        nxt = next((x for x in lst if x > last), None)
        if nxt is None:
            return False
        last = nxt
    return True


def classify_field(text, span):
    """Text-only correspondence class of one field against one query span. Never uses labels."""
    segs = span_segments(span)
    if len(segs) < 2:
        return "NONE"
    if strict_span(span).search(text):
        return "EXACT"
    tl = text.lower()
    pat = LEFT_STRICT + r"[-_./]".join(re.escape(s) for s in segs) + RIGHT_STRICT
    if re.search(pat, tl):
        return "NOTATION"
    ck = "".join(segs)
    runs = re.findall(r"(?<![A-Za-z0-9])[A-Za-z0-9]+(?![A-Za-z0-9])", text)
    if any(r.lower() == ck for r in runs):
        return "COALESCED"
    seps = re.findall(r"(?<![A-Za-z0-9])[A-Za-z0-9]+(?:[-_][A-Za-z0-9]+)+(?![A-Za-z0-9])", text)
    if any(re.sub(r"[^a-z0-9]", "", x.lower()) == ck for x in seps):
        return "COMPACT_COLLISION"
    occs = [[m.start() for m in bounded(sg, re.IGNORECASE).finditer(text)] for sg in segs]
    if all(occs):
        if chain_exists(occs):
            return "PARTIAL"  # all segments present in order but not contiguous notation
        if chain_exists([list(reversed(x)) for x in reversed(occs)]):
            return "REVERSED"
        return "PARTIAL"
    if any(occs):
        return "PARTIAL"
    return "NONE"


def best_class(fields, spans):
    """Best class over fields. Title and body are classified separately, so a cross-field pair cannot form
    a contiguous or ordered span."""
    best = "NONE"
    per = {}
    for sp in spans:
        c_sp = "NONE"
        for f in fields:
            c = classify_field(f, sp)
            if CLASS_RANK[c] > CLASS_RANK[c_sp]:
                c_sp = c
        per[sp] = c_sp
        if CLASS_RANK[c_sp] > CLASS_RANK[best]:
            best = c_sp
    return best, per


class Ledger:
    def __init__(self, cap):
        self.cap = cap
        self.dict_lookups = 0
        self.posting_visits = 0
        self.membership_probes = 0
        self.positional_probes = 0
        self.occurrences_examined = 0
        self.candidates_discovered = 0
        self.candidates_inspected = 0
        self.source_bytes = 0
        self.duplicates_suppressed = 0
        self.temp_records_peak = 0
        self.budget_exhausted = None

    def posting_units(self):
        return self.posting_visits + self.membership_probes + self.positional_probes

    def can_read(self):
        if self.posting_units() + 1 > self.cap["postings"]:
            self.budget_exhausted = self.budget_exhausted or "postings"
            return False
        return True

    def as_dict(self):
        return {
            "dict_lookups": self.dict_lookups,
            "posting_visits": self.posting_visits,
            "membership_probes": self.membership_probes,
            "positional_probes": self.positional_probes,
            "occurrences_examined": self.occurrences_examined,
            "posting_units": self.posting_units(),
            "candidates_discovered": self.candidates_discovered,
            "candidates_inspected": self.candidates_inspected,
            "source_bytes": self.source_bytes,
            "duplicates_suppressed": self.duplicates_suppressed,
            "temp_records_peak": self.temp_records_peak,
            "budget_exhausted": self.budget_exhausted,
        }


def index_world(world):
    """Positional index: occ[tid][doc] = [(field,pos,seg)], postings[tid] = sorted docs."""
    occ = defaultdict(dict)
    for tid, doc, entries in world["lex"]["occurrences"]:
        occ[tid][doc] = [tuple(e) for e in entries]
    postings = {tid: sorted(d.keys()) for tid, d in occ.items()}
    return occ, postings


def chain_ok(occ, tids, doc):
    """Ordered positional chain: segment k at (field f, position p+k) for one common field f.

    The segment index is not required to match. The engine opens a new segment index at a sentence boundary
    (observed in development: "ZGT.203" yields positions 8 and 9 with segment indices 1 and 2), so segment
    compatibility is recorded by inspection, not enforced by discovery."""
    first = occ[tids[0]].get(doc, [])
    for (f, p, _s) in first:
        good = True
        for k in range(1, len(tids)):
            lst = occ[tids[k]].get(doc, [])
            if not any(ff == f and pp == p + k for (ff, pp, _ss) in lst):
                good = False
                break
        if good:
            return True
    return False


def discover_union(led, postings, tids, touched):
    """F (and C_PARTIAL, C_ORDER candidate set): read the full posting list of each span token, in span order.
    Returns {doc: number of span tokens matched}. Stops when the posting budget is reached."""
    seen = defaultdict(int)
    for tid in tids:
        led.dict_lookups += 1
        for d in postings.get(tid, []):
            if not led.can_read():
                return seen
            led.posting_visits += 1
            if d in touched:
                led.duplicates_suppressed += 1
                continue
            if seen[d] > 0:
                led.duplicates_suppressed += 1
            seen[d] += 1
    return seen


def discover_intersection(led, occ, postings, tids, touched, reverse=False):
    """I (and S, C_WRONG): read the rarest posting list; probe the other tokens for membership and chain."""
    if not tids:
        return {}
    led.dict_lookups += len(tids)
    order = sorted(range(len(tids)), key=lambda i: (len(postings.get(tids[i], [])), i))
    rare = tids[order[0]]
    pset = {t: set(postings.get(t, [])) for t in tids}
    found = {}
    for d in postings.get(rare, []):
        if not led.can_read():
            break
        led.posting_visits += 1
        if d in touched:
            led.duplicates_suppressed += 1
            continue
        ok = True
        for t in tids:
            if t == rare:
                continue
            if not led.can_read():
                ok = False
                break
            led.membership_probes += 1
            if d not in pset[t]:
                ok = False
                break
            led.positional_probes += 1
            led.occurrences_examined += len(occ[t].get(d, []))
        if not ok:
            continue
        seq = list(reversed(tids)) if reverse else tids
        if chain_ok(occ, seq, d):
            found[d] = len(tids)
    return found


def run_world(world_meta, export_world):
    occ, postings = index_world(export_world)
    texts = {}
    for i, p in enumerate(world_meta["passages"]):
        texts[i] = [p["title"], p["text"]]
    ns = {i: p.get("namespace") for i, p in enumerate(world_meta["passages"])}
    nbytes = {i: sum(len(f.encode("utf-8")) for f in texts[i]) + 1 for i in texts}
    qmeta = {q["qid"]: q for q in world_meta["queries"]}
    recs = []
    for q in export_world["queries"]:
        qid = q["qid"]
        scope = qmeta[qid].get("scope")
        spans = [s["span"] for s in q["spans"]]
        tid_lists = [[t for _, t in s["segments"] if t is not None] for s in q["spans"]]
        span_tids = [tl for tl in tid_lists if len(tl) >= 2]
        touched = set(q["native"]["touched"])
        seg_tokens = set(t for tl in tid_lists for t in tl)
        untouched_any = set()
        for t in seg_tokens:
            for d in postings.get(t, []):
                if d not in touched:
                    untouched_any.add(d)
        o_ref = {}
        for d in sorted(untouched_any):
            c, _ = best_class(texts[d], spans)
            o_ref[str(d)] = c

        def run_arm(name, budget_name):
            cap = BUDGETS[budget_name]
            led = Ledger(cap)
            candidates = {}
            for tl in span_tids:
                if name in ("F", "C_PARTIAL", "C_ORDER"):
                    got = discover_union(led, postings, tl, touched)
                else:
                    got = discover_intersection(led, occ, postings, tl, touched, reverse=(name == "C_WRONG"))
                for d, c in got.items():
                    candidates[d] = max(candidates.get(d, 0), c)
            led.candidates_discovered = len(candidates)
            led.temp_records_peak = len(candidates)
            if name == "F":
                ordered = sorted(candidates)
            elif name == "C_PARTIAL":
                ordered = sorted(candidates, key=lambda d: (candidates[d], d))
            elif name == "C_ORDER":
                ordered = sorted(candidates, key=lambda d: hashlib.sha256(f"{SEED}|{qid}|{d}".encode()).hexdigest())
            elif name == "S":
                ordered = sorted(candidates, key=lambda d: (0 if (scope and ns.get(d) == scope) else 1, -candidates[d], d))
            else:  # I, C_WRONG
                ordered = sorted(candidates, key=lambda d: (-candidates[d], d))
            inspected, classes, not_inspected = [], {}, []
            for d in ordered:
                if len(inspected) + 1 > cap["docs"]:
                    led.budget_exhausted = led.budget_exhausted or "docs"
                    not_inspected.append(d)
                    continue
                if led.source_bytes + nbytes[d] > cap["bytes"]:
                    led.budget_exhausted = led.budget_exhausted or "bytes"
                    not_inspected.append(d)
                    continue
                led.source_bytes += nbytes[d]
                led.candidates_inspected += 1
                inspected.append(d)
                classes[str(d)] = best_class(texts[d], spans)[0]
            led.candidates_discovered = len(candidates)
            return {
                "discovered_pids": sorted(candidates),
                "inspected_pids": inspected,
                "classes": classes,
                "not_inspected_pids": sorted(not_inspected),
                "ledger": led.as_dict(),
                "scope": scope if name == "S" else None,
                "scope_applied": bool(scope) if name == "S" else None,
            }

        arms = {}
        for name in ["F", "I", "S", "C_PARTIAL", "C_WRONG", "C_ORDER"]:
            arms[name] = {bn: run_arm(name, bn) for bn in BUDGETS}
        recs.append({
            "qid": qid,
            "spans": spans,
            "touched": sorted(touched),
            "untouched_with_segment_token": sorted(untouched_any),
            "O_reference": o_ref,
            "arms": arms,
        })
    return {"world_id": export_world["world_id"], "family": world_meta.get("family"), "queries": recs,
            "n_passages": len(texts)}


def main():
    split = sys.argv[1] if len(sys.argv) > 1 else "dev"
    exp = json.load(open(os.path.join(ROOT, "raw", "rob01a", f"export_{split}.json"), encoding="utf-8"))
    wm = json.load(open(os.path.join(ROOT, "inputs", f"rob01a_worlds_{split}.json"), encoding="utf-8"))["worlds"]
    meta = {w["world_id"]: w for w in wm}
    out = [run_world(meta[ew["world_id"]], ew) for ew in exp["worlds"]]
    res = {"schema": "rob01a.observations/v1", "split": split, "budgets": BUDGETS, "seed": SEED,
           "worlds": out, "native_parity": exp["parity"]}
    with open(os.path.join(ROOT, "raw", "rob01a", f"observations_{split}.json"), "w", encoding="utf-8") as f:
        json.dump(res, f, ensure_ascii=False)
    print(f"{split}: worlds={len(out)} queries={sum(len(w['queries']) for w in out)} parity={exp['parity']}")


if __name__ == "__main__":
    main()
