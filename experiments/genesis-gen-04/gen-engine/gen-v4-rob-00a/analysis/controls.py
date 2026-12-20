#!/usr/bin/env python3
"""ROB-00A defect controls (frozen in MEASUREMENT_DEFINITIONS_V01.md §7).

Stages (argument): p2 | s01 | all.  Variant census rows are cached under raw/controls/ and
regenerated only if missing.

C-ID    passage order reversed (identifier substitution); class partition must be identical.
C-SHORT unique non-semantic token appended to every passage; in-sample ceiling must rise AND
        LOO gain must not exceed the unmodified LOO gain.
C-DEST  gold grades permuted within each query (100 seeds, seed base 20261203); mean LOO gain must be <= 0.
C-ROLE / C-NEG / C-CONJ / C-NS  construction-label checks on P2 (label path only).
C-PREM  not implementable (no V5 oracle); reported uncalibrated.
"""
import copy
import json
import os
import random
import subprocess
import sys
from collections import defaultdict

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)
from quotient_census import census_level, key_of  # noqa: E402

EXE = "C:/code land/clean-rust/experiments/genesis-gen-04/gen-engine-scale-w1/target/release/rob00a_census.exe"
LEVELS = ["V0", "V1", "V4"]  # V4 = V1 + source_type, as realised (see MEASUREMENT_DEFINITIONS_V01 §2)
SEED = 20261203
N_PERM = 100
CTRL_DIR = os.path.join(ROOT, "raw", "controls")
os.makedirs(CTRL_DIR, exist_ok=True)


def load(path):
    with open(os.path.join(ROOT, path), encoding="utf-8") as f:
        return json.load(f)


def save(obj, path):
    with open(path, "w", encoding="utf-8") as f:
        json.dump(obj, f, ensure_ascii=False, indent=1)


def run_census(worlds_path, rows_path):
    if os.path.exists(rows_path):
        return load(os.path.relpath(rows_path, ROOT))["rows"]
    subprocess.run([EXE, "census", worlds_path, rows_path], check=True, stdout=subprocess.DEVNULL)
    return load(os.path.relpath(rows_path, ROOT))["rows"]


def gold_index(judg, doc_order):
    doc_index = {d: i for i, d in enumerate(doc_order)}
    return {(j["query_id"], doc_index[j["doc_id"]]): j for j in judg}


def items_from(rows, gold, to_orig=None):
    out = []
    for r in rows:
        qid, pid = (r["qid"], r["pid"]) if to_orig is None else to_orig(r)
        g = gold[(qid, pid)]
        out.append({**r, "qid": qid, "pid": pid, "grade": g["grade"], "relation_tag": g["relation_tag"],
                    "provenance": g["provenance"]})
    return out


def partition(items, level):
    groups = defaultdict(set)
    for it in items:
        groups[key_of(it, level)].add((it["qid"], it["pid"]))
    return frozenset(frozenset(g) for g in groups.values())


def summarise(items):
    return {lv: {k: census_level(items, lv)[k] for k in
                 ["classes", "conflicting_item_mass", "classification_ceiling_grade",
                  "loo_class_accuracy", "loo_gain_over_majority", "ceiling_gain_over_majority",
                  "majority_baseline_grade"]} for lv in LEVELS}


def stage_p2(out):
    worlds_doc = load("inputs/p2_worlds.json")
    judg = load("inputs/p2_judgments.json")
    doc_order = load("inputs/p2_doc_order.json")
    gold = gold_index(judg, doc_order)
    orig_rows = load("raw/p2_census_rows.json")["rows"]
    res = {"instrument": "P2"}

    # Original items
    base_items = items_from(orig_rows, gold)
    base = summarise(base_items)

    # C-ID: reversed passage order inside every world
    rev = copy.deepcopy(worlds_doc)
    n_by_world = {}
    for w in rev["worlds"]:
        n_by_world[w["world_id"]] = len(w["passages"])
        w["passages"] = list(reversed(w["passages"]))
    rev_path = os.path.join(CTRL_DIR, "p2_cid_reversed_worlds.json")
    save(rev, rev_path)
    rev_rows = run_census(rev_path, os.path.join(CTRL_DIR, "p2_cid_rows.json"))
    rev_items = items_from(rev_rows, gold, to_orig=lambda r: (r["qid"], n_by_world[r["world"]] - 1 - r["pid"]))
    cid = {}
    for lv in LEVELS:
        same = partition(base_items, lv) == partition(rev_items, lv)
        cid[lv] = {"partition_identical": same}
    res["C-ID"] = cid

    # C-SHORT: unique token appended to every passage
    short = copy.deepcopy(worlds_doc)
    counter = 0
    for w in short["worlds"]:
        for p in w["passages"]:
            p["text"] = p["text"] + f" zqtok{counter:04d}"
            counter += 1
    short_path = os.path.join(CTRL_DIR, "p2_cshort_worlds.json")
    save(short, short_path)
    short_rows = run_census(short_path, os.path.join(CTRL_DIR, "p2_cshort_rows.json"))
    short_items = items_from(short_rows, gold)
    sh = summarise(short_items)
    cshort = {}
    for lv in LEVELS:
        ceil_up = sh[lv]["classification_ceiling_grade"] > base[lv]["classification_ceiling_grade"]
        loo_ok = sh[lv]["loo_gain_over_majority"] <= base[lv]["loo_gain_over_majority"]
        cshort[lv] = {"in_sample_ceiling_rose": ceil_up, "loo_gain_not_above_original": loo_ok,
                      "detected": ceil_up and loo_ok}
    res["C-SHORT"] = cshort
    res["C-SHORT_engine_inert"] = {"note": "engine observations unchanged by appended unique token; control perturbation inert at engine level",
                                   "identical_to_unmodified": sh == base}
    # Analysis-level injection: every item gets a unique value in a field present in every key.
    inj = []
    for i, it in enumerate(base_items):
        inj.append({**it, "query_tokens": (it["query_tokens"], f"uniq{i:05d}")})
    injected = summarise(inj)
    res["C-SHORT_injected"] = {lv: {"in_sample_ceiling_rose": injected[lv]["classification_ceiling_grade"] > base[lv]["classification_ceiling_grade"],
                                    "loo_gain_not_above_original": injected[lv]["loo_gain_over_majority"] <= base[lv]["loo_gain_over_majority"],
                                    "in_sample_ceiling": injected[lv]["classification_ceiling_grade"],
                                    "loo_gain": injected[lv]["loo_gain_over_majority"]} for lv in LEVELS}
    for lv in LEVELS:
        r = res["C-SHORT_injected"][lv]
        r["detected"] = r["in_sample_ceiling_rose"] and r["loo_gain_not_above_original"]

    # C-DEST: permute grades within each query
    dest = {lv: [] for lv in LEVELS}
    for s in range(N_PERM):
        rng = random.Random(SEED + s)
        perm_items = []
        by_q = defaultdict(list)
        for it in base_items:
            by_q[it["qid"]].append(it)
        for q, its in by_q.items():
            golds = [{"grade": i["grade"], "relation_tag": i["relation_tag"], "provenance": i["provenance"]} for i in its]
            rng.shuffle(golds)
            for it, g in zip(its, golds):
                perm_items.append({**it, **g})
        for lv in LEVELS:
            dest[lv].append(census_level(perm_items, lv)["loo_gain_over_majority"])
    cdest = {}
    for lv in LEVELS:
        mean = sum(dest[lv]) / len(dest[lv])
        cdest[lv] = {"mean_loo_gain_over_100_permutations": round(mean, 4),
                     "max_loo_gain": round(max(dest[lv]), 4), "detected": mean <= 0}
    res["C-DEST"] = cdest

    # Label-path checks (construction labels only)
    checks = {"C-ROLE": [], "C-NEG": [], "C-NS": [], "C-CONJ": []}
    by_pair = defaultdict(dict)
    for j in judg:
        by_pair[j["query_id"]][j["doc_id"]] = j
    for qid, d in by_pair.items():
        p0, p1 = d["P0"], d["P1"]
        if "role_reversal" in (p0["relation_tag"], p1["relation_tag"]):
            checks["C-ROLE"].append(p0["grade"] != p1["grade"])
        if p1["relation_tag"] == "negation_scope" or p0["relation_tag"] == "negation_scope":
            checks["C-NEG"].append(p0["grade"] != p1["grade"])
        if "identity_swap" in (p0["relation_tag"], p1["relation_tag"]):
            checks["C-NS"].append(p0["grade"] != p1["grade"])
        if p1["relation_tag"] == "cross_entity_conjunction":
            checks["C-CONJ"].append(p1["grade"] < 3)
    res["label_checks"] = {k: {"n": len(v), "all_pass": all(v) if v else None} for k, v in checks.items()}
    res["C-PREM"] = {"detected": None, "status": "uncalibrated: no V5 source-sufficiency oracle exists"}
    res["unmodified_summary"] = base
    res["unique_token_summary"] = sh
    return res


def stage_s01(out):
    worlds_doc = load("inputs/s01_worlds.json")
    judg = load("inputs/s01_judgments.json")
    doc_order = load("inputs/s01_doc_order.json")
    gold = gold_index(judg, doc_order)
    orig_rows = load("raw/s01_census_rows.json")["rows"]
    res = {"instrument": "S01"}
    base_items = items_from(orig_rows, gold)
    base = summarise(base_items)

    rev = copy.deepcopy(worlds_doc)
    n_by_world = {}
    for w in rev["worlds"]:
        n_by_world[w["world_id"]] = len(w["passages"])
        w["passages"] = list(reversed(w["passages"]))
    rev_path = os.path.join(CTRL_DIR, "s01_cid_reversed_worlds.json")
    save(rev, rev_path)
    rev_rows = run_census(rev_path, os.path.join(CTRL_DIR, "s01_cid_rows.json"))
    rev_items = items_from(rev_rows, gold, to_orig=lambda r: (r["qid"], n_by_world[r["world"]] - 1 - r["pid"]))
    res["C-ID"] = {lv: {"partition_identical": partition(base_items, lv) == partition(rev_items, lv)} for lv in LEVELS}

    short = copy.deepcopy(worlds_doc)
    counter = 0
    for w in short["worlds"]:
        for p in w["passages"]:
            p["text"] = p["text"] + f" zqtok{counter:04d}"
            counter += 1
    short_path = os.path.join(CTRL_DIR, "s01_cshort_worlds.json")
    save(short, short_path)
    short_rows = run_census(short_path, os.path.join(CTRL_DIR, "s01_cshort_rows.json"))
    sh = summarise(items_from(short_rows, gold))
    res["C-SHORT"] = {lv: {"in_sample_ceiling_rose": sh[lv]["classification_ceiling_grade"] > base[lv]["classification_ceiling_grade"],
                           "loo_gain_not_above_original": sh[lv]["loo_gain_over_majority"] <= base[lv]["loo_gain_over_majority"]}
                      for lv in LEVELS}
    for lv in LEVELS:
        res["C-SHORT"][lv]["detected"] = res["C-SHORT"][lv]["in_sample_ceiling_rose"] and res["C-SHORT"][lv]["loo_gain_not_above_original"]

    dest = {lv: [] for lv in LEVELS}
    for s in range(N_PERM):
        rng = random.Random(SEED + s)
        perm_items = []
        by_q = defaultdict(list)
        for it in base_items:
            by_q[it["qid"]].append(it)
        for q, its in by_q.items():
            golds = [{"grade": i["grade"], "relation_tag": i["relation_tag"], "provenance": i["provenance"]} for i in its]
            rng.shuffle(golds)
            for it, g in zip(its, golds):
                perm_items.append({**it, **g})
        for lv in LEVELS:
            dest[lv].append(census_level(perm_items, lv)["loo_gain_over_majority"])
    inj = [{**it, "query_tokens": (it["query_tokens"], f"uniq{i:05d}")} for i, it in enumerate(base_items)]
    injected = summarise(inj)
    res["C-SHORT_injected"] = {lv: {"in_sample_ceiling_rose": injected[lv]["classification_ceiling_grade"] > base[lv]["classification_ceiling_grade"],
                                    "loo_gain_not_above_original": injected[lv]["loo_gain_over_majority"] <= base[lv]["loo_gain_over_majority"],
                                    "in_sample_ceiling": injected[lv]["classification_ceiling_grade"],
                                    "loo_gain": injected[lv]["loo_gain_over_majority"]} for lv in LEVELS}
    for lv in LEVELS:
        r = res["C-SHORT_injected"][lv]
        r["detected"] = r["in_sample_ceiling_rose"] and r["loo_gain_not_above_original"]
    res["C-DEST"] = {lv: {"mean_loo_gain_over_100_permutations": round(sum(dest[lv]) / N_PERM, 4),
                          "detected": sum(dest[lv]) / N_PERM <= 0} for lv in LEVELS}
    res["unmodified_summary"] = base
    res["unique_token_summary"] = sh
    return res


def main(stage):
    out = {"schema": "rob00a.controls/v1"}
    if stage in ("p2", "all"):
        out["P2"] = stage_p2(out)
    if stage in ("s01", "all"):
        out["S01"] = stage_s01(out)
    save(out, os.path.join(ROOT, "raw", f"controls_{stage}.json"))
    print(json.dumps(out, indent=1)[:6000])


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "p2")
