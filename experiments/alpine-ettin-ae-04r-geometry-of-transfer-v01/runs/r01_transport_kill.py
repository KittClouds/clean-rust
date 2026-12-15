"""R01 transport and economics kill test (AE-04R).

Populations (after contracts/AE04R-SEED-BLOCK-AMENDMENT-01.json):
  dev block 30000 (smoke only), held-out block 40000 (decision population).
  Seed rule: block + 1000*ti + i, ti over the five territories, i < N_BASE.

Arms
  R1  isomorphic relabelings of each held-out base (world permutation + action renaming). Decision arm.
  R0  identical re-presentation of the same problem. Cache baseline only, reported separately.
  R2  changed prior, budget, action mask, outcome symbols. A stale table must be refused (or shown harmless).

Economics (decision arm R1)
  cold:   exact belief-state DP from scratch on every problem (base and relabelings)
  reuse:  fill (canonicalise base + DP on canonical base, charged once per group)
          + per relabeling: canonicalise + key lookup + exact row check + transported walk on the ORIGINAL problem
  saving = 1 - reuse_total / cold_total, per timed pass; decision = median over passes.

Pre-registered kill rule: keep canonical reuse only if the held-out R1 saving is >= 20 % at identical
exact value (every relabeled value equal to cold DP, and every lookup a hit). Otherwise killed.
Judgment call recorded in the manifest: the fill cost is charged to reuse (stricter). A relabelings-only
saving is also reported, not used for the decision.
"""
from __future__ import annotations

import sys

sys.dont_write_bytecode = True

import json  # noqa: E402
import random  # noqa: E402
import statistics  # noqa: E402
import time  # noqa: E402
from fractions import Fraction as F  # noqa: E402
from pathlib import Path  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
PRED = ROOT.parent / "alpine-ettin-ae-04-geometry-of-foresight-v01"
MAN = ROOT / "manifests"
sys.path.insert(0, str(ROOT))
sys.path.insert(0, str(ROOT / "runs"))
sys.path.insert(0, str(PRED))  # predecessor first so its `verifier` package is the one imported
from ae04 import exact as X  # noqa: E402  (read-only predecessor engine)
from r00_adjudication import make_instance, TERR  # noqa: E402
from ae04r import tabular as T  # noqa: E402

BUDGET = 3
BLOCKS = {"dev": 30000, "heldout": 40000}
N_BASE = 12
N_REL = 4
REPEATS = 3
KILL_MIN = 0.20
pc = time.perf_counter


def to_tab(seed, cfg, budget):
    prior, target, specs, m = make_instance(seed, cfg)
    tgt = tuple(target(w) for w in range(m))
    ch = {n: tuple(tuple(sorted(c(w).items(), key=lambda kv: repr(kv[0]))) for w in range(m)) for n, c in specs}
    return T.TabProblem(prior=tuple(p for _, p in prior), tgt=tgt, acts=tuple(n for n, _ in specs), ch=ch, budget=budget)


def relabel(tab, rng):
    m = len(tab.prior)
    perm = list(range(m))
    while perm == list(range(m)):
        rng.shuffle(perm)
    order = list(tab.acts)
    while len(order) > 1 and order == list(tab.acts):
        rng.shuffle(order)
    new = [f"r{k}" for k in range(len(order))]
    ch = {new[k]: tuple(tab.ch[order[k]][perm[j]] for j in range(m)) for k in range(len(order))}
    return T.TabProblem(prior=tuple(tab.prior[perm[j]] for j in range(m)),
                        tgt=tuple(tab.tgt[perm[j]] for j in range(m)),
                        acts=tuple(new), ch=ch, budget=tab.budget)


def cold(tab):
    _, root = T.build_table(tab.to_problem(), tab.budget, {i: i for i in range(len(tab.prior))})
    return root


def fill(tab):
    key, canon, _, _ = T.canonical(tab)
    table, root = T.build_table(canon.to_problem(), canon.budget, {i: i for i in range(len(canon.prior))})
    return key, {"canon": canon, "table": table, "root": root}


def reuse(tab, cache):
    t0 = pc()
    key, canon, wmap, nmap = T.canonical(tab)
    t1 = pc()
    entry = cache.get(key)
    t2 = pc()
    if entry is None:
        return {"hit": False, "value": None, "t_canon": t1 - t0, "t_lookup": t2 - t1, "t_verify": 0.0, "t_walk": 0.0}
    rows_exact = T.same_rows(entry["canon"], canon)
    t3 = pc()
    value, hist, miss = T.transported_walk(tab, entry["table"], wmap, nmap)
    t4 = pc()
    return {"hit": True, "rows_exact": rows_exact, "value": value, "histories": hist, "misses": miss,
            "t_canon": t1 - t0, "t_lookup": t2 - t1, "t_verify": t3 - t2, "t_walk": t4 - t3}


def population(split, rng):
    groups = []
    for ti, (tname, cfg) in enumerate(TERR.items()):
        for i in range(N_BASE):
            seed = BLOCKS[split] + 1000 * ti + i
            base = to_tab(seed, cfg, BUDGET)
            rels = [relabel(base, rng) for _ in range(N_REL)]
            groups.append({"territory": tname, "seed": seed, "base": base, "rels": rels})
    return groups


def timed_pass(groups):
    tot = {"cold": 0.0, "reuse": 0.0, "fill": 0.0, "cold_rel": 0.0, "reuse_rel": 0.0,
           "t_canon": 0.0, "t_lookup": 0.0, "t_verify": 0.0, "t_walk": 0.0}
    hits = 0
    n_rel = 0
    mism = []
    per_terr = {}
    for g in groups:
        base, rels = g["base"], g["rels"]
        pt = per_terr.setdefault(g["territory"], {"cold": 0.0, "reuse": 0.0})
        cold_vals = []
        for tab in [base] + rels:
            t0 = pc()
            cold_vals.append(cold(tab))
            dt = pc() - t0
            tot["cold"] += dt
            pt["cold"] += dt
            if tab is not base:
                tot["cold_rel"] += dt
        t0 = pc()
        key, entry = fill(base)
        tf = pc() - t0
        tot["fill"] += tf
        tot["reuse"] += tf
        pt["reuse"] += tf
        cache = {key: entry}
        if entry["root"] != cold_vals[0]:
            mism.append({"seed": g["seed"], "stage": "fill_root"})
        for r, cv in zip(rels, cold_vals[1:]):
            res = reuse(r, cache)
            n_rel += 1
            dt = res["t_canon"] + res["t_lookup"] + res["t_verify"] + res["t_walk"]
            tot["reuse"] += dt
            tot["reuse_rel"] += dt
            pt["reuse"] += dt
            for s in ("t_canon", "t_lookup", "t_verify", "t_walk"):
                tot[s] += res[s]
            if res["hit"]:
                hits += 1
            if (not res["hit"]) or res.get("rows_exact") is not True or res["value"] != cv:
                mism.append({"seed": g["seed"], "hit": res["hit"], "rows_exact": res.get("rows_exact"),
                             "value": None if res["value"] is None else str(res["value"]), "cold": str(cv)})
    return {"cold_total_s": tot["cold"], "reuse_total_s": tot["reuse"], "fill_s": tot["fill"],
            "cold_rel_s": tot["cold_rel"], "reuse_rel_s": tot["reuse_rel"],
            "stage_s": {k: tot[k] for k in ("t_canon", "t_lookup", "t_verify", "t_walk")},
            "saving_charged": 1 - tot["reuse"] / tot["cold"],
            "saving_relabelings_only": 1 - tot["reuse_rel"] / tot["cold_rel"],
            "per_territory_saving": {k: 1 - v["reuse"] / v["cold"] for k, v in per_terr.items()},
            "relabelings": n_rel, "lookup_hits": hits, "mismatch_count": len(mism),
            "mismatches_first": mism[:5]}


def r0_pass(groups):
    cold_t = reuse_t = 0.0
    hits = n = 0
    for g in groups:
        base = g["base"]
        for _ in range(N_REL + 1):
            t0 = pc()
            cold(base)
            cold_t += pc() - t0
        t0 = pc()
        key, entry = fill(base)
        reuse_t += pc() - t0
        cache = {key: entry}
        for _ in range(N_REL):
            res = reuse(base, cache)
            reuse_t += res["t_canon"] + res["t_lookup"] + res["t_verify"] + res["t_walk"]
            hits += int(res["hit"])
            n += 1
    return {"cold_total_s": cold_t, "reuse_total_s": reuse_t, "saving": 1 - reuse_t / cold_t,
            "lookups": n, "hits": hits, "note": "cache baseline: identical problem re-presented; not transport evidence"}


def variants(base):
    m = len(base.prior)
    s = F(sum(range(1, m + 1)))
    keep = base.acts[:-1]
    ch_sym = {a: tuple(tuple((("s", o), p) for o, p in base.ch[a][w]) for w in range(m)) for a in base.acts}
    return {
        "prior_changed": T.TabProblem(tuple(F(j + 1) / s for j in range(m)), base.tgt, base.acts, base.ch, base.budget),
        "budget_minus_1": T.TabProblem(base.prior, base.tgt, base.acts, base.ch, base.budget - 1),
        "budget_plus_1": T.TabProblem(base.prior, base.tgt, base.acts, base.ch, base.budget + 1),
        "mask_drop_one_action": T.TabProblem(base.prior, base.tgt, keep, {a: base.ch[a] for a in keep}, base.budget),
        "outcome_symbols_renamed": T.TabProblem(base.prior, base.tgt, base.acts, ch_sym, base.budget),
    }


def variant_pass(groups):
    out = {}
    for g in groups:
        base = g["base"]
        key, entry = fill(base)
        cache = {key: entry}
        for name, v in variants(base).items():
            kv, _, wmap, nmap = T.canonical(v)
            hit = kv in cache
            cv = cold(v)
            rec = out.setdefault(name, {"n": 0, "cache_hits": 0, "value_changed": 0, "forced_equals_cold": 0,
                                        "forced_wrong": 0, "forced_error": 0, "forced_error_types": {}})
            rec["n"] += 1
            rec["cache_hits"] += int(hit)
            rec["value_changed"] += int(cv != entry["root"])
            try:
                fv, _, _ = T.transported_walk(v, entry["table"], wmap, nmap)
                if fv == cv:
                    rec["forced_equals_cold"] += 1
                else:
                    rec["forced_wrong"] += 1
            except Exception as e:  # noqa: BLE001  (a refused stale table is recorded, not hidden)
                rec["forced_error"] += 1
                t = type(e).__name__
                rec["forced_error_types"][t] = rec["forced_error_types"].get(t, 0) + 1
    return out


def main():
    t_all = pc()
    rng_ho = random.Random(BLOCKS["heldout"] + 99)
    rng_dev = random.Random(BLOCKS["dev"] + 99)
    groups = {"heldout": population("heldout", rng_ho), "dev": population("dev", rng_dev)}

    # Untimed exactness cross-check against the predecessor's own optimal_value (independent engine).
    cross = {}
    for split, gs in groups.items():
        n = bad = iso_bad = 0
        for g in gs:
            bv = X.optimal_value(g["base"].to_problem())[0]
            n += 1
            bad += int(bv != cold(g["base"]))
            for r in g["rels"]:
                n += 1
                bad += int(X.optimal_value(r.to_problem())[0] != cold(r))
                iso_bad += int(cold(r) != cold(g["base"]))
        cross[split] = {"problems": n, "predecessor_engine_disagreements": bad, "relabeling_value_changes": iso_bad}

    # Canonical key structure among held-out bases.
    keys = [T.canonical(g["base"])[0] for g in groups["heldout"]]
    key_info = {"heldout_bases": len(keys), "distinct_canonical_keys": len(set(keys))}

    passes = {}
    for split in BLOCKS:
        passes[split] = [timed_pass(groups[split]) for _ in range(REPEATS)]
    r0 = r0_pass(groups["heldout"])
    var = variant_pass(groups["heldout"])

    held = passes["heldout"]
    med_saving = statistics.median(p["saving_charged"] for p in held)
    med_saving_rel = statistics.median(p["saving_relabelings_only"] for p in held)
    all_exact = all(p["mismatch_count"] == 0 for p in held) and all(v == 0 for v in [cross["heldout"]["predecessor_engine_disagreements"], cross["heldout"]["relabeling_value_changes"]])
    all_hit = all(p["lookup_hits"] == p["relabelings"] for p in held)
    keep = med_saving >= KILL_MIN and all_exact and all_hit
    decision = {
        "rule": "keep canonical reuse only if held-out R1 median saving (fill charged) >= 0.20 at identical exact value, all lookups hit",
        "median_saving_fill_charged": med_saving,
        "median_saving_relabelings_only_not_decision": med_saving_rel,
        "all_values_identical_to_cold_dp": all_exact,
        "all_lookups_hit": all_hit,
        "disposition": "Kept (not killed by the pre-registered rule)" if keep else "Killed by pre-registered rule",
    }
    out = {
        "schema": "ae04r.r01_transport_kill/1",
        "budget": BUDGET, "blocks": BLOCKS, "n_base_per_territory": N_BASE, "n_relabelings_per_base": N_REL,
        "repeats": REPEATS, "kill_min": KILL_MIN, "host_note": "timings provisional on a busy host",
        "exactness_cross_check": cross, "canonical_structure": key_info,
        "passes": passes, "r0_cache_baseline": r0, "r2_variants_heldout": var,
        "decision": decision, "elapsed_s": round(pc() - t_all, 1),
    }
    (MAN / "R01-TRANSPORT-KILL.json").write_text(json.dumps(out, indent=1, default=str), encoding="utf-8")
    print("cross", cross)
    print("keys", key_info)
    print("heldout savings (charged)", [round(p["saving_charged"], 3) for p in held])
    print("heldout savings (relabelings only)", [round(p["saving_relabelings_only"], 3) for p in held])
    print("heldout mismatches", [p["mismatch_count"] for p in held], "hits", [(p["lookup_hits"], p["relabelings"]) for p in held])
    print("dev savings", [round(p["saving_charged"], 3) for p in passes["dev"]])
    print("R0 saving", round(r0["saving"], 3), "hits", r0["hits"], "/", r0["lookups"])
    print("R2", {k: {kk: vv for kk, vv in v.items() if kk != "forced_error_types"} for k, v in var.items()})
    print("DECISION", decision)
    print("elapsed", out["elapsed_s"])


if __name__ == "__main__":
    main()
