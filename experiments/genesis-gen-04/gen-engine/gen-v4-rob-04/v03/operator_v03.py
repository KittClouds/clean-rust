"""Candidate operator V03 (typed applicability layer over the frozen V02 operator).

Responsibility (V03_APPLICABILITY_PREREG_V01.md section 1): licensed applicability of an alias bridge
to the version of the target identifier it names. Nothing else changes: the V02 operator
(workbench/harness/operator_v02.py, frozen, not modified) performs all matching, composition,
depth, budget and completeness decisions. This layer only gates bridge passages before V02 runs,
and maps an out-of-scope or undecidable bridge onto the factored reason codes.

Modes:
  "none"    no applicability layer. Must reproduce V02 exactly (integrity check).
  "typed"   V03-T: constraints read from the bridge field applicability_typed. Scope text is not read.
  "extract" V03-F: constraints extracted from the bridge scope phrase by the fixed grammar (prereg section 4).
            applicability_typed is ignored.

Reads only feasible-view keys. Does not read any evaluator file, expected outcome or basis.
Version comparison uses integer tuples only. No float is produced or compared anywhere.
"""
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "workbench", "harness"))
import operator_v02 as v2  # noqa: E402  (frozen; not modified)

COMMIT = {"SUPPORTED", "ALREADY_SUFFICIENT"}
OVERRIDABLE = {"ABSENT", "UNRESOLVED", "INSUFFICIENT", "UNSUPPORTED"}
UNDECIDABLE_CODES = {"MISSING_CONSTRAINT", "AMBIGUOUS_CONSTRAINT", "UNSUPPORTED_ORDERING_DOMAIN",
                     "INVALID_CONSTRAINT", "VERSION_MISSING"}
VER = re.compile(r"\d+(?:\.\d+)*")
VAGUE = {"recent", "latest", "current", "new", "modern", "stable"}
IDENT = re.compile(r"[A-Za-z0-9]+(?:-[A-Za-z0-9]+)+")


# ---------- version domain (integers only; trailing zero components stripped) ----------
def vkey(s):
    if s is None or not VER.fullmatch(s):
        return None
    parts = [int(x) for x in s.split(".")]
    while len(parts) > 1 and parts[-1] == 0:
        parts.pop()
    return tuple(parts)


def canon(t):
    """Canonical constraint form, used both for decisions and for source correspondence."""
    if t is None:
        return {"kind": "missing"}
    k = t.get("kind")
    if k in ("missing", "ambiguous", "unsupported_domain"):
        return {"kind": k}
    if k == "exact":
        v = vkey(t.get("v"))
        return {"kind": "unsupported_domain"} if v is None else {"kind": "exact", "v": v}
    if k == "interval":
        def bound(b):
            if b is None:
                return None
            v = vkey(b.get("v"))
            return "BAD" if v is None else (v, bool(b.get("inclusive")))
        lo, hi = bound(t.get("lower")), bound(t.get("upper"))
        if lo == "BAD" or hi == "BAD":
            return {"kind": "unsupported_domain"}
        return {"kind": "interval", "lower": lo, "upper": hi}
    return {"kind": "unsupported_domain"}


# ---------- fixed extraction grammar (prereg section 4, applied in the stated order) ----------
def _b(v, inc):
    return {"v": v, "inclusive": inc}


def _iv(lo=None, hi=None):
    return {"kind": "interval", "lower": lo, "upper": hi}


def parse_phrase(p):
    m = re.fullmatch(r"up to but not including (\S+)", p)
    if m:
        return _iv(None, _b(m[1], False))
    m = re.fullmatch(r"up to and including (\S+)", p)
    if m:
        return _iv(None, _b(m[1], True))
    m = re.fullmatch(r"up to (\S+)", p)
    if m:
        return {"kind": "ambiguous"}
    m = re.fullmatch(r"from (\S+) to (\S+)", p)
    if m:
        return _iv(_b(m[1], True), _b(m[2], True))
    m = re.fullmatch(r"above (\S+) and below (\S+)", p)
    if m:
        return _iv(_b(m[1], False), _b(m[2], False))
    m = re.fullmatch(r"(\S+) onward and below (\S+)", p)
    if m:
        return _iv(_b(m[1], True), _b(m[2], False))
    m = re.fullmatch(r"(?:above|after) (\S+)", p)
    if m:
        return _iv(_b(m[1], False), None)
    m = re.fullmatch(r"(?:below|before|under) (\S+)", p)
    if m:
        return _iv(None, _b(m[1], False))
    m = re.fullmatch(r"through (\S+)", p)
    if m:
        return _iv(None, _b(m[1], True))
    m = re.fullmatch(r"(\S+) (?:onward|and later|or later|and newer|and above)", p)
    if m:
        return _iv(_b(m[1], True), None)
    m = re.fullmatch(r"exactly (\S+)", p)
    if m:
        return {"kind": "exact", "v": m[1]}
    if any(w in p.split() for w in VAGUE) and not re.search(r"\d", p):
        return {"kind": "ambiguous"}
    return {"kind": "unsupported_domain"}


def extract(text):
    """Scope phrase = text after 'valid for' to the sentence end. None when no scope phrase."""
    m = re.search(r"valid for (.+?)(?:\.(?=\s|$)|$)", text, re.I)
    if not m:
        return None
    phrase = m.group(1).strip().lower()
    phrase = re.sub(r"^versions?\s+", "", phrase)
    if phrase.endswith(" only"):
        inner = phrase[:-5].strip()
        if VER.fullmatch(inner):
            return {"kind": "exact", "v": inner}
        phrase = inner
    return parse_phrase(phrase)


def constraint_for(p, mode):
    if mode == "typed":
        return canon(p.get("applicability_typed"))
    if mode == "extract":
        return canon(extract(p["text"]))
    raise ValueError(mode)


def source_correspondence(p):
    """V03-F canonical extraction equals the typed field in canonical form (prereg section 5)."""
    if "applicability_typed" not in p:
        return True
    return canon(p["applicability_typed"]) == canon(extract(p["text"]))


# ---------- decision ----------
def decide(c, V):
    k = c["kind"]
    if k == "missing":
        return "UNDECIDABLE", "MISSING_CONSTRAINT"
    if k == "ambiguous":
        return "UNDECIDABLE", "AMBIGUOUS_CONSTRAINT"
    if k == "unsupported_domain":
        return "UNDECIDABLE", "UNSUPPORTED_ORDERING_DOMAIN"
    if k == "interval" and c["lower"] and c["upper"]:
        (lv, linc), (hv, hinc) = c["lower"], c["upper"]
        if lv > hv or (lv == hv and not (linc and hinc)):
            return "UNDECIDABLE", "INVALID_CONSTRAINT"
    if V is None:
        return "UNDECIDABLE", "VERSION_MISSING"
    if k == "exact":
        return ("IN", None) if V == c["v"] else ("OUT", None)
    ok = True
    if c["lower"]:
        lv, linc = c["lower"]
        ok = ok and (V > lv or (V == lv and linc))
    if c["upper"]:
        hv, hinc = c["upper"]
        ok = ok and (V < hv or (V == hv and hinc))
    return ("IN", None) if ok else ("OUT", None)


def is_bridge(p):
    return "alias" in p["text"].lower()


def target_version(bridge_text, need, others):
    """Target = hyphenated identifier in the bridge that is not in the need, followed by a version in
    some non-bridge passage. The first such version is the tested version."""
    need_idents = set(IDENT.findall(need))
    for cand in IDENT.findall(bridge_text):
        if cand in need_idents:
            continue
        for o in others:
            m = re.search(re.escape(cand) + r"\s+(\d+(?:\.\d+)*)", o["text"], re.I)
            if m:
                return vkey(m.group(1))
    return None


# ---------- applicability gate ----------
def gate(case, mode):
    """Return (admitted_case, exclusions) where exclusions is a list of (passage_id, [reason codes])."""
    if mode == "none":
        return case, []
    passages = case["passages"]
    bridges = [p for p in passages if is_bridge(p)]
    others = [p for p in passages if not is_bridge(p)]
    excl = []
    drop = set()
    for p in bridges:
        rs = []
        if any(q is not p and q["doc"] == p["doc"] and q["rev"] > p["rev"] for q in bridges):
            rs.append("SUPERSEDED")
        c = constraint_for(p, mode)
        V = target_version(p["text"], case["need"], others)
        dec, code = decide(c, V)
        if dec == "OUT":
            rs.append("APPLICABILITY_OUT_OF_RANGE")
        elif dec == "UNDECIDABLE":
            rs.append(code)
        if c["kind"] != "missing" and p.get("authority") != "maintainer":
            rs.append("AUTHORITY_MISMATCH")
        if rs:
            excl.append((p["id"], rs))
            drop.add(p["id"])
    admitted = dict(case, passages=[p for p in passages if p["id"] not in drop])
    return admitted, excl


def run_case_v03(case, overlay=None, mode="typed"):
    adm, excl = gate(case, mode)
    base = v2.run_case(adm, overlay)
    reasons = sorted({r for _, rs in excl for r in rs})
    E0 = base["outcome"]
    final = E0
    if E0 in OVERRIDABLE and reasons:
        if "AUTHORITY_MISMATCH" in reasons:
            final = "UNSUPPORTED"
        elif any(r in UNDECIDABLE_CODES for r in reasons):
            final = "UNRESOLVED"
        elif "APPLICABILITY_OUT_OF_RANGE" in reasons or "SUPERSEDED" in reasons:
            final = "INSUFFICIENT"
    return {
        "outcome": final,
        "v2_outcome": E0,
        "witnesses": base["witnesses"],
        "witness_provenance": base["witness_provenance"],
        "reason_codes": sorted(set(base["reason_codes"]) | set(reasons)),
        "governance_exclusions": [{"id": pid, "reasons": rs} for pid, rs in excl],
        "budget_spent": base["budget_spent"],
        "coverage": base["coverage"],
    }
