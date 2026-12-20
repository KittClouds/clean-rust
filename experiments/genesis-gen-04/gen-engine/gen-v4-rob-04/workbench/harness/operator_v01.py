"""Reference decision contract for the B0 workbench (v01).

This is a hand-written, lexical, low-fidelity rule contract. It reads only the
feasible view (`feasible/cwb_feasible_v01.json`) through load_feasible(). It never
reads the evaluator-only view. Its outputs are compared to expectations by g1_eval_v01.py.

Arms:
  native       - runtime-visible passages within the structural depth; no overlay.
  intervention - overlay: exposes internal-only passages, admits passages beyond the
                 structural depth while the acquisition budget allows.
  empty overlay (all flags off) must reproduce native exactly (no-op check).

Agreement with expectations is a consistency result for this contract, not evidence
of GENESIS capability or of general language coverage. The author of this contract
is also the author of the workbench, so the contract is not independent.
"""
import json
import re

STOP = {"the", "a", "an", "is", "of", "in", "to", "for", "by", "and", "or", "what", "which", "does",
        "do", "how", "where", "who", "when", "be", "as", "it", "that", "this", "on", "with", "from",
        "at", "are", "was", "were", "has", "have", "did", "under", "than", "its", "their", "our",
        "currently", "current", "now", "used", "use", "uses", "there", "any", "must", "should"}
SCOPE_TOKENS = {"staging", "production", "eu", "us", "core", "plugins"}
NONCANON_NS = {"staging", "vendor-fork"}
TYPED_PREDICATES = {"supersede", "merge", "obsolete", "replace", "depend"}
STATUS_MARKERS = ("draft", "proposed", "proposal", "withdrawn", "would have")
DEFAULT_DEPTH = 24
COVERAGE_SUPPORT = 0.5


def toks(s):
    return [t.strip(".,;:()\"'") for t in re.findall(r"[A-Za-z0-9][A-Za-z0-9\.\-\+_/]*", s.lower())]


def content(s):
    return {t for t in toks(s) if t not in STOP and len(t) > 1}


def first_number(s):
    m = re.search(r"(?<![A-Za-z\-])\b\d+(?:\.\d+)?\b", s)
    return m.group(0) if m else None


def load_feasible(path):
    with open(path, encoding="utf-8") as f:
        return json.load(f)["cases"]


def run_case(case, overlay=None):
    """overlay None = native arm. overlay dict with keys expose_internal, beyond_depth, budget."""
    need = case["need"]
    nl = need.lower()
    need_toks = set(toks(need))
    nc = content(need)
    native = case.get("native") or {}
    depth = native.get("structural_depth", DEFAULT_DEPTH) if native else DEFAULT_DEPTH
    budget_native = native.get("budget_units") if native else None
    ov = overlay or {}
    expose = bool(ov.get("expose_internal", False))
    beyond = bool(ov.get("beyond_depth", False))
    budget = ov.get("budget", 0) if overlay is not None else 0
    if budget_native is not None and overlay is not None and "budget" not in ov:
        budget = budget_native
    reasons = []
    excluded = []  # (passage, reason)
    pool = []
    spent = 0
    for p in sorted(case["passages"], key=lambda x: x["id"]):
        rank = p.get("rank")
        beyond_dep = bool(rank and depth and rank > depth)
        if not p.get("runtime_visible", True) and not expose:
            excluded.append((p, "NOT_EXPOSED"))
            continue
        if beyond_dep and not beyond:
            excluded.append((p, "DEPTH_EXCLUDED"))
            continue
        if beyond_dep:
            cost = p.get("acquisition_cost", 0)
            if spent + cost > budget:
                excluded.append((p, "BUDGET_EXHAUSTED"))
                continue
            spent += cost
        pool.append(p)

    # governance and binding filters
    admitted = []
    for p in pool:
        txt = p["text"]
        tl = txt.lower()
        if p.get("bound_to") and p["bound_to"].lower() not in nl:
            excluded.append((p, "BINDING_MISMATCH"))
            continue
        if "maintainer" in nl and p.get("authority") not in (None, "maintainer"):
            excluded.append((p, "AUTHORITY_MISMATCH"))
            continue
        if any(m in tl for m in STATUS_MARKERS if m != "unverified"):
            excluded.append((p, "STATUS_NOT_ADMISSIBLE"))
            continue
        if "unverified" in tl:
            excluded.append((p, "UNVERIFIED_OBSERVATION"))
            continue
        tp = {t for t in toks(txt) if t in SCOPE_TOKENS}
        tn = {t for t in need_toks if t in SCOPE_TOKENS}
        if (tp and not tp <= tn) or (p.get("ns") in NONCANON_NS and p.get("ns") not in need_toks):
            excluded.append((p, "SCOPE_MISMATCH"))
            continue
        admitted.append(p)

    # duplicates: identical normalised text or identical byte range, keep first id
    seen_text, seen_range, dedup = set(), set(), []
    for p in admitted:
        key = " ".join(toks(p["text"]))
        rng = tuple(p["byte_range"]) if p.get("byte_range") else None
        if key in seen_text or (rng is not None and rng in seen_range):
            excluded.append((p, "DUPLICATE_NO_CREDIT"))
            continue
        seen_text.add(key)
        if rng is not None:
            seen_range.add(rng)
        dedup.append(p)
    admitted = dedup

    # supersession: same doc, higher rev wins; cross-doc with high content overlap, higher rev wins
    keep = []
    for p in admitted:
        superseded = False
        for q in admitted:
            if q is p or q["rev"] <= p["rev"]:
                continue
            if q["doc"] == p["doc"]:
                superseded = True
            else:
                a, b = content(p["text"]) - {"1", "2", "3", "4", "5"}, content(q["text"])
                a = {x for x in a if not x.isdigit()}
                b = {x for x in b if not x.isdigit()}
                if a and b and len(a & b) / len(a | b) >= 0.5:
                    superseded = True
            if superseded:
                break
        if superseded:
            excluded.append((p, "SUPERSEDED"))
        else:
            keep.append(p)
    admitted = keep

    # conflicts: admitted passages whose first number disagrees on overlapping content,
    # or an unverified observation that disagrees with an admitted value
    conflict = False
    unver = [p for p, r in excluded if r == "UNVERIFIED_OBSERVATION" and p in case["passages"]]
    for a_i in range(len(admitted)):
        for b_i in range(a_i + 1, len(admitted)):
            a, b = admitted[a_i], admitted[b_i]
            fa, fb = first_number(a["text"]), first_number(b["text"])
            if fa and fb and fa != fb and len(content(a["text"]) & content(b["text"])) >= 2:
                conflict = True
    for u in unver:
        for a in admitted:
            fa, fu = first_number(a["text"]), first_number(u["text"])
            if fa and fu and fa != fu:
                conflict = True

    # coverage of need content terms
    cov_terms = set()
    for p in admitted:
        cov_terms |= content(p["text"]) & nc
    coverage = (len(cov_terms) / len(nc)) if nc else 0.0

    # typed predicate check
    pred_need = {t for t in nc if any(t.startswith(pr) for pr in TYPED_PREDICATES)}
    pred_ok = True
    if pred_need:
        have = {t for p in admitted for t in content(p["text"]) if any(t.startswith(pr) for pr in TYPED_PREDICATES)}
        pred_ok = any(h[:5] == n[:5] for h in have for n in pred_need)

    # minimal witness set (greedy by coverage gain)
    witnesses, covered = [], set()
    remaining = list(admitted)
    while remaining:
        best = max(remaining, key=lambda p: (len((content(p["text"]) & nc) - covered), -p["rev"], p["id"]))
        gain = (content(best["text"]) & nc) - covered
        if not gain:
            break
        witnesses.append(best)
        covered |= gain
        remaining.remove(best)

    # cross-document composition must be licensed by a shared identifier
    docs = {w["doc"] for w in witnesses}
    composition_ok = True
    if len(docs) > 1:
        composition_ok = False
        for w in witnesses:
            for o in witnesses:
                if w is o or w["doc"] == o["doc"]:
                    continue
                ids = {t for t in toks(w["text"]) if any(ch.isdigit() for ch in t) and "-" in t}
                if any(i in toks(o["text"]) or i in o["doc"].lower() for i in ids):
                    composition_ok = True

    gov_with_cov = [p for p, r in excluded if r in ("STATUS_NOT_ADMISSIBLE", "AUTHORITY_MISMATCH", "BINDING_MISMATCH") and content(p["text"]) & nc]
    scope_with_cov = [p for p, r in excluded if r == "SCOPE_MISMATCH" and content(p["text"]) & nc]
    native_boundary = [p for p, r in excluded if r in ("DEPTH_EXCLUDED", "NOT_EXPOSED") and content(p["text"]) & nc]
    budget_hit = [p for p, r in excluded if r == "BUDGET_EXHAUSTED" and content(p["text"]) & nc]

    reasons = sorted({r for _, r in excluded})
    witness_ids = [w["id"] for w in witnesses]

    if conflict:
        outcome = "CONTRADICTORY"
    elif not admitted or coverage == 0.0:
        if budget_hit:
            outcome = "RESOURCE_LIMITED"
        elif gov_with_cov:
            outcome = "UNSUPPORTED"
        elif scope_with_cov:
            outcome = "INSUFFICIENT"
        elif native_boundary and overlay is None:
            outcome = "UNRESOLVED"
        else:
            outcome = "UNRESOLVED"
        witness_ids = []
    elif not pred_ok:
        outcome, witness_ids = "UNSUPPORTED", []
        reasons.append("PREDICATE_NOT_TYPED")
    elif not composition_ok:
        outcome, witness_ids = "UNSUPPORTED", witness_ids
        reasons.append("COMPOSITION_UNLICENSED")
    elif coverage >= COVERAGE_SUPPORT:
        outcome = "SUPPORTED"
        if len(witnesses) == 1:
            active = expose or beyond or budget > 0
            if not active:
                outcome = "ALREADY_SUFFICIENT"
            else:
                nat = run_case(case, None)
                if nat["outcome"] in ("SUPPORTED", "ALREADY_SUFFICIENT") and nat["witnesses"] == witness_ids:
                    outcome = "ALREADY_SUFFICIENT"
    else:
        outcome = "PARTIAL"

    if budget_hit and outcome in ("UNRESOLVED", "PARTIAL") and overlay is not None:
        outcome = "RESOURCE_LIMITED"

    return {
        "outcome": outcome,
        "witnesses": witness_ids,
        "witness_provenance": [{"id": w["id"], "doc": w["doc"], "rev": w["rev"], "byte_range": w.get("byte_range")} for w in witnesses],
        "reason_codes": sorted(set(reasons)),
        "coverage": round(coverage, 4),
        "budget_spent": spent,
    }


def run_workbench(cases):
    native = {c["case_ref"]: run_case(c, None) for c in cases}
    intervention = {c["case_ref"]: run_case(c, {"expose_internal": True, "beyond_depth": True,
                                                "budget": (c.get("native") or {}).get("budget_units", 0) or 0})
                    for c in cases}
    return native, intervention
