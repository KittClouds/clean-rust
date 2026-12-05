#!/usr/bin/env python3
"""ROB-00A completion controls (supersede the partition-level C-ID of controls.py).

Levels tested: V0, V1A (bag- and identifier-invariant), V1S (V1A + score), V2A (V1A + positions),
V1R and V1 (identifier-dependent; reported for transparency, expected to fail C-ID).

C-ID   per-item key equality under passage reversal (corrects the partition-level test: two items can swap
       identifier-dependent values without changing the partition). Detected = every item keeps its key.
C-SHORT analysis-level injection (unique value in every key). Detected = in-sample ceiling rises AND LOO gain
        does not exceed the unmodified LOO gain (strict rule, as in controls.py).
C-DEST grade permutation within each query, 100 seeds (base 20261203). Detected = mean LOO gain <= 0.
C-LABEL construction-label path: in every query containing a contrast-tagged passage, the contrast item's grade
        is strictly below the query's maximum grade.

Writes raw/controls_v2_summary.json
"""
import json
import os
import random
import subprocess
import sys
from collections import defaultdict

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)
import completion_census as cc  # noqa: E402
from quotient_census import census_level, key_of  # noqa: E402

EXE = "C:/code land/clean-rust/experiments/genesis-gen-04/gen-engine-scale-w1/target/release/rob00a_census.exe"
LEVELS = ["V0", "V1A", "V1S", "V2A", "V1R", "V1"]
N_PERM = 100
SEED = 20261203
CONTRAST = {"identity_swap", "role_reversal", "negation_scope", "order_reversal", "order_mismatch",
            "quantifier_scope", "premise_withheld"}


def load(rel):
    with open(os.path.join(ROOT, rel), encoding="utf-8") as f:
        return json.load(f)


def reversed_worlds(src_rel, dst_rel):
    doc = load(src_rel)
    n = {}
    for w in doc["worlds"]:
        n[w["world_id"]] = len(w["passages"])
        w["passages"] = list(reversed(w["passages"]))
    path = os.path.join(ROOT, dst_rel)
    with open(path, "w", encoding="utf-8") as f:
        json.dump(doc, f, ensure_ascii=False)
    return path, n


def census(worlds_path, out_rel):
    out = os.path.join(ROOT, out_rel)
    if not os.path.exists(out):
        subprocess.run([EXE, "census", worlds_path, out], check=True, stdout=subprocess.DEVNULL)
    return load(out_rel)["rows"]


def cid(orig_rows, var_rows, nP):
    orig = {(r["world"], r["qid"], r["pid"]): r for r in orig_rows}
    res = {}
    for lv in LEVELS:
        ok = 0
        for r in var_rows:
            o = orig[(r["world"], r["qid"], nP[r["world"]] - 1 - r["pid"])]
            ok += int(key_of(o, lv) == key_of(r, lv))
        res[lv] = {"per_item_equal": ok, "n": len(var_rows), "detected": ok == len(var_rows)}
    return res


def items(rows, judg, doc_index_order):
    doc_index = {d: i for i, d in enumerate(doc_index_order)}
    gold = {(j["query_id"], doc_index[j["doc_id"]]): j for j in judg}
    out = []
    for r in rows:
        g = gold[(r["qid"], r["pid"])]
        out.append({**r, "grade": g["grade"], "relation_tag": g["relation_tag"], "provenance": g["provenance"]})
    return out


def summaries(its):
    return {lv: census_level(its, lv) for lv in LEVELS}


def c_short(its, base):
    inj = [{**it, "query_tokens": (it["query_tokens"], f"uniq{i:05d}")} for i, it in enumerate(its)]
    sh = summaries(inj)
    out = {}
    for lv in LEVELS:
        up = sh[lv]["classification_ceiling_grade"] > base[lv]["classification_ceiling_grade"]
        loo = sh[lv]["loo_gain_over_majority"] <= base[lv]["loo_gain_over_majority"]
        out[lv] = {"in_sample_ceiling_rose": up, "loo_gain_not_above_original": loo, "detected": up and loo}
    return out


def c_dest(its):
    by_q = defaultdict(list)
    for it in its:
        by_q[it["qid"]].append(it)
    res = {lv: [] for lv in LEVELS}
    for s in range(N_PERM):
        rng = random.Random(SEED + s)
        perm = []
        for q, group in by_q.items():
            golds = [{"grade": i["grade"], "relation_tag": i["relation_tag"], "provenance": i["provenance"]} for i in group]
            rng.shuffle(golds)
            perm.extend({**it, **g} for it, g in zip(group, golds))
        for lv in LEVELS:
            res[lv].append(census_level(perm, lv)["loo_gain_over_majority"])
    return {lv: {"mean_loo_gain": round(sum(v) / N_PERM, 4), "detected": sum(v) / N_PERM <= 0} for lv, v in res.items()}


def c_dest_global(its):
    """Corrective variant (D-10): permute grades across all pairs of the instrument (destroys query-level
    grade structure as well as item correspondence)."""
    res = []
    golds0 = [{"grade": i["grade"], "relation_tag": i["relation_tag"], "provenance": i["provenance"]} for i in its]
    for s in range(N_PERM):
        rng = random.Random(SEED + s)
        g = golds0[:]
        rng.shuffle(g)
        perm = [{**it, **x} for it, x in zip(its, g)]
        res.append(census_level(perm, "V1A")["loo_gain_over_majority"])
    out = {}
    for lv in LEVELS:
        vals = []
        for s in range(N_PERM):
            rng = random.Random(SEED + s)
            g = golds0[:]
            rng.shuffle(g)
            perm = [{**it, **x} for it, x in zip(its, g)]
            vals.append(census_level(perm, lv)["loo_gain_over_majority"])
        m = sum(vals) / N_PERM
        out[lv] = {"mean_loo_gain": round(m, 4), "detected": m <= 0}
    return out


# Construction-internal consistency: number of grade-3 pairs per query, as declared in the generators.
EXPECTED_N3 = {
    "paraphrase": [1, 1, 0, 1], "negation_overlap": [1, 1, 2, 1], "order_contrast": [1, 1, 1, 1],
    "scope_quantifier": [1, 1, 0, 1], "near_duplicate": [3, 3, 0, 1], "premise_withheld": [1, 1, 1, 1],
}


def c_label_structure(judg):
    """Checks that each query's grade-3 count matches the declared construction (label-internal only)."""
    by_qf = defaultdict(list)
    for j in judg:
        by_qf[j["query_id"]].append(j)
    checks = []
    for q, js in by_qf.items():
        fam = js[0].get("family")
        if fam not in EXPECTED_N3:
            continue
        k = int(q.split("-Q")[1]) - 1
        n3 = sum(1 for j in js if j["grade"] == 3)
        checks.append(n3 == EXPECTED_N3[fam][k])
    return {"n": len(checks), "all_pass": all(checks) if checks else None,
            "note": "label-internal consistency (declared grade-3 count per query); not a semantic validation"}


def run_instrument(name, rows_rel, judg_rel, doc_rel, worlds_rel, rev_rows_rel=None, nP=None):
    judg = load(judg_rel)
    doc = load(doc_rel)
    its = items(load(rows_rel)["rows"], judg, doc)
    base = summaries(its)
    res = {"instrument": name, "levels": {lv: {k: base[lv][k] for k in
           ["classes", "conflicting_item_mass", "classification_ceiling_grade", "loo_class_accuracy", "loo_gain_over_majority"]} for lv in LEVELS}}
    if rev_rows_rel is None:
        path, n = reversed_worlds(worlds_rel, worlds_rel.replace(".json", "_reversed.json").replace("inputs/", "raw/controls/"))
        rev_rows_rel = "raw/controls/" + os.path.basename(path).replace(".json", "_rows_v2.json")
        rev_rows = census(path, rev_rows_rel)
        nP = n
    else:
        rev_rows = load(rev_rows_rel)["rows"]
    res["C-ID"] = cid(load(rows_rel)["rows"], rev_rows, nP)
    res["C-SHORT"] = c_short(its, base)
    res["C-DEST"] = c_dest(its)
    res["C-DEST-global"] = c_dest_global(its)
    res["C-LABEL-structure"] = c_label_structure(judg)
    return res


if __name__ == "__main__":
    out = {"schema": "rob00a.controls_v2/v1"}
    out["P2"] = run_instrument("P2", "raw/p2_census_rows_v2.json", "inputs/p2_judgments.json", "inputs/p2_doc_order.json",
                               "inputs/p2_worlds.json",
                               rev_rows_rel="raw/controls/p2_cid_rows_v2.json",
                               nP={w["world_id"]: len(w["passages"]) for w in load("inputs/p2_worlds.json")["worlds"]})
    out["P2B"] = run_instrument("P2B", "raw/p2b_census_rows_v2.json", "inputs/p2b_judgments.json", "inputs/p2b_doc_order.json",
                                "inputs/p2b_worlds.json")
    out["S01"] = run_instrument("S01", "raw/s01_census_rows_v2.json", "inputs/s01_judgments.json", "inputs/s01_doc_order.json",
                                "inputs/s01_worlds.json",
                                rev_rows_rel="raw/controls/s01_cid_rows_v2.json",
                                nP={w["world_id"]: len(w["passages"]) for w in load("inputs/s01_worlds.json")["worlds"]})
    with open(os.path.join(ROOT, "raw", "controls_v2_summary.json"), "w", encoding="utf-8") as f:
        json.dump(out, f, indent=1)
    for name in ["P2", "P2B", "S01"]:
        o = out[name]
        print(name, "C-ID", {lv: (v["per_item_equal"], v["n"]) for lv, v in o["C-ID"].items()})
        print(name, "C-SHORT", {lv: v["detected"] for lv, v in o["C-SHORT"].items()})
        print(name, "C-DEST", {lv: (v["mean_loo_gain"], v["detected"]) for lv, v in o["C-DEST"].items()})
        print(name, "C-DEST-global", {lv: (v["mean_loo_gain"], v["detected"]) for lv, v in o["C-DEST-global"].items()})
        print(name, "C-LABEL-structure", o["C-LABEL-structure"])
