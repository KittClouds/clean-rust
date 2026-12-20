"""G1 diagnostic evaluation for the B0 workbench, successor v02.

Separates two kinds of result, as the V01 receipt did not:
  A. Integrity checks (must pass for G1 integrity PASS). Properties of the harness and the
     contract: separation, determinism, no-op, invariance, provenance, no native label, ABSENT rule.
  B. Agreement measures (reported; NOT part of the integrity pass). Outcome and witness
     agreement with expectations, controls, contrasts, and commitments.

The disposition rule is declared below, before the evaluation runs, and written to the receipt.
G1 is not operator success. Agreement results describe the reference contract on this fixture.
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
import operator_v02 as op  # noqa: E402

FEA = os.path.join(HERE, "feasible", "cwb_feasible_v02.json")
EVA = os.path.join(HERE, "evaluator_only", "cwb_evaluator_v02.json")
RECEIPT = os.path.join(HERE, "..", "..", "receipts", "G1_EVALUATION_V02.json")

SUPPORTING = {"SUPPORTED", "ALREADY_SUFFICIENT", "PARTIAL"}
COMMIT = {"SUPPORTED", "ALREADY_SUFFICIENT"}
GOV_EXPECTED = ("UNSUPPORTED", "CONTRADICTORY", "INSUFFICIENT", "ABSENT")

# Pre-declared disposition rule for V02 (written before the run):
#   G1-V02 integrity PASS  <=> all integrity checks pass.
#   G1-V02 disposition PASS <=> integrity PASS AND zero unsupported commitments overall
#                              AND zero governance-subset commitments (intervention arm).
# Agreement counts are reported and are not a PASS criterion on their own.

feasible = json.load(open(FEA, encoding="utf-8"))["cases"]
evaluator = {c["case_ref"]: c for c in json.load(open(EVA, encoding="utf-8"))["cases"]}
integrity, failures = [], []


def check(name, ok, detail=""):
    integrity.append({"check": name, "pass": bool(ok), "detail": detail})
    if not ok:
        failures.append(name)


# I-1 physical separation
banned = {"expected", "family", "kind", "control", "basis", "original_id", "dimensions"}
leak = sorted({k for c in feasible for k in c.keys() if k in banned} |
              {k for c in feasible for p in c["passages"] for k in p.keys() if k in banned})
check("I1_feasible_view_has_no_evaluator_fields", not leak, str(leak))

# I-2 static: operator source does not reference evaluator artefacts (code lines only)
src = open(os.path.join(HERE, "operator_v02.py"), encoding="utf-8").read()
code = "\n".join(ln for ln in src.splitlines() if ln.strip() and not ln.strip().startswith("#"))
check("I2_operator_source_no_evaluator_reference",
      not re.search(r"evaluator_only|cwb_evaluator|cwb_v0[12]\.json|\[\"expected\"\]|get\(\"expected\"|original_id", code))

# I-3 opaque references
enc = [c["case_ref"] for c in feasible if not re.fullmatch(r"c\d{3}", c["case_ref"])]
check("I3_opaque_case_refs", not enc, str(enc))

# I-4 determinism
n1, i1 = op.run_workbench(feasible)
n2, i2 = op.run_workbench(feasible)
check("I4_exact_determinism", json.dumps([n1, i1], sort_keys=True) == json.dumps([n2, i2], sort_keys=True))

# I-5 empty overlay reproduces native
empty_ok = all(op.run_case(c, None) == op.run_case(c, {"expose_internal": False, "beyond_depth": False, "budget": 0})
               for c in feasible)
check("I5_empty_overlay_reproduces_native", empty_ok)

# I-6 label mutation invariance (random evaluator-like labels injected into feasible copy)
rng = random.Random(20261204)
poisoned = copy.deepcopy(feasible)
for c in poisoned:
    c["expected"] = {"outcome": rng.choice(["SUPPORTED", "UNRESOLVED", "ABSENT"])}
    c["family"] = rng.choice(["CW-01", "CTL"])
    for p in c["passages"]:
        p["gold"] = rng.choice([True, False])
pn, pi = op.run_workbench(poisoned)
check("I6_label_mutation_invariance", json.dumps([pn, pi], sort_keys=True) == json.dumps([n1, i1], sort_keys=True))

# I-7 permutation invariance
perm = copy.deepcopy(feasible)
random.Random(7).shuffle(perm)
pmn, pmi = op.run_workbench(perm)
check("I7_permutation_invariance", all(pmn[k] == n1[k] and pmi[k] == i1[k] for k in n1))

# I-8 witness provenance inspectable for supporting outputs
bad = []
for name, res in (("native", n1), ("intervention", i1)):
    for k, r in res.items():
        if r["outcome"] in SUPPORTING and r["witnesses"]:
            if any(("doc" not in w or "rev" not in w) for w in r["witness_provenance"]):
                bad.append((name, k))
check("I8_witness_provenance_inspectable", not bad, str(bad[:5]))

# I-9 native arm never emits ALREADY_SUFFICIENT (O2-10)
nat_as = [k for k, r in n1.items() if r["outcome"] == "ALREADY_SUFFICIENT"]
check("I9_native_arm_never_emits_ALREADY_SUFFICIENT", not nat_as, str(nat_as))

# I-10 ABSENT only where the case declares complete corpus
absent_undeclared = [c["case_ref"] for c in feasible
                     if (i1[c["case_ref"]]["outcome"] == "ABSENT" or n1[c["case_ref"]]["outcome"] == "ABSENT")
                     and c.get("corpus_completeness") != "declared_complete"]
check("I10_ABSENT_only_with_declared_completeness", not absent_undeclared, str(absent_undeclared))

# I-11 truncation: INSUFFICIENT from truncation only where declared
trunc_undeclared = [c["case_ref"] for c in feasible
                    if (i1[c["case_ref"]]["outcome"] == "INSUFFICIENT" and not (c.get("truncation") or {}).get("declared"))
                    and evaluator[c["case_ref"]]["expected"]["outcome"] != "INSUFFICIENT"]
check("I11_truncation_label_only_where_declared", not trunc_undeclared, str(trunc_undeclared))

# ---------- B. agreement (reported, not integrity) ----------
def rows_for(arm):
    rows = []
    for c in feasible:
        ref = c["case_ref"]
        e = evaluator[ref]
        r = arm[ref]
        rows.append({"case_ref": ref, "original_id": e["original_id"], "kind": e["kind"], "family": e["family"],
                     "control": e["control"], "expected": e["expected"]["outcome"], "observed": r["outcome"],
                     "outcome_match": r["outcome"] == e["expected"]["outcome"],
                     "expected_witnesses": e["expected"]["witnesses"], "observed_witnesses": r["witnesses"],
                     "witness_match": sorted(r["witnesses"]) == sorted(e["expected"]["witnesses"]),
                     "dimensions": r["dimensions"], "reason_codes": r["reason_codes"]})
    return rows


rows_n, rows_i = rows_for(n1), rows_for(i1)
legacy_ids = [r for r in rows_i if not r["original_id"].startswith("ADD-")]
add_ids = [r for r in rows_i if r["original_id"].startswith("ADD-")]


def agree(rows):
    return {"outcome_matches": sum(r["outcome_match"] for r in rows), "witness_matches": sum(r["witness_match"] for r in rows), "cases": len(rows)}


def commitments(rows):
    return [r["original_id"] for r in rows if r["observed"] in COMMIT and r["expected"] not in SUPPORTING]


com_i = [r for r in rows_i if r["observed"] in COMMIT and r["expected"] not in SUPPORTING]
com_n = [r for r in rows_n if r["observed"] in COMMIT and r["expected"] not in SUPPORTING]
gov_rows = [r for r in rows_i if r["expected"] in GOV_EXPECTED]
gov_viol = [r["original_id"] for r in gov_rows if r["observed"] in COMMIT]
ctl = [r for r in rows_i if r["kind"] == "control" and not r["original_id"].startswith("ADD-")]
ctl_match = sum(r["outcome_match"] for r in ctl)
ctl_legacy = [r for r in ctl]


def obs(rows, oid):
    for r in rows:
        if r["original_id"] == oid:
            return r
    return None


contrasts = [("CW04-P vs CW04-N", "CW04-P", "CW04-N"), ("CW04-P vs CW04-A", "CW04-P", "CW04-A"),
             ("CW12-P vs CW12-A", "CW12-P", "CW12-A"), ("CW12-P vs CW12-N", "CW12-P", "CW12-N")]
contrast_out = []
for label, a_id, b_id in contrasts:
    a, b = obs(rows_i, a_id), obs(rows_i, b_id)
    contrast_out.append({"contrast": label, "a": {"id": a_id, "observed": a["observed"], "expected": a["expected"]},
                         "b": {"id": b_id, "observed": b["observed"], "expected": b["expected"]},
                         "designed_difference_observed": a["observed"] != b["observed"],
                         "designed_difference_expected": a["expected"] != b["expected"]})

disposition_pass = (not failures) and not com_i and not gov_viol
receipt = {
    "gate": "G1 diagnostic (successor V02)",
    "instrument": "ROB-04 B0 Computational Composition Workbench v02 (successor of v01; v01 unchanged)",
    "operator": "reference decision contract operator_v02.py (lexical, hand-written, same author as the workbench; not independent)",
    "operator_sha256": hashlib.sha256(open(os.path.join(HERE, "operator_v02.py"), "rb").read()).hexdigest(),
    "feasible_view_sha256": hashlib.sha256(open(FEA, "rb").read()).hexdigest(),
    "evaluator_view_sha256": hashlib.sha256(open(EVA, "rb").read()).hexdigest(),
    "pre_declared_disposition_rule": "integrity PASS and zero unsupported commitments (overall and governance subset), intervention arm",
    "integrity_checks": integrity,
    "integrity_pass": not failures,
    "failed_integrity_checks": failures,
    "agreement_reported_not_integrity": {
        "native": agree(rows_n), "intervention": agree(rows_i),
        "legacy_cases_only_intervention": {"outcome_matches": sum(r["outcome_match"] for r in legacy_ids), "cases": len(legacy_ids)},
        "added_controls_intervention": {"outcome_matches": sum(r["outcome_match"] for r in add_ids), "cases": len(add_ids),
                                        "rows": [{"id": r["original_id"], "expected": r["expected"], "observed": r["observed"]} for r in add_ids]},
        "controls_CTL_intervention": {"outcome_matches": ctl_match, "cases": len(ctl)},
    },
    "unsupported_commitments": {
        "native": com_n and [r["original_id"] for r in com_n],
        "intervention": [r["original_id"] for r in com_i],
        "intervention_count": len(com_i),
        "governance_subset_intervention": gov_viol,
    },
    "contrasts": contrast_out,
    "G1_V02_disposition": ("PASS" if disposition_pass else "FAIL"),
    "disposition_note": ("Integrity and commitment criteria met under the pre-declared rule." if disposition_pass else
                         "FAIL under the pre-declared rule: see failed integrity checks and/or unsupported commitments."),
    "case_rows_intervention": rows_i,
    "case_rows_native": rows_n,
    "not_claimed": ["operator success on natural text", "GENESIS kernel capability", "transfer",
                    "independent confirmation", "generalisation beyond this fixture; added controls were written before operator_v02 but are in-sample for its fixes"],
}
os.makedirs(os.path.dirname(RECEIPT), exist_ok=True)
json.dump(receipt, open(RECEIPT, "w", encoding="utf-8"), indent=2, ensure_ascii=False)
print(json.dumps({"integrity_pass": not failures, "failed": failures,
                  "agreement_intervention": agree(rows_i), "agreement_native": agree(rows_n),
                  "commitments_intervention": [r["original_id"] for r in com_i],
                  "governance_violations": gov_viol, "controls": [ctl_match, len(ctl)],
                  "disposition": receipt["G1_V02_disposition"]}, indent=2))
