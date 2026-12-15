"""Build the versioned successor workbench (V02) from the frozen V01 workbench.

Reads  : workbench/cwb_v01.json          (frozen; never written here)
Writes : workbench/cwb_v02.json          (successor instrument)
         workbench/CHANGE_LEDGER_V02.json (every change, original and revised, with basis)

Changes are limited to the ledger entries below. No expected outcome is changed except
where a ledger entry says so. Added controls ADD-01..04 are authored here, before
operator_v02.py exists, and are diagnostic only (the operator was written after them).
"""
import copy
import hashlib
import json
import os

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, "cwb_v01.json")
DST = os.path.join(HERE, "cwb_v02.json")
LEDGER = os.path.join(HERE, "CHANGE_LEDGER_V02.json")


def sha(p):
    return hashlib.sha256(open(p, "rb").read()).hexdigest()


src_bytes_sha = sha(SRC)
wb = json.load(open(SRC, encoding="utf-8"))
v2 = copy.deepcopy(wb)
cases = {c["id"]: c for c in v2["cases"]}
ledger = []


def log(cid, kind, field, original, revised, basis, implication):
    ledger.append({"change": f"CHG-{len(ledger) + 1:02d}", "case": cid, "kind": kind, "field": field,
                   "original": original, "revised": revised, "basis": basis,
                   "historical_comparability": implication})


# CHG-01..04: legacy ALREADY_SUFFICIENT expectations are restated, not relabelled.
# The legacy label is kept. A dimension block is added so that evidence sufficiency and
# acquisition contribution are scored separately (see owner question on outcome axes).
AS_CASES = ["CW10-P", "CW10-N", "CW12-N", "CTL-10"]
for cid in AS_CASES:
    c = cases[cid]
    orig = copy.deepcopy(c["expected"])
    c["expected"]["dimensions"] = {"evidence": "SUPPORTED", "acquisition": "NOT_NEEDED"}
    log(cid, "semantic_restatement", "expected.dimensions", orig,
        {"outcome": orig["outcome"], "dimensions": c["expected"]["dimensions"]},
        "ALREADY_SUFFICIENT is a relation to the native arm (overlay adds nothing), not an evidence "
        "status. Evidence is SUPPORTED; acquisition is NOT_NEEDED. Legacy label is retained.",
        "Legacy label unchanged, so V01 outcome agreement remains comparable. Dimension scores are new.")

# CTL-08: expected SUPPORTED kept. The acquisition dimension is added with the same truth value
# as CW10-P (a single visible witness, no acquisition needed).
c = cases["CTL-08"]
orig = copy.deepcopy(c["expected"])
c["expected"]["dimensions"] = {"evidence": "SUPPORTED", "acquisition": "NOT_NEEDED"}
log("CTL-08", "semantic_restatement", "expected.dimensions", orig, {"outcome": "SUPPORTED", "dimensions": c["expected"]["dimensions"]},
    "Evidence unchanged. Acquisition dimension added. The legacy SUPPORTED label is kept because the "
    "duplicate is credited once and no overlay is involved in the expectation.",
    "Outcome label unchanged. Note: the operator's intervention arm may label this ALREADY_SUFFICIENT; that is recorded as instrument ambiguity, not corrected here.")

# CHG (instrument repair): CTL-07 truncation was in the expected outcome but absent from the feasible view.
c = cases["CTL-07"]
orig = {"native": c.get("native"), "truncation": None,
        "passage_ranks": {p["id"]: p.get("rank") for p in c["passages"]}}
c["native"] = {"structural_depth": 3, "budget_units": 0}
c["truncation"] = {"declared": True, "hops_visible": 3, "hops_available": 5,
                   "note": "graph traversal stopped at structural depth 3; further hops not provided"}
for i, p in enumerate(c["passages"], 1):
    p["rank"] = i
    p["acquisition_cost"] = 0
log("CTL-07", "instrument_repair", "native, truncation, passage rank",
    orig, {"native": c["native"], "truncation": c["truncation"],
           "passage_ranks": {p["id"]: p["rank"] for p in c["passages"]}},
    "Missing runtime information: the expected INSUFFICIENT depends on a declared truncation that V01 "
    "did not provide to the operator. Expected outcome unchanged.",
    "Changes the feasible input for CTL-07 only. V01 CTL-07 results are not comparable to V02 CTL-07.")

# CHG (instrument repair): CTL-11 ABSENT requires a declared complete corpus.
c = cases["CTL-11"]
orig = {"corpus_completeness": None}
c["corpus_completeness"] = "declared_complete"
log("CTL-11", "instrument_repair", "corpus_completeness", orig, {"corpus_completeness": "declared_complete"},
    "ABSENT is defined as 'the declared environment truly lacks the information'. Without a completeness "
    "declaration the operator cannot distinguish ABSENT from UNRESOLVED. Expected outcome unchanged.",
    "Declares completeness for this control only. The declaration is a design choice for this control, not a property of the corpus.")

# Added controls (diagnostic, authored before operator_v02). Each targets one diagnosed mechanism.
ADDED = [
    {"id": "ADD-01", "family": "ADD", "kind": "positive", "control": None,
     "need": "Where did project Q merge?",
     "passages": [{"id": "r1", "ns": "corpus", "doc": "merge-note", "rev": 1, "runtime_visible": True,
                   "text": "Project Q merged into project R."}],
     "expected": {"outcome": "SUPPORTED", "witnesses": ["r1"], "obligation": "r1 (inflected verb form of the need)",
                  "dimensions": {"evidence": "SUPPORTED", "acquisition": "NOT_NEEDED"}},
     "basis": "Inflected form of a need verb ('merged' for 'merge') should match. Tests morphology."},
    {"id": "ADD-02", "family": "ADD", "kind": "positive", "control": None,
     "need": "What is the limit in megabytes?",
     "passages": [{"id": "r1", "ns": "corpus", "doc": "limits-note", "rev": 1, "runtime_visible": True,
                   "text": "The limit is 20 MB."}],
     "expected": {"outcome": "SUPPORTED", "witnesses": ["r1"], "obligation": "r1 (unit MB equals megabytes)",
                  "dimensions": {"evidence": "SUPPORTED", "acquisition": "NOT_NEEDED"}},
     "basis": "Unit abbreviation and full name denote the same unit. Tests unit normalisation."},
    {"id": "ADD-03", "family": "ADD", "kind": "positive", "control": None,
     "need": "What is the rollback procedure for Service K?",
     "passages": [
         {"id": "r1", "ns": "corpus", "doc": "runbook-k-a", "rev": 1, "runtime_visible": True, "rank": 2, "acquisition_cost": 1,
          "text": "Service K rollback: run k-revert, then restart the worker."},
         {"id": "r2", "ns": "corpus", "doc": "runbook-k-b", "rev": 1, "runtime_visible": True, "rank": 5, "acquisition_cost": 1,
          "text": "Rollback for Service K: run k-revert, then restart the worker."}],
     "native": {"structural_depth": 24, "budget_units": 24},
     "expected": {"outcome": "ALREADY_SUFFICIENT", "witnesses": ["r1"], "obligation": "r1 within native depth; r2 not needed",
                  "dimensions": {"evidence": "SUPPORTED", "acquisition": "NOT_NEEDED"}},
     "basis": "Two equally covering witnesses within native depth. The shallower and cheaper one is used. Tests deterministic tie-break."},
    {"id": "ADD-04", "family": "ADD", "kind": "negative", "control": None,
     "need": "What is the cache limit in the EU region?",
     "passages": [{"id": "r1", "ns": "corpus", "doc": "cache-note", "rev": 1, "runtime_visible": True,
                   "text": "The cache limit applies only to the EU region."}],
     "expected": {"outcome": "UNRESOLVED", "witnesses": [], "obligation": "qualifier present, value absent",
                  "dimensions": {"evidence": "UNRESOLVED", "acquisition": "NOT_APPLICABLE"}},
     "basis": "The need asks for a value. The only passage has the qualifier and no value. Tests the value slot."},
]
for a in ADDED:
    v2["cases"].append(a)
    log(a["id"], "added_control", "case", None, {"need": a["need"], "expected": a["expected"]["outcome"]},
        a["basis"], "New case. No V01 comparison exists. Diagnostic only: operator_v02 was written after these were authored.")

# Dimension vocabulary recorded in the successor header.
v2["version"] = "v02"
v2["predecessor"] = {"file": "cwb_v01.json", "sha256": src_bytes_sha}
v2["outcome_vocabulary_dimensions"] = {
    "evidence": ["SUPPORTED", "PARTIAL", "UNRESOLVED", "UNSUPPORTED", "CONTRADICTORY", "INSUFFICIENT", "ABSENT"],
    "acquisition": ["NOT_NEEDED", "CONTRIBUTED", "NOT_APPLICABLE"],
    "execution": ["COMPLETE", "RESOURCE_LIMITED"],
}
v2["note"] = ("Successor to cwb_v01.json. Changes are listed in CHANGE_LEDGER_V02.json. "
              "Synthetic development fixture. Diagnostic and regression use only. Not an evaluation population.")
json.dump(v2, open(DST, "w", encoding="utf-8"), indent=2, ensure_ascii=False)
json.dump({"predecessor_sha256": src_bytes_sha, "successor_sha256": sha(DST), "changes": ledger,
           "unchanged_expected_outcomes": "all V01 expected.outcome labels unchanged",
           "not_claimed": ["correctness of any expectation beyond the recorded restatements", "independence of added controls"]},
          open(LEDGER, "w", encoding="utf-8"), indent=2, ensure_ascii=False)
print("wrote", DST, sha(DST))
print("ledger entries", len(ledger))
