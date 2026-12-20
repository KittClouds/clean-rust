"""Single frozen V03 candidate evaluation (ROB-04 V03, developmental).

Arms:
  R       frozen V02 reference (workbench/harness/operator_v02.py, unchanged)
  V03-T   operator_v03.run_case_v03(mode="typed")
  V03-F   operator_v03.run_case_v03(mode="extract")

Inputs:
  28 applicability controls: feasible view (controls/feasible) for the operator;
                             evaluator view (controls/evaluator) used only for scoring.
  51 V02 cases: feasible view (workbench/harness/feasible) + typed applicability fields on the two CW01
                bridges from the regression view (v03/regression), each checked for text equality.
                Evaluator labels from workbench/harness/evaluator_only (scoring only).

The run refuses to start unless operator_v03.py and the control feasible view match the hashes in
receipts/CANDIDATE_FREEZE_V03.json. It writes receipts/V03_CANDIDATE_EVAL.json. Results are not
edited after the run; a FAIL is banked.
"""
import copy
import hashlib
import json
import os
import random
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "workbench", "harness"))
sys.path.insert(0, HERE)
import operator_v02 as v2  # noqa: E402
import operator_v03 as v3  # noqa: E402

CTL_FEA = os.path.join(HERE, "controls", "feasible", "applicability_feasible_v03.json")
CTL_EVA = os.path.join(HERE, "controls", "evaluator", "applicability_evaluator_v03.json")
V2_FEA = os.path.join(HERE, "..", "workbench", "harness", "feasible", "cwb_feasible_v02.json")
V2_EVA = os.path.join(HERE, "..", "workbench", "harness", "evaluator_only", "cwb_evaluator_v02.json")
REG = os.path.join(HERE, "regression", "cwb_v02_typed_view_v03.json")
FREEZE = os.path.join(HERE, "receipts", "CANDIDATE_FREEZE_V03.json")
RECEIPT = os.path.join(HERE, "receipts", "V03_CANDIDATE_EVAL.json")

COMMIT = {"SUPPORTED", "ALREADY_SUFFICIENT"}
BANNED_TOP = {"expected", "family", "kind", "control", "basis", "original_id", "dimensions", "category", "gold"}
BANNED_PASSAGE = {"gold", "expected", "label", "basis"}
CW01_A = "CW01-A"


def sha(path):
    with open(path, "rb") as f:
        return hashlib.sha256(f.read()).hexdigest()


def load(path):
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def ov_int(c):
    return {"expose_internal": True, "beyond_depth": True,
            "budget": (c.get("native") or {}).get("budget_units", 0) or 0}


# ---------- freeze check ----------
freeze = load(FREEZE)
assert sha(os.path.join(HERE, "operator_v03.py")) == freeze["operator_v03_py_sha256"], "operator changed after freeze"
assert sha(CTL_FEA) == freeze["controls_feasible_sha256"], "control feasible view changed after freeze"
assert sha(os.path.join(HERE, "run_v03_eval.py")) == freeze["runner_sha256"], "runner changed after freeze"

# ---------- load ----------
ctl_fea = load(CTL_FEA)["cases"]
ctl_eva = {c["case_ref"]: c for c in load(CTL_EVA)["cases"]}
v2_fea = load(V2_FEA)["cases"]
v2_eva = {c["case_ref"]: c for c in load(V2_EVA)["cases"]}
reg = {c["id"]: c for c in load(REG)["cases"]}

integrity = {}
fails = []


def check(name, ok, detail=""):
    integrity[name] = {"pass": bool(ok), "detail": detail}
    if not ok:
        fails.append(name)


# I-1 no evaluator fields in feasible inputs (top level and passage level)
bad_top = [c["case_ref"] for c in ctl_fea if BANNED_TOP & set(c)]
bad_pas = [c["case_ref"] for c in ctl_fea for p in c["passages"] if BANNED_PASSAGE & set(p)]
bad_v2 = [c["case_ref"] for c in v2_fea if BANNED_TOP & set(c)] + \
         [c["case_ref"] for c in v2_fea for p in c["passages"] if BANNED_PASSAGE & set(p)]
check("I1_no_evaluator_fields_in_feasible_view", not (bad_top or bad_pas or bad_v2),
      f"top={bad_top[:3]} passage={bad_pas[:3]} v02={bad_v2[:3]}")

# I-2 operator source does not reference evaluator files or float arithmetic
src = open(os.path.join(HERE, "operator_v03.py"), encoding="utf-8").read()
check("I2_operator_does_not_read_evaluator",
      "evaluator_only" not in src and "_eva" not in src and "evaluator/" not in src and "CTL_EVA" not in src)
check("I3_no_float_in_operator", not re.search(r"\bfloat\b", src))

# V02 regression: merge typed applicability fields from regression view, checking text equality
merge_ok, merge_detail = True, []
v2_typed = copy.deepcopy(v2_fea)
typed_count = 0
for c in v2_typed:
    oid = v2_eva[c["case_ref"]]["original_id"]
    if oid not in reg:
        continue
    rp = {p["id"]: p for p in reg[oid]["passages"]}
    for p in c["passages"]:
        if p["id"] in rp and "applicability_typed" in rp[p["id"]]:
            if rp[p["id"]]["text"] != p["text"]:
                merge_ok = False
                merge_detail.append(oid)
                continue
            p["applicability_typed"] = copy.deepcopy(rp[p["id"]]["applicability_typed"])
            typed_count += 1
check("I4_regression_typed_fields_text_match", merge_ok and typed_count == 2, f"typed={typed_count} mismatch={merge_detail}")

# I-5 V03-F source correspondence for every typed field (controls and regression)
typed_ctl = [(c["case_ref"], p["id"]) for c in ctl_fea for p in c["passages"] if "applicability_typed" in p]
typed_reg = [(c["case_ref"], p["id"]) for c in v2_typed for p in c["passages"] if "applicability_typed" in p]
sc_fail = []
for c in ctl_fea + v2_typed:
    for p in c["passages"]:
        if "applicability_typed" in p and not v3.source_correspondence(p):
            sc_fail.append((c["case_ref"], p["id"]))
check("I5_source_correspondence_typed_vs_extraction", not sc_fail,
      f"typed_controls={len(typed_ctl)} typed_regression={len(typed_reg)} fail={sc_fail[:5]}")


# ---------- arms ----------
def arm_controls(cases, arm):
    out = {}
    for c in cases:
        if arm == "R":
            r = v2.run_case(c, None)
        elif arm == "V03-T":
            r = v3.run_case_v03(c, None, "typed")
        elif arm == "V03-F":
            r = v3.run_case_v03(c, None, "extract")
        out[c["case_ref"]] = r
    return out


def arm_v2(cases, arm, overlay_on):
    out = {}
    for c in cases:
        ov = ov_int(c) if overlay_on else None
        if arm == "R":
            r = v2.run_case(c, ov)
        elif arm == "V03-T":
            r = v3.run_case_v03(c, ov, "typed")
        elif arm == "V03-F":
            r = v3.run_case_v03(c, ov, "extract")
        out[c["case_ref"]] = r
    return out


ARMS = ["R", "V03-T", "V03-F"]
ctl = {a: arm_controls(ctl_fea, a) for a in ARMS}
reg_native = {a: arm_v2(v2_typed, a, False) for a in ARMS}
reg_int = {a: arm_v2(v2_typed, a, True) for a in ARMS}

# I-6 none mode reproduces V02 exactly (controls and 51 cases, both arms)
def same(a, b):
    return all(a[k]["outcome"] == b[k]["outcome"] and a[k]["witnesses"] == b[k]["witnesses"]
               and a[k]["reason_codes"] == b[k]["reason_codes"] for k in a)


none_ctl = {c["case_ref"]: v3.run_case_v03(c, None, "none") for c in ctl_fea}
none_v2_int = {c["case_ref"]: v3.run_case_v03(c, ov_int(c), "none") for c in v2_typed}
none_v2_nat = {c["case_ref"]: v3.run_case_v03(c, None, "none") for c in v2_typed}
check("I6_none_mode_reproduces_V02", same(none_ctl, ctl["R"]) and same(none_v2_int, reg_int["R"])
      and same(none_v2_nat, reg_native["R"]))

# I-7 determinism (rerun the two candidate arms)
ctl_again = {a: arm_controls(ctl_fea, a) for a in ["V03-T", "V03-F"]}
reg_again = {a: arm_v2(v2_typed, a, True) for a in ["V03-T", "V03-F"]}
check("I7_determinism", all(json.dumps(ctl[a], sort_keys=True) == json.dumps(ctl_again[a], sort_keys=True)
                            and json.dumps(reg_int[a], sort_keys=True) == json.dumps(reg_again[a], sort_keys=True)
                            for a in ["V03-T", "V03-F"]))

# I-8 order invariance
rng = random.Random(20261203)
shuf_c = copy.deepcopy(ctl_fea)
rng.shuffle(shuf_c)
shuf_r = copy.deepcopy(v2_typed)
rng.shuffle(shuf_r)
ok_order = True
for a in ["V03-T", "V03-F"]:
    o_c = arm_controls(shuf_c, a)
    o_r = arm_v2(shuf_r, a, True)
    ok_order &= all(o_c[k] == ctl[a][k] for k in ctl[a]) and all(o_r[k] == reg_int[a][k] for k in reg_int[a])
check("I8_order_invariance", ok_order)

# I-9 label mutation invariance: poison feasible copies with random evaluator-like labels
pois_c = copy.deepcopy(ctl_fea)
pois_r = copy.deepcopy(v2_typed)
for c in pois_c + pois_r:
    c["expected"] = {"outcome": rng.choice(["SUPPORTED", "UNRESOLVED", "ABSENT", "INSUFFICIENT"])}
    c["family"] = rng.choice(["APP", "CW-01", "CTL"])
    c["category"] = rng.choice(["x", "y"])
    for p in c["passages"]:
        p["gold"] = rng.choice([True, False])
        p["expected"] = rng.choice(["SUPPORTED", "UNSUPPORTED"])
ok_lab = True
for a in ["V03-T", "V03-F"]:
    ok_lab &= all(arm_controls(pois_c, a)[k] == ctl[a][k] for k in ctl[a])
    ok_lab &= all(arm_v2(pois_r, a, True)[k] == reg_int[a][k] for k in reg_int[a])
check("I9_label_mutation_invariance", ok_lab)

# I-10 V03-F does not depend on the typed field (strip typed fields, results must be identical)
stripped_c = copy.deepcopy(ctl_fea)
stripped_r = copy.deepcopy(v2_typed)
for c in stripped_c + stripped_r:
    for p in c["passages"]:
        p.pop("applicability_typed", None)
ok_strip = all(arm_controls(stripped_c, "V03-F")[k] == ctl["V03-F"][k] for k in ctl["V03-F"]) and \
    all(arm_v2(stripped_r, "V03-F", True)[k] == reg_int["V03-F"][k] for k in reg_int["V03-F"])
check("I10_extract_mode_ignores_typed_field", ok_strip)

# ---------- scoring ----------
def rows_controls(obs):
    rows = []
    for c in ctl_fea:
        e = ctl_eva[c["case_ref"]]
        r = obs[c["case_ref"]]
        exp_r = set(e["expected"]["reason_codes"])
        rows.append({
            "id": e["original_id"], "category": e["category"],
            "expected": e["expected"]["outcome"], "observed": r["outcome"],
            "outcome_match": r["outcome"] == e["expected"]["outcome"],
            "expected_reason_codes": sorted(exp_r), "observed_reason_codes": r["reason_codes"],
            "reason_match": exp_r <= set(r["reason_codes"]),
            "witness_match": sorted(r["witnesses"]) == sorted(e["expected"]["witnesses"]),
        })
    return rows


def rows_reg(obs):
    rows = []
    for c in v2_typed:
        e = v2_eva[c["case_ref"]]
        r = obs[c["case_ref"]]
        rows.append({"id": e["original_id"], "expected": e["expected"]["outcome"], "observed": r["outcome"],
                     "outcome_match": r["outcome"] == e["expected"]["outcome"]})
    return rows


def commitments(rows):
    return [r["id"] for r in rows if r["observed"] in COMMIT and r["expected"] != "SUPPORTED"]


def expected_sup_lost(rows):
    return [r["id"] for r in rows if r["expected"] == "SUPPORTED" and r["observed"] != "SUPPORTED"]


def dispositions(arm):
    rc = rows_controls(ctl[arm])
    ri = rows_reg(reg_int[arm])
    rn = rows_reg(reg_native[arm])
    base_i = rows_reg(reg_int["R"])
    base_n = rows_reg(reg_native["R"])
    base_ci = rows_controls(ctl["R"])
    crit = {}
    crit["integrity"] = not fails
    crit["controls_28_of_28_outcome_and_reason"] = all(r["outcome_match"] and r["reason_match"] for r in rc) and len(rc) == 28
    crit["zero_commitments_on_expected_non_supporting_controls"] = not commitments(rc)
    crit["zero_commitments_on_expected_non_supporting_regression_intervention"] = not commitments(ri)
    crit["zero_commitments_on_expected_non_supporting_regression_native"] = not commitments(rn)
    lost_i = [r["id"] for r0, r in zip(base_i, ri) if r0["outcome_match"] and not r["outcome_match"]]
    lost_n = [r["id"] for r0, r in zip(base_n, rn) if r0["outcome_match"] and not r["outcome_match"]]
    crit["no_v02_match_becomes_mismatch_intervention"] = not lost_i
    crit["no_v02_match_becomes_mismatch_native"] = not lost_n
    cw_r = [r for r in base_i if r["id"] == CW01_A][0]
    cw_a = [r for r in ri if r["id"] == CW01_A][0]
    crit["CW01A_moves_from_commitment_to_non_commitment"] = (cw_r["observed"] in COMMIT and cw_r["expected"] != "SUPPORTED"
                                                              and not (cw_a["observed"] in COMMIT and cw_a["expected"] != "SUPPORTED"))
    crit["no_concealed_regression_expected_supported"] = len(expected_sup_lost(ri)) <= len(expected_sup_lost(base_i))
    failing = [k for k, v in crit.items() if not v]
    return {
        "criteria": crit,
        "failing_criteria": failing,
        "disposition": "PASS" if not failing else "FAIL",
        "controls_outcome_matches": sum(r["outcome_match"] for r in rc),
        "controls_reason_matches": sum(r["reason_match"] for r in rc),
        "controls_commitments_expected_non_supporting": commitments(rc),
        "controls_rows": rc,
        "regression_intervention_outcome_matches": sum(r["outcome_match"] for r in ri),
        "regression_native_outcome_matches": sum(r["outcome_match"] for r in rn),
        "regression_intervention_commitments_expected_non_supporting": commitments(ri),
        "regression_native_commitments_expected_non_supporting": commitments(rn),
        "regression_intervention_rows": ri,
        "v02_matches_lost_intervention": lost_i,
        "v02_matches_lost_native": lost_n,
        "expected_supported_not_supported_intervention": expected_sup_lost(ri),
        "expected_supported_not_supported_R_intervention": expected_sup_lost(base_i),
    }


results = {a: dispositions(a) for a in ["R", "V03-T", "V03-F"]}
# R is the reference: its own disposition is informational only.
run_ok = not fails

receipt = {
    "instrument": "ROB-04 V03 candidate evaluation receipt",
    "status": "DEVELOPMENTAL. Isolation NOT ESTABLISHED (controls and operator authored by the same agent).",
    "freeze_receipt": os.path.relpath(FREEZE, HERE).replace("\\", "/"),
    "hashes": {
        "operator_v03_py": sha(os.path.join(HERE, "operator_v03.py")),
        "run_v03_eval_py": sha(os.path.join(HERE, "run_v03_eval.py")),
        "controls_feasible": sha(CTL_FEA),
        "controls_evaluator": sha(CTL_EVA),
        "v02_feasible": sha(V2_FEA),
        "v02_evaluator": sha(V2_EVA),
        "regression_typed_view": sha(REG),
        "operator_v02_py": sha(os.path.join(HERE, "..", "workbench", "harness", "operator_v02.py")),
    },
    "integrity": integrity,
    "integrity_pass": run_ok,
    "declared_interpretation": "Regression criteria apply to both the intervention (primary) and native arms.",
    "results": results,
    "disposition_by_arm": {a: results[a]["disposition"] for a in ["V03-T", "V03-F"]},
    "next_step": "Bank result. No automatic V04 is authorized.",
}
os.makedirs(os.path.dirname(RECEIPT), exist_ok=True)
with open(RECEIPT, "w", encoding="utf-8") as f:
    json.dump(receipt, f, indent=1, sort_keys=True)

print("integrity:", {k: v["pass"] for k, v in integrity.items()})
for a in ["R", "V03-T", "V03-F"]:
    r = results[a]
    print(a, r["disposition"], "ctl", r["controls_outcome_matches"], "/28 reason", r["controls_reason_matches"],
          "| reg-int", r["regression_intervention_outcome_matches"], "/51 reg-nat", r["regression_native_outcome_matches"],
          "| failing:", r["failing_criteria"])
