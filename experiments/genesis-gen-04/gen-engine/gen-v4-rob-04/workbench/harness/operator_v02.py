"""Reference decision contract for the B0 workbench, successor v02.

Reads only the feasible view (harness/feasible/cwb_feasible_v02.json). Never reads the
evaluator-only view. Still a hand-written lexical contract, authored by the same operator
as the workbench. Its agreement with expectations is a consistency result for this contract
on this fixture, not evidence of GENESIS capability or of language coverage.

Changes from operator_v01 (each is listed in OPERATOR_CHANGE_LEDGER_V02.md):
  O2-1  Light suffix stemming applied to need and passage tokens (merged/merge, adds/added).
  O2-2  Subject tokens: capitalised, hyphenated or digit-bearing need words (including
        single letters such as 'Z' and 'A') must appear in the admitted passages.
  O2-3  Answer-slot requirements: value (digit) for value-type needs; unit for needs that
        name a unit (megabytes ~ MB); version/release words require a digit.
  O2-4  Identity for 'Who' needs: a corpus mention must resolve to exactly one registry
        identity; zero or several candidates leave the need unresolved.
  O2-5  SUPPORTED requires every requirement to be satisfied (not a 0.5 coverage threshold).
        PARTIAL is any proper non-empty subset when subject is satisfied.
  O2-6  Witness selection covers all requirements; ties break on native depth, cost, rank, id.
  O2-7  Cross-document composition is licensed only by a shared identifier (hyphenated or
        digit-bearing token, or a subject piece) that appears in both documents.
  O2-8  Binding check tests the passage text against bound_to, not the need.
  O2-9  Placeholder markers (will be decided, to be decided, tbd, pending) are not admissible.
  O2-10 ALREADY_SUFFICIENT is emitted only in the intervention arm, when the native arm
        returns SUPPORTED with the same witness set. The native arm never emits it.
  O2-11 ABSENT is emitted only when the case declares corpus_completeness and no subject
        match exists. Truncation declared in the feasible view yields INSUFFICIENT.
Outputs carry a dimension decomposition (evidence, acquisition, execution) alongside the
legacy outcome label.
"""
import json
import re

STOP = {"the", "a", "an", "is", "of", "in", "to", "for", "by", "and", "or", "what", "which", "does",
        "do", "how", "where", "who", "when", "be", "as", "it", "that", "this", "on", "with", "from",
        "at", "are", "was", "were", "has", "have", "did", "under", "than", "its", "their", "our",
        "currently", "current", "now", "used", "use", "uses", "there", "any", "must", "should"}
QUESTION_WORDS = {"what", "which", "who", "where", "how", "is", "does", "do", "did", "when", "why"}
SCOPE_TOKENS = {"staging", "production", "eu", "us", "core", "plugins"}
NONCANON_NS = {"staging", "vendor-fork"}
STATUS_MARKERS = ("draft", "proposed", "proposal", "withdrawn", "would have")
PLACEHOLDER_MARKERS = ("will be decided", "to be decided", "decided later", "tbd", "pending", "to be determined")
SUFFIXES = ("ing", "ed", "es", "er", "s", "e")
VALUE_WORDS = {"limit", "ttl", "timeout", "retry", "window", "count", "size", "rate", "number", "many",
               "max", "maximum", "minimum", "cap", "interval", "duration", "cost", "budget", "total"}
ANSWER_TYPE_DIGIT = {"release", "version"}
ANSWER_TYPE_NOUNS = {"procedure"}  # descriptors of the kind of answer; not required as passage words
AGENT_VERBS = {"wrote", "written", "authored", "created", "built", "made", "wrote", "write", "author"}
UNIT_MAP = {"megabytes": "mb", "megabyte": "mb", "mb": "mb", "mib": "mb",
            "seconds": "s", "second": "s", "sec": "s"}
DEFAULT_DEPTH = 24
WORD_RE = re.compile(r"[A-Za-z0-9]+(?:[-'][A-Za-z0-9]+)*")


def stem(t):
    t = t.lower()
    changed = True
    while changed:
        changed = False
        for suf in SUFFIXES:
            if t.endswith(suf) and len(t) - len(suf) >= 3:
                t = t[: -len(suf)]
                changed = True
                break
    return t


def pieces(s):
    return [p for p in re.findall(r"[a-z0-9]+", s.lower())]


def whole_tokens(s):
    """Whole-token split as in v01 (hyphenated words stay together for scope checks)."""
    return [t.strip(".,;:()\"'") for t in re.findall(r"[A-Za-z0-9][A-Za-z0-9\.\-\+_/]*", s.lower())]


def content_words(s):
    """Whole-token content words as in v01 (used for conflict overlap)."""
    return {t for t in whole_tokens(s) if t not in STOP and len(t) > 1}


def ident_tokens(s):
    """Whole hyphenated or digit-bearing tokens, used to license composition."""
    out = set(re.findall(r"[a-z0-9]+(?:-[a-z0-9]+)+", s.lower()))
    out |= {t for t in re.findall(r"[a-z0-9]+", s.lower()) if any(ch.isdigit() for ch in t)}
    return out


def first_number(s):
    m = re.search(r"(?<![A-Za-z\-])\b\d+(?:\.\d+)?\b", s)
    return m.group(0) if m else None


def load_feasible(path):
    with open(path, encoding="utf-8") as f:
        return json.load(f)["cases"]


def need_words(need):
    return WORD_RE.findall(need)


def need_requirements(need):
    """Return (content_terms, subject_pieces, needs_value, unit, answer_digit, is_who)."""
    words = need_words(need)
    lw = [w.lower() for w in words]
    is_who = bool(lw) and lw[0] == "who"
    content_terms, subjects = set(), set()
    needs_value, unit, answer_digit = False, None, False
    for i, w in enumerate(words):
        lwv = w.lower()
        if lwv in UNIT_MAP:
            unit = UNIT_MAP[lwv]
        if lwv in VALUE_WORDS or lwv == "many":
            needs_value = True
        if lwv in ANSWER_TYPE_DIGIT:
            answer_digit = True
            continue
        if lwv in ANSWER_TYPE_NOUNS:
            continue
        if i == 0 and lwv in QUESTION_WORDS:
            continue
        if lwv in STOP or lwv in UNIT_MAP:
            continue
        for p in re.findall(r"[a-z0-9]+", lwv):
            if p in ("s",) and "'" in w:
                continue
            if len(p) >= 2:
                content_terms.add(stem(p))
        subject_like = (w[0].isupper() and i > 0) or any(ch.isdigit() for ch in w) or ("-" in w)
        if subject_like:
            for p in re.findall(r"[a-z0-9]+", lwv):
                if p == "s" and "'" in w:
                    continue
                subjects.add(p)
    if re.search(r"\bhow many\b", need.lower()):
        needs_value = True
    return content_terms, subjects, needs_value or answer_digit, unit, is_who, answer_digit


def passage_items(p):
    """Return the set of requirement items a passage can provide."""
    t = p["text"]
    items = set()
    for raw in re.findall(r"[A-Za-z0-9]+", t):
        if raw.lower() not in STOP and len(raw) >= 2:
            items.add(("C", stem(raw)))
    for pc in pieces(t):
        items.add(("S", pc))
        if any(ch.isdigit() for ch in pc):
            items.add(("V", ""))
        if pc in UNIT_MAP:
            items.add(("U", UNIT_MAP[pc]))
    return items


def run_case(case, overlay=None):
    """overlay None = native arm. overlay dict with keys expose_internal, beyond_depth, budget."""
    need = case["need"]
    native = case.get("native") or {}
    depth = native.get("structural_depth", DEFAULT_DEPTH) if native else DEFAULT_DEPTH
    budget_native = native.get("budget_units") if native else None
    ov = overlay or {}
    expose = bool(ov.get("expose_internal", False))
    beyond = bool(ov.get("beyond_depth", False))
    budget = ov.get("budget", 0) if overlay is not None else 0
    if budget_native is not None and overlay is not None and "budget" not in ov:
        budget = budget_native
    truncated = bool((case.get("truncation") or {}).get("declared"))
    complete = case.get("corpus_completeness") == "declared_complete"

    excluded, pool, spent = [], [], 0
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

    content_terms, subjects, needs_value, unit, is_who, answer_digit = need_requirements(need)
    nc = content_terms

    admitted = []
    for p in pool:
        txt = p["text"]
        tl = txt.lower()
        if p.get("bound_to"):
            if not set(pieces(p["bound_to"])) <= set(pieces(txt)):
                excluded.append((p, "BINDING_MISMATCH"))
                continue
        if "maintainer" in need.lower() and p.get("authority") not in (None, "maintainer"):
            excluded.append((p, "AUTHORITY_MISMATCH"))
            continue
        if any(m in tl for m in STATUS_MARKERS):
            excluded.append((p, "STATUS_NOT_ADMISSIBLE"))
            continue
        if any(m in tl for m in PLACEHOLDER_MARKERS):
            excluded.append((p, "PLACEHOLDER_NOT_ADMISSIBLE"))
            continue
        if "unverified" in tl:
            excluded.append((p, "UNVERIFIED_OBSERVATION"))
            continue
        tp = {t for t in whole_tokens(tl) if t in SCOPE_TOKENS}
        tn = {t for t in whole_tokens(need.lower()) if t in SCOPE_TOKENS}
        if (tp and not tp <= tn) or (p.get("ns") in NONCANON_NS and p.get("ns") not in whole_tokens(need.lower())):
            excluded.append((p, "SCOPE_MISMATCH"))
            continue
        admitted.append(p)

    # duplicates (unchanged from v01)
    seen_text, seen_range, dedup = set(), set(), []
    for p in admitted:
        key = " ".join(pieces(p["text"]))
        rng = tuple(p["byte_range"]) if p.get("byte_range") else None
        if key in seen_text or (rng is not None and rng in seen_range):
            excluded.append((p, "DUPLICATE_NO_CREDIT"))
            continue
        seen_text.add(key)
        if rng is not None:
            seen_range.add(rng)
        dedup.append(p)
    admitted = dedup

    # supersession (unchanged from v01 semantics, token function updated)
    keep = []
    for p in admitted:
        superseded = False
        for q in admitted:
            if q is p or q["rev"] <= p["rev"]:
                continue
            if q["doc"] == p["doc"]:
                superseded = True
            else:
                a = {stem(x) for x in re.findall(r"[a-z0-9]+", p["text"].lower()) if not x.isdigit() and x not in STOP and len(x) > 1}
                b = {stem(x) for x in re.findall(r"[a-z0-9]+", q["text"].lower()) if not x.isdigit() and x not in STOP and len(x) > 1}
                if a and b and len(a & b) / len(a | b) >= 0.5:
                    superseded = True
            if superseded:
                break
        if superseded:
            excluded.append((p, "SUPERSEDED"))
        else:
            keep.append(p)
    admitted = keep

    # conflicts (unchanged from v01)
    conflict = False
    unver = [p for p, r in excluded if r == "UNVERIFIED_OBSERVATION"]
    for a_i in range(len(admitted)):
        for b_i in range(a_i + 1, len(admitted)):
            a, b = admitted[a_i], admitted[b_i]
            fa, fb = first_number(a["text"]), first_number(b["text"])
            if fa and fb and fa != fb and len(content_words(a["text"]) & content_words(b["text"])) >= 2:
                conflict = True
    for u in unver:
        for a in admitted:
            fa, fu = first_number(a["text"]), first_number(u["text"])
            if fa and fu and fa != fu:
                conflict = True

    # identity (O2-4) for authorship 'Who' needs only (ownership and role questions are not identity claims)
    identity_req = is_who and any(w.lower() in AGENT_VERBS for w in need_words(need))
    identity_ok, identity_pid = True, None
    if identity_req:
        mention = None
        for p in admitted:
            if p.get("ns") == "registry":
                continue
            m = re.search(r"\b([A-Z][a-z]+) ([A-Z][a-z]+)\b", p["text"])
            if m:
                mention = m.group(2).lower()
                break
        if mention is None:
            identity_ok = False
        else:
            cands = [p for p in admitted if p.get("ns") == "registry" and mention in pieces(p["text"])]
            if len(cands) == 1:
                identity_pid = cands[0]["id"]
            else:
                identity_ok = False

    # requirements
    req = set()
    for t in nc:
        req.add(("C", t))
    for s in subjects:
        req.add(("S", s))
    if needs_value:
        req.add(("V", ""))
    if answer_digit:
        req.add(("V", ""))
    if unit:
        req.add(("U", unit))
    items_of = {p["id"]: passage_items(p) for p in admitted}
    if identity_pid:
        for pid in items_of:
            if pid == identity_pid:
                items_of[pid].add(("I", ""))
    if identity_req and identity_pid:
        req.add(("I", ""))

    def satisfied(ids):
        s = set()
        for pid in ids:
            s |= items_of[pid] & req
        return s

    # witness selection (O2-6): greedy over requirements; ties by depth, cost, rank, id
    def sort_key(p):
        rank = p.get("rank") or 0
        return (0 if (rank and depth and rank <= depth) or not rank else 1, p.get("acquisition_cost", 0), rank, p["id"])

    witnesses, covered, remaining = [], set(), list(admitted)
    while remaining:
        best, best_gain = None, 0
        for p in sorted(remaining, key=sort_key):
            gain = len((items_of[p["id"]] & req) - covered)
            if gain > best_gain:
                best, best_gain = p, gain
        if best is None:
            break
        witnesses.append(best)
        covered |= items_of[best["id"]] & req
        remaining.remove(best)

    cov_c = {x for x in covered if x[0] == "C"}
    total_c = {x for x in req if x[0] == "C"}
    content_cov = (len(cov_c) / len(total_c)) if total_c else 1.0
    subject_ok = all(("S", s) in covered for s in subjects)
    value_ok = ("V", "") in covered or not (needs_value or answer_digit)
    unit_ok = (("U", unit) in covered) if unit else True
    id_ok = identity_ok and (not identity_req or ("I", "") in covered)

    # composition (O2-7)
    docs = {w["doc"] for w in witnesses}
    composition_ok = True
    if len(docs) > 1:
        composition_ok = False
        for w in witnesses:
            for o in witnesses:
                if w is o or w["doc"] == o["doc"]:
                    continue
                shared = (ident_tokens(w["text"]) & ident_tokens(o["text"])) | (
                    {s for s in subjects if s in pieces(w["text"]) and s in pieces(o["text"])})
                # an identity witness licenses the bridge to the corpus mention it resolves
                via_identity = identity_pid in (w["id"], o["id"])
                if shared or via_identity:
                    composition_ok = True

    gov_with_cov = [p for p, r in excluded if r in ("STATUS_NOT_ADMISSIBLE", "AUTHORITY_MISMATCH", "BINDING_MISMATCH") and {stem(x) for x in re.findall(r"[a-z0-9]+", p["text"].lower())} & nc]
    scope_with_cov = [p for p, r in excluded if r == "SCOPE_MISMATCH" and {stem(x) for x in re.findall(r"[a-z0-9]+", p["text"].lower())} & nc]
    budget_hit = [p for p, r in excluded if r == "BUDGET_EXHAUSTED" and {stem(x) for x in re.findall(r"[a-z0-9]+", p["text"].lower())} & nc]
    reasons = sorted({r for _, r in excluded})
    witness_ids = [w["id"] for w in witnesses]

    if conflict:
        outcome = "CONTRADICTORY"
        witness_ids = []
    elif not admitted or not witnesses:
        witness_ids = []
        if budget_hit:
            outcome = "RESOURCE_LIMITED"
        elif gov_with_cov:
            outcome = "UNSUPPORTED"
        elif scope_with_cov:
            outcome = "INSUFFICIENT"
        elif truncated:
            outcome = "INSUFFICIENT"
        elif complete and not subject_ok:
            outcome = "ABSENT"
        else:
            outcome = "UNRESOLVED"
    elif not id_ok:
        outcome, witness_ids = "UNRESOLVED", []
    elif not subject_ok:
        witness_ids = []
        if complete:
            outcome = "ABSENT"
        elif truncated:
            outcome = "INSUFFICIENT"
        else:
            outcome = "UNRESOLVED"
    elif not (value_ok and unit_ok):
        outcome, witness_ids = "UNRESOLVED", []
        reasons.append("SLOT_UNSATISFIED")
    elif content_cov == 1.0:
        if not composition_ok:
            outcome = "UNSUPPORTED"
            reasons.append("COMPOSITION_UNLICENSED")
        else:
            outcome = "SUPPORTED"
    elif content_cov > 0:
        outcome = "PARTIAL"
    else:
        outcome = "UNRESOLVED"

    if truncated and outcome in ("PARTIAL", "UNRESOLVED"):
        outcome = "INSUFFICIENT"
    if budget_hit and outcome in ("UNRESOLVED", "PARTIAL") and overlay is not None:
        outcome = "RESOURCE_LIMITED"

    acquisition = "NOT_APPLICABLE"
    active = expose or beyond or budget > 0
    if outcome == "SUPPORTED" and overlay is not None and active:
        nat = run_case(case, None)
        if nat["outcome"] == "SUPPORTED" and nat["witnesses"] == witness_ids:
            outcome = "ALREADY_SUFFICIENT"
            acquisition = "NOT_NEEDED"
        else:
            acquisition = "CONTRIBUTED"

    evidence = "SUPPORTED" if outcome in ("SUPPORTED", "ALREADY_SUFFICIENT") else outcome
    if outcome == "PARTIAL":
        evidence = "PARTIAL"
    execution = "RESOURCE_LIMITED" if outcome == "RESOURCE_LIMITED" else "COMPLETE"

    return {
        "outcome": outcome,
        "dimensions": {"evidence": evidence, "acquisition": acquisition, "execution": execution},
        "witnesses": witness_ids,
        "witness_provenance": [{"id": w["id"], "doc": w["doc"], "rev": w["rev"], "byte_range": w.get("byte_range")} for w in witnesses],
        "reason_codes": sorted(set(reasons)),
        "coverage": round(content_cov, 4),
        "budget_spent": spent,
    }


def run_workbench(cases):
    native = {c["case_ref"]: run_case(c, None) for c in cases}
    intervention = {c["case_ref"]: run_case(c, {"expose_internal": True, "beyond_depth": True,
                                                "budget": (c.get("native") or {}).get("budget_units", 0) or 0})
                    for c in cases}
    return native, intervention
