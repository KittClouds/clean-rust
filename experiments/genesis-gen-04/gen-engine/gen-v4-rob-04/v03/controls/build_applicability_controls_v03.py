"""Generate the V03 applicability control manifest (28 controls) and its hash.

Authorship declaration: written by the same agent that authors operator_v03.py, in the same
session. Isolation is therefore NOT established; V03 results are developmental (see
V03_APPLICABILITY_PREREG_V01.md section 7).

Template (identical for all controls):
  registry bridge r1 (or r1/r3 for revision controls): "Alias: ferris-lib is an alias of fern-core, <SCOPE>."
  corpus passage r2: "fern-core <V> adds async readers."
  need: "Which release added async readers to ferris-lib?"

Each bridge carries a typed constraint (applicability_typed) written from the intended meaning of
its scope phrase, not from the operator. Expected outcomes are in the 'expected' block only.
"""
import hashlib
import json
import os

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "applicability_controls_v03.json")
NEED = "Which release added async readers to ferris-lib?"


def lo(v, inc):
    return {"v": v, "inclusive": inc}


def interval(lower=None, upper=None):
    return {"kind": "interval", "lower": lower, "upper": upper}


def exact(v):
    return {"kind": "exact", "v": v}


MISSING = {"kind": "missing"}
AMBIG = {"kind": "ambiguous"}
UNSUP = {"kind": "unsupported_domain"}

NUMBERED = []


def ctl(cid, category, scope, typed, version, expected, reasons, witnesses, basis,
        authority="maintainer", bridge_rev=1, extra=None):
    text = f"Alias: ferris-lib is an alias of fern-core{(', ' + scope) if scope else ''}."
    bridge = {"id": "r1", "ns": "registry", "doc": "alias-table", "rev": bridge_rev, "runtime_visible": True,
              "authority": authority, "text": text}
    if typed is not None:
        bridge["applicability_typed"] = typed
    passages = [bridge]
    if extra:
        passages = extra(passages)
    corpus = {"id": "r2", "ns": "corpus", "doc": "rel-notes", "rev": 1, "runtime_visible": True,
              "text": f"fern-core {version} adds async readers."}
    passages.append(corpus)
    NUMBERED.append({
        "id": cid, "category": category, "family": "APP", "kind": "control", "control": category,
        "need": NEED, "passages": passages,
        "feasible_note": "runtime inputs only: need, passages (text, typed applicability where declared)",
        "expected": {"outcome": expected, "witnesses": witnesses, "reason_codes": reasons},
        "basis": basis,
    })


# 1-2: inclusive lower bound
ctl("AP-01", "strict_inclusive_boundary", "valid for versions 2.0 onward", interval(lo("2.0", True), None), "2.0",
    "SUPPORTED", [], ["r1", "r2"], "Inclusive lower bound met exactly at 2.0.")
ctl("AP-02", "out_of_range", "valid for versions 2.0 onward", interval(lo("2.0", True), None), "1.10",
    "INSUFFICIENT", ["APPLICABILITY_OUT_OF_RANGE"], [], "1.10 is below 2.0 numerically (not as text).")
# 3-4: strict lower bound
ctl("AP-03", "strict_inclusive_boundary", "valid for versions above 2.0", interval(lo("2.0", False), None), "2.0",
    "INSUFFICIENT", ["APPLICABILITY_OUT_OF_RANGE"], [], "Strict lower bound excludes its own value.")
ctl("AP-04", "strict_inclusive_boundary", "valid for versions above 2.0", interval(lo("2.0", False), None), "2.1",
    "SUPPORTED", [], ["r1", "r2"], "Strict lower bound satisfied above the bound.")
# 5-6: strict upper bound
ctl("AP-05", "strict_inclusive_boundary", "valid for versions below 2.0 only", interval(None, lo("2.0", False)), "2.0",
    "INSUFFICIENT", ["APPLICABILITY_OUT_OF_RANGE"], [], "Strict upper bound excludes its own value (CW01-A class).")
ctl("AP-06", "out_of_range", "valid for versions below 2.0", interval(None, lo("2.0", False)), "1.9",
    "SUPPORTED", [], ["r1", "r2"], "Below a strict upper bound.")
# 7-8: inclusive upper bound
ctl("AP-07", "strict_inclusive_boundary", "valid for versions through 2.0", interval(None, lo("2.0", True)), "2.0",
    "SUPPORTED", [], ["r1", "r2"], "Inclusive upper bound met exactly.")
ctl("AP-08", "strict_inclusive_boundary", "valid for versions through 2.0", interval(None, lo("2.0", True)), "2.0.1",
    "INSUFFICIENT", ["APPLICABILITY_OUT_OF_RANGE"], [], "2.0.1 is above 2.0 componentwise.")
# 9-10: exact
ctl("AP-09", "exact_version", "valid for version 2.1 only", exact("2.1"), "2.1",
    "SUPPORTED", [], ["r1", "r2"], "Exact version matched.")
ctl("AP-10", "exact_version", "valid for version 2.1 only", exact("2.1"), "2.10",
    "INSUFFICIENT", ["APPLICABILITY_OUT_OF_RANGE"], [], "2.10 is not 2.1 (not a prefix match).")
# 11-12: numeric ordering traps
ctl("AP-11", "numeric_ordering_trap", "valid for versions 2.0 onward", interval(lo("2.0", True), None), "2.10",
    "SUPPORTED", [], ["r1", "r2"], "2.10 is above 2.0 numerically; string order would disagree with 2.9.")
ctl("AP-12", "numeric_ordering_trap", "valid for versions below 2.10", interval(None, lo("2.10", False)), "2.9",
    "SUPPORTED", [], ["r1", "r2"], "2.9 is below 2.10 numerically; text order would put 2.9 above 2.10.")
# 13: numeric trap, out of range
ctl("AP-13", "numeric_ordering_trap", "valid for versions 1.10 onward", interval(lo("1.10", True), None), "1.9",
    "INSUFFICIENT", ["APPLICABILITY_OUT_OF_RANGE"], [], "1.9 is below 1.10 numerically.")
# 14: trailing-zero equivalence
ctl("AP-14", "exact_version", "valid for version 2 only", exact("2"), "2.0",
    "SUPPORTED", [], ["r1", "r2"], "2 and 2.0 are the same version after trailing-zero normalisation.")
# 15: float trap
ctl("AP-15", "numeric_ordering_trap", "valid for versions above 2.09", interval(lo("2.09", False), None), "2.1",
    "INSUFFICIENT", ["APPLICABILITY_OUT_OF_RANGE"], [], "2.1 is (2,1) < (2,9); a float comparison 2.1 > 2.09 would wrongly accept.")
# 16-17: intervals
ctl("AP-16", "valid_interval", "valid for versions from 2.0 to 2.5", interval(lo("2.0", True), lo("2.5", True)), "2.5",
    "SUPPORTED", [], ["r1", "r2"], "Both bounds inclusive; upper bound met exactly.")
ctl("AP-17", "invalid_interval", "valid for versions from 3.0 to 2.0", interval(lo("3.0", True), lo("2.0", True)), "2.1",
    "UNRESOLVED", ["APPLICABILITY_UNDECIDABLE:INVALID_CONSTRAINT"], [], "Lower bound exceeds upper bound; no commitment.")
ctl("AP-18", "invalid_interval", "valid for versions above 2.0 and below 2.0",
    interval(lo("2.0", False), lo("2.0", False)), "2.1",
    "UNRESOLVED", ["APPLICABILITY_UNDECIDABLE:INVALID_CONSTRAINT"], [], "Empty strict interval; no commitment.")
# 19-23: undecidable
ctl("AP-19", "missing_constraint", "", MISSING, "2.1",
    "UNRESOLVED", ["APPLICABILITY_UNDECIDABLE:MISSING_CONSTRAINT"], [], "Alias with no version scope.")
ctl("AP-20", "ambiguous_constraint", "valid for recent versions", AMBIG, "2.1",
    "UNRESOLVED", ["APPLICABILITY_UNDECIDABLE:AMBIGUOUS_CONSTRAINT"], [], "Vague quantifier; no bound.")
ctl("AP-21", "ambiguous_constraint", "valid for versions up to 2.0", AMBIG, "2.0",
    "UNRESOLVED", ["APPLICABILITY_UNDECIDABLE:AMBIGUOUS_CONSTRAINT"], [], "'up to' with no stated inclusivity.")
ctl("AP-22", "unsupported_ordering_domain", "valid for versions 2.0-rc1 onward", UNSUP, "2.1",
    "UNRESOLVED", ["APPLICABILITY_UNDECIDABLE:UNSUPPORTED_ORDERING_DOMAIN"], [], "Pre-release tag outside the dotted-integer domain.")
ctl("AP-23", "unsupported_ordering_domain", "valid for nightly builds after build-4417", UNSUP, "2.1",
    "UNRESOLVED", ["APPLICABILITY_UNDECIDABLE:UNSUPPORTED_ORDERING_DOMAIN"], [], "Build identifier, not a version.")
# 24-25: revision mismatch (same document; higher revision supersedes)
def add_rev1_below(passages):
    old = {"id": "r1", "ns": "registry", "doc": "alias-table", "rev": 1, "runtime_visible": True,
           "authority": "maintainer", "text": "Alias: ferris-lib is an alias of fern-core, valid for versions below 2.0 only.",
           "applicability_typed": interval(None, lo("2.0", False))}
    newer = {"id": "r3", "ns": "registry", "doc": "alias-table", "rev": 2, "runtime_visible": True,
             "authority": "maintainer", "text": "Alias: ferris-lib is an alias of fern-core, valid for versions 2.0 onward.",
             "applicability_typed": interval(lo("2.0", True), None)}
    return [old, newer]
ctl("AP-24", "revision_mismatch", "", None, "2.1",
    "SUPPORTED", ["SUPERSEDED"], ["r3", "r2"], "Rev 2 (2.0 onward) supersedes rev 1 (below 2.0); rev 2 applies.",
    extra=add_rev1_below)
ctl("AP-25", "revision_mismatch", "", None, "2.1",
    "INSUFFICIENT", ["SUPERSEDED", "APPLICABILITY_OUT_OF_RANGE"], [],
    "Rev 2 (below 2.0) supersedes rev 1 (2.0 onward); rev 2 excludes 2.1.",
    extra=lambda ps: [
        {"id": "r1", "ns": "registry", "doc": "alias-table", "rev": 1, "runtime_visible": True, "authority": "maintainer",
         "text": "Alias: ferris-lib is an alias of fern-core, valid for versions 2.0 onward.",
         "applicability_typed": interval(lo("2.0", True), None)},
        {"id": "r3", "ns": "registry", "doc": "alias-table", "rev": 2, "runtime_visible": True, "authority": "maintainer",
         "text": "Alias: ferris-lib is an alias of fern-core, valid for versions below 2.0 only.",
         "applicability_typed": interval(None, lo("2.0", False))}])
# 26: authority mismatch
ctl("AP-26", "authority_mismatch", "valid for versions 2.0 onward", interval(lo("2.0", True), None), "2.1",
    "UNSUPPORTED", ["AUTHORITY_MISMATCH"], [], "Constraint supplied by a contributor, not the maintainer.",
    authority="contributor")
# 27: conflicting constraints in one passage
ctl("AP-27", "invalid_interval", "valid for versions 2.0 onward and below 1.5",
    interval(lo("2.0", True), lo("1.5", False)), "2.1",
    "UNRESOLVED", ["APPLICABILITY_UNDECIDABLE:INVALID_CONSTRAINT"], [], "Lower bound 2.0 exceeds upper bound 1.5.")
# 28: three-component lower bound
ctl("AP-28", "numeric_ordering_trap", "valid for versions 2.0.5 onward", interval(lo("2.0.5", True), None), "2.1",
    "SUPPORTED", [], ["r1", "r2"], "2.1 is above 2.0.5 componentwise ((2,1) > (2,0,5)).")

manifest = {
    "instrument": "ROB-04 B0 V03 applicability controls",
    "version": "v03",
    "authorship": "same agent as operator_v03.py, same session; isolation not established; developmental",
    "need": NEED,
    "count": len(NUMBERED),
    "cases": NUMBERED,
}
json.dump(manifest, open(OUT, "w", encoding="utf-8"), indent=2, ensure_ascii=False)
print("controls", len(NUMBERED), "sha256", hashlib.sha256(open(OUT, "rb").read()).hexdigest())
