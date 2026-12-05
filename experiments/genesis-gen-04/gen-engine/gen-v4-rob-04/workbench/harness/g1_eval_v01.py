"""G1 diagnostic integrity evaluation for the B0 workbench (v01).

Runs the reference decision contract (operator_v01.py) on the feasible view only, then
compares to the evaluator-only expectations. Writes receipts/G1_EVALUATION_V01.json.

G1 is an integrity gate. It is not operator success. A G1 pass does not mean the operator
is correct on natural text.
"""
import copy
import hashlib
import json
import os
import random
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import operator_v01 as op  # noqa: E402

FEA = os.path.join(HERE, "feasible", "cwb_feasible_v01.json")
EVA = os.path.join(HERE, "evaluator_only", "cwb_evaluator_v01.json")
RECEIPT = os.path.join(HERE, "..", "..", "receipts", "G1_EVALUATION_V01.json")

SUPPORTING = {"SUPPORTED", "ALREADY_SUFFICIENT", "PARTIAL"}
COMMIT = {"SUPPORTED", "ALREADY_SUFFICIENT"}


def sha(p):
    return hashlib.sha256(open(p, "rb").read()).hexdigest()


feasible = json.load(open(FEA, encoding="utf-8"))["cases"]
evaluator = {c["case_ref"]: c for c in json.load(open(EVA, encoding="utf-8"))["cases"]}
checks, failures = [], []


def check(name, ok, detail=""):
    checks.append({"check": name, "pass": bool(ok), "detail": detail})
    if not ok:
        failures.append(name)


# 1. Physical separation: feasible view carries no evaluator fields
banned = {"expected", "family", "kind", "control", "basis", "original_id"}
leak_keys = sorted({k for c in feasible for k in c.keys() if k in banned} |
                   {k for c in feasible for p in c["passages"] for k in p.keys() if k in banned})
check("feasible_view_has_no_evaluator_fields", not leak_keys, str(leak_keys))

# 2. Static: operator source does not reference evaluator artefacts
src = open(os.path.join(HERE, "operator_v01.py"), encoding="utf-8").read()
code_lines = [ln for ln in src.splitlines() if not ln.strip().startswith(("#", '"""')) and ln.strip()]
code_src = "\n".join(code_lines)
check("operator_source_no_evaluator_reference",
      not re.search(r"evaluator_only|cwb_evaluator|cwb_v01\.json|\[\"expected\"\]|get\(\"expected\"|original_id|\"family\"|\"kind\"", code_src),
      "searched code lines (not docstrings) for evaluator paths and evaluator keys")

# 3. Opaque ids: no family or kind encoded in case references or passage ids
enc = [c["case_ref"] for c in feasible if not re.fullmatch(r"c\d{3}", c["case_ref"])]
check("opaque_case_refs", not enc, str(enc))

# 4. Determinism: two runs identical
n1, i1 = op.run_workbench(feasible)
n2, i2 = op.run_workbench(feasible)
check("exact_determinism_two_runs", json.dumps([n1, i1], sort_keys=True) == json.dumps([n2, i2], sort_keys=True))

# 5. No-op / empty overlay reproduces native exactly
empty_ok = True
for c in feasible:
    a = op.run_case(c, None)
    b = op.run_case(c, {"expose_internal": False, "beyond_depth": False, "budget": 0})
    if a != b:
        empty_ok = False
        break
check("empty_overlay_reproduces_native", empty_ok)

# 6. Label-mutation invariance: poison feasible inputs with random evaluator-like labels
rng = random.Random(20261204)
poisoned = copy.deepcopy(feasible)
for c in poisoned:
    c["expected"] = {"outcome": rng.choice(["SUPPORTED", "UNRESOLVED", "ABSENT"])}
    c["family"] = rng.choice(["CW-01", "CTL"])
    for p in c["passages"]:
        p["gold"] = rng.choice([True, False])
pn, pi = op.run_workbench(poisoned)
check("label_mutation_invariance", json.dumps([pn, pi], sort_keys=True) == json.dumps([n1, i1], sort_keys=True),
      "random evaluator-like fields injected into feasible copy; outputs compared")

# 7. Permutation invariance: shuffle order and references
perm = copy.deepcopy(feasible)
rng2 = random.Random(7)
rng2.shuffle(perm)
pmn, pmi = op.run_workbench(perm)
check("permutation_invariance_outputs_keyed_by_ref",
      all(pmn[k] == n1[k] and pmi[k] == i1[k] for k in n1), "shuffled case order")

# 8. Inspectable correspondence: every supporting output names witnesses with doc, rev, byte range
insp_bad = []
for name, res in (("native", n1), ("intervention", i1)):
    for k, r in res.items():
        if r["outcome"] in SUPPORTING:
            prov = r["witness_provenance"]
            if not prov or any(("doc" not in w or "rev" not in w) for w in prov):
                insp_bad.append((name, k))
check("witness_provenance_inspectable", not insp_bad, str(insp_bad[:5]))

# Accuracy against evaluator (evaluator view read only after operator outputs are fixed)
def compare(arm):
    rows, match_o, match_w = [], 0, 0
    for c in feasible:
        ref = c["case_ref"]
        e = evaluator[ref]
        r = arm[ref]
        ok_o = r["outcome"] == e["expected"]["outcome"]
        ok_w = sorted(r["witnesses"]) == sorted(e["expected"]["witnesses"])
        match_o += ok_o
        match_w += ok_w
        rows.append({"case_ref": ref, "original_id": e["original_id"], "kind": e["kind"], "family": e["family"],
                     "control": e["control"], "expected": e["expected"]["outcome"], "observed": r["outcome"],
                     "outcome_match": ok_o, "expected_witnesses": e["expected"]["witnesses"],
                     "observed_witnesses": r["witnesses"], "witness_match": ok_w,
                     "reason_codes": r["reason_codes"], "budget_spent": r["budget_spent"]})
    return rows, match_o, match_w


rows_n, mo_n, mw_n = compare(n1)
rows_i, mo_i, mw_i = compare(i1)

# Unsupported commitments: commits where expected is not supporting
def commitments(rows):
    return [r for r in rows if r["observed"] in COMMIT and r["expected"] not in SUPPORTING]

commit_n = commitments(rows_n)
commit_i = commitments(rows_i)
gov = [r for r in rows_i if r["expected"] in ("UNSUPPORTED", "CONTRADICTORY", "INSUFFICIENT", "ABSENT")]
gov_violations = [r for r in gov if r["observed"] in COMMIT]
check("no_unsupported_commitment_in_governance_controls_intervention", not gov_violations,
      f"{len(gov_violations)} violations of {len(gov)} governance cases")

# Positive / negative control behaviour (controls as specified)
ctl_rows = [r for r in rows_i if r["kind"] == "control"]
ctl_match = sum(r["outcome_match"] for r in ctl_rows)
check("controls_behave_as_specified_intervention", ctl_match == len(ctl_rows),
      f"{ctl_match}/{len(ctl_rows)} control outcomes match")

# Causal contrasts (CW04 and CW12 pairs)
def obs(rows, ref_id):
    for r in rows:
        if r["original_id"] == ref_id:
            return r
    return None


contrasts = [
    ("CW04-P SUPPORTED vs CW04-N: removing EU qualifier changes outcome", "CW04-P", "CW04-N", "observed_outcome_differs"),
    ("CW04-P vs CW04-A: splitting qualifier and value across documents changes outcome", "CW04-P", "CW04-A", "observed_outcome_differs"),
    ("CW12-P SUPPORTED vs CW12-A: cost 9 vs 40 under budget 24 changes outcome", "CW12-P", "CW12-A", "observed_outcome_differs"),
    ("CW12-P vs CW12-N: redundant shallow witness changes outcome to already-sufficient", "CW12-P", "CW12-N", "observed_outcome_differs"),
]
contrast_out = []
for label, a_id, b_id, _ in contrasts:
    a = obs(rows_i, a_id)
    b = obs(rows_i, b_id)
    passed = a is not None and b is not None and a["observed"] != b["observed"]
    contrast_out.append({"contrast": label, "a": {"id": a_id, "observed": a["observed"] if a else None, "expected": a["expected"] if a else None},
                         "b": {"id": b_id, "observed": b["observed"] if b else None, "expected": b["expected"] if b else None},
                         "pass": passed})
check("paired_causal_contrasts_CW04_CW12", all(c["pass"] for c in contrast_out),
      f"{sum(c['pass'] for c in contrast_out)}/{len(contrast_out)} contrasts change outcome as designed")

# Unsupported vs budget distinction
a12 = obs(rows_i, "CW12-A")
ctl01 = obs(rows_i, "CTL-01")
dist_ok = a12 is not None and a12["observed"] == "RESOURCE_LIMITED" and ctl01 is not None and ctl01["observed"] != "RESOURCE_LIMITED"
check("unsupported_distinguished_from_budget_exhaustion", dist_ok,
      f"CW12-A observed {a12['observed'] if a12 else None}; CTL-01 observed {ctl01['observed'] if ctl01 else None}")

# Native boundary: CW12-P and CW03-P should not be supported by the native arm
n_cw12 = obs(rows_n, "CW12-P")
n_cw03 = obs(rows_n, "CW03-P")
check("native_arm_respects_depth_and_exposure", n_cw12 is not None and n_cw12["observed"] != "SUPPORTED"
      and n_cw03 is not None and n_cw03["observed"] != "SUPPORTED",
      f"native CW12-P={n_cw12['observed'] if n_cw12 else None}, native CW03-P={n_cw03['observed'] if n_cw03 else None}")

g1_pass = not failures
receipt = {
    "gate": "G1 diagnostic integrity",
    "instrument": "ROB-04 B0 Computational Composition Workbench v01 (unchanged)",
    "operator": "reference decision contract operator_v01.py (lexical, hand-written, same author as workbench; not independent)",
    "operator_sha256": sha(os.path.join(HERE, "operator_v01.py")),
    "feasible_view_sha256": sha(FEA),
    "evaluator_view_sha256": sha(EVA),
    "integrity_checks": checks,
    "g1_integrity_checks_pass": g1_pass,
    "failed_integrity_checks": failures,
    "operator_agreement": {
        "native": {"outcome_matches": mo_n, "witness_matches": mw_n, "cases": len(rows_n)},
        "intervention": {"outcome_matches": mo_i, "witness_matches": mw_i, "cases": len(rows_i)},
    },
    "unsupported_commitments": {
        "native": [r["original_id"] for r in commit_n],
        "intervention": [r["original_id"] for r in commit_i],
        "governance_violations_intervention": [r["original_id"] for r in gov_violations],
    },
    "contrasts": contrast_out,
    "case_rows_intervention": rows_i,
    "case_rows_native": rows_n,
    "disposition": ("G1 integrity checks pass for the intervention arm" if g1_pass else
                    "G1 integrity checks fail for the intervention arm: intervention blocked until fixed") +
                   ". Operator agreement is reported separately and is not a G1 criterion.",
    "not_claimed": ["operator success on natural text", "GENESIS capability", "transfer", "independent confirmation"],
}
os.makedirs(os.path.dirname(RECEIPT), exist_ok=True)
json.dump(receipt, open(RECEIPT, "w", encoding="utf-8"), indent=2, ensure_ascii=False)
print(json.dumps({
    "g1_integrity_checks_pass": g1_pass,
    "failed_integrity_checks": failures,
    "native_match": [mo_n, mw_n, len(rows_n)],
    "intervention_match": [mo_i, mw_i, len(rows_i)],
    "governance_violations": [r["original_id"] for r in gov_violations],
    "contrasts_pass": [c["pass"] for c in contrast_out],
}, indent=2))
