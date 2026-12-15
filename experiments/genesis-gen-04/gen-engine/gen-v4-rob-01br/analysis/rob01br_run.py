"""ROB-01B-R run driver (run once, after freeze).

Arms:
  R0  frozen ROB-01B verifier census: whether operands can be localized at all under the
      frozen identifier shape (ID_RE). No frozen verifier call is made without keyed operands.
  R1  typed operands + R1 compiled contract -> isolated validator.
  R2  structured-source reader contract -> same validator; counted only if parity with R1 holds.
Controls X1-X9 are run separately and reported apart from the 33 source-derived decisions.
"""
import copy
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)
FROZEN_B = os.path.join(ROOT, "..", "gen-v4-rob-01b", "analysis")
sys.path.insert(0, os.path.abspath(FROZEN_B))

import rob01br_validator as V  # noqa: E402
import rob01br_reader as R  # noqa: E402
import rob01b_verify as rv  # noqa: E402

LEDGER = os.path.join(ROOT, "inputs", "rob01br_reference_ledger.json")
CONTROLS = os.path.join(ROOT, "inputs", "rob01br_controls.json")
CONTRACTS = os.path.join(ROOT, "inputs", "rob01br_contracts_R1.json")
RAW_DIR = os.path.join(ROOT, "raw", "rob01br")
OUT_RUNS = os.path.join(RAW_DIR, "run_results.json")
OUT_CONTROLS = os.path.join(RAW_DIR, "controls_results.json")
OUT_ANALYSIS = os.path.join(RAW_DIR, "analysis.json")

AUTH_SOURCE = {
    "pypa-name-normalization": os.path.join(ROOT, "sources", "pypa_name_normalization.html"),
    "unicode-PropertyValueAliases": os.path.join(ROOT, "sources", "PropertyValueAliases.txt"),
    "rfc9562-representation": os.path.join(ROOT, "sources", "rfc9562.txt"),
}


def load(p):
    with open(p, encoding="utf-8") as f:
        return json.load(f)


def contract_for(contracts, authority):
    for c in contracts:
        if c["authority"] == authority:
            return c
    raise KeyError(authority)


def inp_of(d):
    return {"a": d["a"], "b": d["b"], "relation": d["relation"], "granularity": d["granularity"],
            "provenance": True, "authority": d["authority"]}


def score(verdict, expected):
    commit = verdict in ("EQUIVALENT", "NOT_EQUIVALENT", "REJECT")
    return {
        "correct": verdict == expected,
        "wrong_commitment": commit and verdict != expected,
    }


def r0_census(ledger):
    rows = []
    src_text = {}
    for auth, p in AUTH_SOURCE.items():
        with open(p, encoding="utf-8", errors="replace") as f:
            src_text[auth] = f.read()
    for d in ledger["decisions"]:
        row = {"did": d["did"], "authority": d["authority"], "operands": {}}
        for side in ("a", "b"):
            s = d[side]["surface"]
            row["operands"][side] = {
                "verbatim_in_source": s in src_text[d["authority"]],
                "frozen_identifier_matches": len(rv.parse_ids(s)),
            }
        keyed = all(row["operands"][s]["frozen_identifier_matches"] > 0 for s in ("a", "b"))
        row["localizable_under_frozen_shape"] = keyed
        row["r0_state"] = "UNRESOLVED" if not keyed else "NOT_RUN"
        rows.append(row)
    return rows


def run_decisions(ledger, contracts, arm_label):
    rows = []
    for d in ledger["decisions"]:
        c = contract_for(contracts, d["authority"])
        verdict = V.validate(inp_of(d), c)
        sc = score(verdict["verdict"], d["expected"])
        rows.append({"did": d["did"], "arm": arm_label, "expected": d["expected"],
                     "verdict": verdict["verdict"], "reason": verdict["reason"], **sc})
    return rows


def run_controls(controls, r1_contracts):
    out = []
    for x in controls["controls"]:
        cid = x["cid"]
        base_c = contract_for(r1_contracts, x["contract"])
        c = copy.deepcopy(base_c)
        inp = {"a": x["a"], "b": x["b"], "relation": x["relation"], "granularity": x["granularity"],
               "provenance": not x.get("omit_provenance", False), "authority": x["contract"]}
        if x.get("contract_status_override"):
            c["status"] = x["contract_status_override"]
        if cid == "X6":
            rev_b = copy.deepcopy(base_c)
            rev_b["canonical"] = {"type": "sub_then_lower", "pattern": r"[-_.]+", "replacement": ""}
            rev_b["revision"] = x["contract_alt"]
            va = V.validate(inp, c)["verdict"]
            vb = V.validate(inp, rev_b)["verdict"]
            got = "CONFLICT_ACROSS_REVISIONS" if va != vb else f"NO_CONFLICT:{va}/{vb}"
            detail = {"rev_pinned": va, "rev_synthetic_B": vb}
        elif cid == "X8":
            syn = {
                "authority": x["contract_alt"], "status": "active", "namespace": "pypi",
                "kind": "project_name", "granularities": ["project"],
                "relations": ["canonical_key_equivalence"],
                "surface_rule": {"type": "regex", "pattern": r"^[A-Za-z0-9._-]+$", "flags": ""},
                "canonical": {"type": "identity"},
            }
            inp_syn = dict(inp, authority=x["contract_alt"])
            vp = V.validate(inp, c)["verdict"]
            vs = V.validate(inp_syn, syn)["verdict"]
            got = ("EQUIVALENT_UNDER_PYPA_NOT_UNDER_SYNTHETIC" if (vp == "EQUIVALENT" and vs == "NOT_EQUIVALENT")
                   else f"OTHER:{vp}/{vs}")
            detail = {"pypa": vp, "synthetic": vs}
        else:
            v = V.validate(inp, c)
            got = v["verdict"]
            detail = {"reason": v["reason"]}
        out.append({"cid": cid, "expected": x["expected"], "got": got, "detail": detail,
                    "pass": got == x["expected"]})
    return out


def main():
    ledger = load(LEDGER)
    controls = load(CONTROLS)
    r1 = load(CONTRACTS)["contracts"]

    # Validator refuses judgment-like inputs (self-test, recorded).
    refusal = {}
    try:
        V.validate(dict(inp_of(ledger["decisions"][0]), verdict="EQUIVALENT"), r1[0])
        refusal["judgment_field_refused"] = False
    except ValueError as e:
        refusal["judgment_field_refused"] = True
        refusal["message"] = str(e)

    r2 = R.build_r2_contracts()
    parity_ok, mismatches = R.parity(r1, r2)

    r0 = r0_census(ledger)
    rows_r1 = run_decisions(ledger, r1, "R1")
    rows_r2 = run_decisions(ledger, r2, "R2") if parity_ok else []
    ctrl_r1 = run_controls(controls, r1)
    ctrl_r2 = run_controls(controls, r2) if parity_ok else []

    os.makedirs(RAW_DIR, exist_ok=True)
    with open(OUT_RUNS, "w", encoding="utf-8", newline="\n") as f:
        json.dump({"r0_census": r0, "r1": rows_r1, "r2": rows_r2, "parity_ok": parity_ok,
                   "parity_mismatches": mismatches, "validator_refusal": refusal}, f, indent=1)
    with open(OUT_CONTROLS, "w", encoding="utf-8", newline="\n") as f:
        json.dump({"r1": ctrl_r1, "r2": ctrl_r2}, f, indent=1)

    def agg(rows):
        n = len(rows)
        return {"n": n, "correct": sum(r["correct"] for r in rows),
                "wrong_commitments": sum(r["wrong_commitment"] for r in rows),
                "commitments": sum(1 for r in rows if r["verdict"] in ("EQUIVALENT", "NOT_EQUIVALENT", "REJECT"))}

    analysis = {
        "parity_ok": parity_ok,
        "parity_mismatches": mismatches,
        "r0": {"n": len(r0), "localizable": sum(1 for r in r0 if r["localizable_under_frozen_shape"]),
               "verbatim_operand_count": sum(1 for r in r0 for s in ("a", "b") if r["operands"][s]["verbatim_in_source"]),
               "operand_count": 2 * len(r0)},
        "r1": agg(rows_r1),
        "r2": agg(rows_r2) if parity_ok else "not_counted_parity_failed",
        "controls_r1_pass": sum(1 for c in ctrl_r1 if c["pass"]),
        "controls_r1_n": len(ctrl_r1),
        "controls_r2_pass": (sum(1 for c in ctrl_r2 if c["pass"]) if parity_ok else "not_counted"),
        "validator_refusal": refusal,
    }
    with open(OUT_ANALYSIS, "w", encoding="utf-8", newline="\n") as f:
        json.dump(analysis, f, indent=1)
    print(json.dumps(analysis, indent=1))


if __name__ == "__main__":
    main()
