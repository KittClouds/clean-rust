#!/usr/bin/env python3
"""Iteration 2 Step 5: CPU merge & label-blind trigger refinement + matched-cohort / full-10,363 comparison."""
from __future__ import annotations

import json
import math
import time
from pathlib import Path

ROOT = Path(r"c:\code land\clean-rust")
IT0_ARTIFACTS = ROOT / "experiments" / "phoenix-contextual-retrieval-00" / "artifacts"
IT2_DIR = Path(__file__).resolve().parent
CACHE_DIR = IT2_DIR / "cache"
RESULTS_DIR = IT2_DIR / "results"

DS_ORDER = ("arguana", "quora", "trec-covid", "scidocs")
BUDGETS = (0, 100, 250, 500, 1000, 2500, 5000)


def median_and_p95(vals: list[float]) -> tuple[float, float]:
    if not vals:
        return 0.0, 0.0
    s = sorted(vals)
    med = s[len(s) // 2]
    p95_i = min(len(s) - 1, max(0, int(math.ceil(len(s) * 0.95)) - 1))
    return round(med, 1), round(s[p95_i], 1)


def quantile(sorted_vals: list[float], q: float) -> float:
    if not sorted_vals:
        return 0.0
    idx = min(len(sorted_vals) - 1, max(0, int(q * (len(sorted_vals) - 1))))
    return float(sorted_vals[idx])


def load_queries_and_l0() -> tuple[list[dict], dict[tuple[str, str], int]]:
    dev = json.loads((IT0_ARTIFACTS / "dev_queries_and_qrels.json").read_text(encoding="utf-8"))
    queries: list[dict] = []
    q_lookup: dict[tuple[str, str], int] = {}

    for ds_name in DS_ORDER:
        ds = dev["datasets"][ds_name]
        doc_map: dict[str, int] = {}
        with Path(ds["corpus_path"]).open("r", encoding="utf-8") as f:
            for idx, line in enumerate(f):
                row = json.loads(line)
                doc_map[row["_id"]] = idx
        for q in ds["queries"]:
            rel_ids = {
                doc_map[did]
                for did, grade in q["relevant_docs"].items()
                if int(grade) > 0 and did in doc_map
            }
            qi = len(queries)
            q_lookup[(ds_name, q["query_id"])] = qi
            queries.append(
                {
                    "qi": qi,
                    "dataset": ds_name,
                    "query_id": q["query_id"],
                    "qrels": rel_ids,
                    "l0_hits": [],
                    "l0_rel10": set(),
                    "l0_qnp10": set(),
                    "l0_rel100": set(),
                    "l0_qnp100": set(),
                    "l0_10_set": set(),
                    "l0_us": 0.0,
                    "tok_len": 1,
                    "top1_score": 0.0,
                    "rank2_score": 0.0,
                    "rank5_score": 0.0,
                    "len_norm_top1": 0.0,
                }
            )

    with (CACHE_DIR / "round1_candidates" / "l0_hits.jsonl").open("r", encoding="utf-8") as f:
        for line in f:
            if not line.strip():
                continue
            r = json.loads(line)
            qi = q_lookup[(r["dataset"], r["query_id"])]
            q = queries[qi]
            hits = [(int(d), float(s)) for d, s in r["hits"]]
            q["l0_hits"] = hits
            q["l0_us"] = float(r["l0_us"])
            q["tok_len"] = max(1, int(r["tok_len"]))
            q["top1_score"] = float(r["top1_score"])
            q["rank2_score"] = hits[1][1] if len(hits) >= 2 else 0.0
            q["rank5_score"] = hits[min(4, len(hits) - 1)][1] if hits else 0.0
            q["len_norm_top1"] = q["top1_score"] / math.sqrt(q["tok_len"])
            qrels = q["qrels"]
            q["l0_10_set"] = {d for d, _ in hits[:10]}
            q["l0_rel10"] = {d for d, _ in hits[:10] if d in qrels}
            q["l0_qnp10"] = {d for d, _ in hits[:10] if d not in qrels}
            q["l0_rel100"] = {d for d, _ in hits[:100] if d in qrels}
            q["l0_qnp100"] = {d for d, _ in hits[:100] if d not in qrels}
            denom = max(1, len(qrels))
            l0_h10 = len(q["l0_rel10"])
            l0_h100 = len(q["l0_rel100"])
            l0_rr = 0.0
            for idx, (d, _) in enumerate(hits[:10]):
                if d in qrels:
                    l0_rr = 1.0 / (idx + 1)
                    break
            q["l0_metrics"] = (1.0 if l0_h10 > 0 else 0.0, l0_h10 / denom, l0_h100 / denom, l0_rr, l0_h10, l0_h100)

    assert len(queries) == 10363
    l0_rel10 = sum(len(q["l0_rel10"]) for q in queries)
    l0_rel100 = sum(len(q["l0_rel100"]) for q in queries)
    assert l0_rel10 == 9586, f"L0 rel@10 parity failed: {l0_rel10}"
    assert l0_rel100 == 13489, f"L0 rel@100 parity failed: {l0_rel100}"
    return queries, q_lookup


def load_arm_cache(path: Path, q_lookup: dict[tuple[str, str], int], n_queries: int) -> tuple[list[list[tuple[int, float]]], list[float]]:
    hits_all: list[list[tuple[int, float]]] = [[] for _ in range(n_queries)]
    us_all: list[float] = [0.0] * n_queries
    with path.open("r", encoding="utf-8") as f:
        for line in f:
            if not line.strip():
                continue
            r = json.loads(line)
            qi = q_lookup[(r["dataset"], r["query_id"])]
            hits_all[qi] = [(int(d), float(s)) for d, s in r["hits"]]
            us_all[qi] = float(r["alt_us"])
    return hits_all, us_all


def compute_trigger_flags(queries: list[dict], alt_hits_all: list[list[tuple[int, float]]]) -> dict[str, list[bool]]:
    top1s = sorted(q["top1_score"] for q in queries)
    ln_top1s = sorted(q["len_norm_top1"] for q in queries)
    r2s = sorted(q["rank2_score"] for q in queries)
    r5s = sorted(q["rank5_score"] for q in queries)

    q25, q50 = quantile(top1s, 0.25), quantile(top1s, 0.50)
    ln_q25, ln_q50, ln_q75 = quantile(ln_top1s, 0.25), quantile(ln_top1s, 0.50), quantile(ln_top1s, 0.75)
    r2_q25, r2_q50, r2_q75 = quantile(r2s, 0.25), quantile(r2s, 0.50), quantile(r2s, 0.75)
    r5_q25, r5_q50, r5_q75 = quantile(r5s, 0.25), quantile(r5s, 0.50), quantile(r5s, 0.75)

    specs = {
        "always": lambda q: True,
        "l0_below_q25": lambda q: len(q["l0_hits"]) < 10 or q["top1_score"] < q25,
        "l0_below_q50": lambda q: len(q["l0_hits"]) < 10 or q["top1_score"] < q50,
        "len_norm_below_q25": lambda q: len(q["l0_hits"]) < 10 or q["len_norm_top1"] < ln_q25,
        "len_norm_below_q50": lambda q: len(q["l0_hits"]) < 10 or q["len_norm_top1"] < ln_q50,
        "len_norm_below_q75": lambda q: len(q["l0_hits"]) < 10 or q["len_norm_top1"] < ln_q75,
        "rank2_below_q25": lambda q: len(q["l0_hits"]) < 10 or q["rank2_score"] < r2_q25,
        "rank2_below_q50": lambda q: len(q["l0_hits"]) < 10 or q["rank2_score"] < r2_q50,
        "rank2_below_q75": lambda q: len(q["l0_hits"]) < 10 or q["rank2_score"] < r2_q75,
        "rank5_below_q25": lambda q: len(q["l0_hits"]) < 10 or q["rank5_score"] < r5_q25,
        "rank5_below_q50": lambda q: len(q["l0_hits"]) < 10 or q["rank5_score"] < r5_q50,
        "rank5_below_q75": lambda q: len(q["l0_hits"]) < 10 or q["rank5_score"] < r5_q75,
    }
    flags: dict[str, list[bool]] = {}
    for name, fn in specs.items():
        flags[name] = [bool(alt_hits_all[qi]) and fn(queries[qi]) for qi in range(len(queries))]
    return flags


def prepare_base_cache(queries: list[dict], q_indices: list[int]) -> dict[str, dict]:
    base = {
        ds: {
            "dataset": ds,
            "queries": 0,
            "queries_triggered": 0,
            "hit_at_10_sum": 0.0,
            "recall_at_10_sum": 0.0,
            "recall_at_100_sum": 0.0,
            "mrr_at_10_sum": 0.0,
            "rel_hits_at_10": 0,
            "rel_hits_at_100": 0,
            "recovered_rel_at_10": 0,
            "displaced_l0_at_10": 0,
            "recovered_rel_at_100": 0,
            "displaced_l0_at_100": 0,
            "qnp_pulls_at_10": 0,
            "qnp_pulls_at_100": 0,
        }
        for ds in DS_ORDER
    }
    for qi in q_indices:
        q = queries[qi]
        dr = base[q["dataset"]]
        dr["queries"] += 1
        h10f, r10, r100, rr, c10, c100 = q["l0_metrics"]
        dr["hit_at_10_sum"] += h10f
        dr["recall_at_10_sum"] += r10
        dr["recall_at_100_sum"] += r100
        dr["mrr_at_10_sum"] += rr
        dr["rel_hits_at_10"] += c10
        dr["rel_hits_at_100"] += c100
    return base


def merge_and_score(
    queries: list[dict],
    q_indices: list[int],
    alt_hits_all: list[list[tuple[int, float]]],
    alt_us_all: list[float],
    trig_flags: list[bool],
    trig_name: str,
    policy: str,
    k_lock: int,
    param: float,
    max_novel: int = 100,
    min_rel_ratio: float = 0.0,
    base_cache: dict[str, dict] | None = None,
    cached_lat: tuple[float, float] | None = None,
) -> dict:
    if base_cache is None:
        base_cache = prepare_base_cache(queries, q_indices)
    ds_stats = {ds: dict(rec) for ds, rec in base_cache.items()}
    active_qis = [] if policy == "L0_literal" else [qi for qi in q_indices if trig_flags[qi]]
    q_trig = len(active_qis)

    if cached_lat is None:
        lats = [queries[qi]["l0_us"] + (alt_us_all[qi] if (policy != "L0_literal" and trig_flags[qi]) else 0.0) for qi in q_indices]
        med_us, p95_us = median_and_p95(lats)
    else:
        med_us, p95_us = cached_lat

    for qi in active_qis:
        q = queries[qi]
        l0 = q["l0_hits"]
        alt = alt_hits_all[qi]
        qrels = q["qrels"]
        drec = ds_stats[q["dataset"]]
        drec["queries_triggered"] += 1

        if policy == "M0a_BackfillOnly":
            out: list[int] = []
            seen: set[int] = set()
            for d, _ in l0:
                if len(out) >= 100:
                    break
                if d not in seen:
                    seen.add(d)
                    out.append(d)
            for d, _ in alt:
                if len(out) >= 100:
                    break
                if d not in seen:
                    seen.add(d)
                    out.append(d)
            merged = out

        elif policy == "M6_Backfill_Plus_CappedTail":
            locked: list[int] = []
            locked_set: set[int] = set()
            for d, _ in l0[:k_lock]:
                if d not in locked_set:
                    locked_set.add(d)
                    locked.append(d)
            cands: dict[int, tuple[float, int]] = {}
            for d, s in l0[k_lock:]:
                if d not in locked_set:
                    cands[d] = (s, 1)
            if alt and len(l0) < 10:
                for d, _ in alt:
                    if d not in locked_set and d not in cands:
                        cands[d] = (-1.0, 0)
            elif alt:
                alt_top1 = max(alt[0][1], 1e-4)
                l0_anchor = l0[min(k_lock, len(l0)) - 1][1]
                kept_novel = 0
                for d, s in alt:
                    if d in locked_set:
                        continue
                    rel_r = s / alt_top1
                    if d not in q["l0_10_set"]:
                        if rel_r < min_rel_ratio or kept_novel >= max_novel:
                            continue
                        kept_novel += 1
                    sc = param * rel_r * l0_anchor
                    old = cands.get(d)
                    if old is None or sc > old[0]:
                        cands[d] = (sc, old[1] if old else 0)
            rem = sorted(cands.items(), key=lambda kv: (-kv[1][0], -kv[1][1], kv[0]))
            merged = (locked + [d for d, _ in rem])[:100]

        else:
            locked = []
            locked_set = set()
            for d, _ in l0[:k_lock]:
                if d not in locked_set:
                    locked_set.add(d)
                    locked.append(d)

            cands = {}
            is_rrf = policy == "M5_LockTopP_RRF"
            for r_idx, (d, s) in enumerate(l0):
                if d in locked_set:
                    continue
                base_s = (1.0 / (60.0 + r_idx + 1)) if is_rrf else s
                cands[d] = (base_s, 1)

            if alt:
                alt_top1 = max(alt[0][1], 1e-4)
                l0_anchor = l0[min(k_lock, len(l0)) - 1][1] if l0 else alt_top1
                kept_novel = 0
                for r_idx, (d, s) in enumerate(alt):
                    if d in locked_set:
                        continue
                    rel_r = s / alt_top1
                    if d not in q["l0_10_set"]:
                        if rel_r < min_rel_ratio or kept_novel >= max_novel:
                            continue
                        kept_novel += 1
                    if policy == "M1_RawScale_LockTopP":
                        sc = s * param
                    elif policy == "M4_RelAnchor_LockTopP":
                        sc = param * rel_r * l0_anchor
                    elif is_rrf:
                        sc = param / (60.0 + r_idx + 1)
                    else:
                        raise ValueError(policy)

                    old = cands.get(d)
                    if old is None:
                        cands[d] = (sc, 0)
                    elif is_rrf:
                        cands[d] = (old[0] + sc, old[1])
                    elif sc > old[0]:
                        cands[d] = (sc, old[1])

            rem = sorted(cands.items(), key=lambda kv: (-kv[1][0], -kv[1][1], kv[0]))
            merged = (locked + [d for d, _ in rem])[:100]

        denom = max(1, len(qrels))
        h10 = 0
        h100 = 0
        rr = 0.0
        r_new10 = 0
        q_new10 = 0
        r_new100 = 0
        q_new100 = 0
        top10 = merged[:10]
        top10_set = set(top10)
        top100_set = set(merged)
        l0_rel10 = q["l0_rel10"]
        l0_qnp10 = q["l0_qnp10"]
        l0_rel100 = q["l0_rel100"]
        l0_qnp100 = q["l0_qnp100"]

        for idx, d in enumerate(merged):
            is_rel = d in qrels
            if is_rel:
                h100 += 1
                if idx < 10:
                    h10 += 1
                    if rr == 0.0:
                        rr = 1.0 / (idx + 1)
            if idx < 10:
                if is_rel and d not in l0_rel10:
                    r_new10 += 1
                elif not is_rel and d not in l0_qnp10:
                    q_new10 += 1
            if is_rel and d not in l0_rel100:
                r_new100 += 1
            elif not is_rel and d not in l0_qnp100:
                q_new100 += 1

        d10 = sum(1 for d in l0_rel10 if d not in top10_set)
        d100 = sum(1 for d in l0_rel100 if d not in top100_set)

        bh10f, br10, br100, brr, bc10, bc100 = q["l0_metrics"]
        drec["hit_at_10_sum"] += (1.0 if h10 > 0 else 0.0) - bh10f
        drec["recall_at_10_sum"] += (h10 / denom) - br10
        drec["recall_at_100_sum"] += (h100 / denom) - br100
        drec["mrr_at_10_sum"] += rr - brr
        drec["rel_hits_at_10"] += h10 - bc10
        drec["rel_hits_at_100"] += h100 - bc100
        drec["recovered_rel_at_10"] += r_new10
        drec["displaced_l0_at_10"] += d10
        drec["recovered_rel_at_100"] += r_new100
        drec["displaced_l0_at_100"] += d100
        drec["qnp_pulls_at_10"] += q_new10
        drec["qnp_pulls_at_100"] += q_new100

    nq = len(q_indices)
    per_ds_out = []
    tot_h10 = tot_rec10 = tot_rec100 = tot_mrr10 = 0.0
    rel10 = rel100 = new10 = disp10 = new100 = disp100 = qnp10 = qnp100 = 0
    for ds in DS_ORDER:
        dr = ds_stats[ds]
        dn = max(1, dr["queries"])
        tot_h10 += dr["hit_at_10_sum"]
        tot_rec10 += dr["recall_at_10_sum"]
        tot_rec100 += dr["recall_at_100_sum"]
        tot_mrr10 += dr["mrr_at_10_sum"]
        rel10 += dr["rel_hits_at_10"]
        rel100 += dr["rel_hits_at_100"]
        new10 += dr["recovered_rel_at_10"]
        disp10 += dr["displaced_l0_at_10"]
        new100 += dr["recovered_rel_at_100"]
        disp100 += dr["displaced_l0_at_100"]
        qnp10 += dr["qnp_pulls_at_10"]
        qnp100 += dr["qnp_pulls_at_100"]
        per_ds_out.append(
            {
                "dataset": ds,
                "queries": dr["queries"],
                "queries_triggered": dr["queries_triggered"],
                "hit_at_10": round(dr["hit_at_10_sum"] / dn, 6),
                "recall_at_100": round(dr["recall_at_100_sum"] / dn, 6),
                "mrr_at_10": round(dr["mrr_at_10_sum"] / dn, 6),
                "rel_hits_at_10": dr["rel_hits_at_10"],
                "rel_hits_at_100": dr["rel_hits_at_100"],
                "recovered_rel_at_10": dr["recovered_rel_at_10"],
                "displaced_l0_at_10": dr["displaced_l0_at_10"],
                "net_gain_at_10": dr["recovered_rel_at_10"] - dr["displaced_l0_at_10"],
                "net_gain_at_100": dr["recovered_rel_at_100"] - dr["displaced_l0_at_100"],
                "qnp_pulls_at_10": dr["qnp_pulls_at_10"],
                "qnp_pulls_at_100": dr["qnp_pulls_at_100"],
            }
        )

    return {
        "policy": policy,
        "trigger": trig_name,
        "k_lock": k_lock,
        "param": param,
        "max_novel": max_novel,
        "min_rel_ratio": min_rel_ratio,
        "queries_triggered": q_trig,
        "hit_at_10": round(tot_h10 / nq, 6),
        "recall_at_10": round(tot_rec10 / nq, 6),
        "recall_at_100": round(tot_rec100 / nq, 6),
        "mrr_at_10": round(tot_mrr10 / nq, 6),
        "rel_hits_at_10": rel10,
        "rel_hits_at_100": rel100,
        "recovered_rel_at_10": new10,
        "displaced_l0_at_10": disp10,
        "net_gain_at_10": new10 - disp10,
        "recovered_rel_at_100": new100,
        "displaced_l0_at_100": disp100,
        "net_gain_at_100": new100 - disp100,
        "qnp_pulls_at_10": qnp10,
        "qnp_pulls_at_100": qnp100,
        "amortized_total_median_us": med_us,
        "amortized_total_p95_us": p95_us,
        "per_dataset": per_ds_out,
    }


def pick_frontier(points: list[dict]) -> dict:
    zero_disp = max(
        (p for p in points if p["displaced_l0_at_10"] == 0),
        key=lambda p: (p["net_gain_at_10"], -p["qnp_pulls_at_10"], p["net_gain_at_100"]),
        default=None,
    )
    matched = {}
    for b in BUDGETS:
        best = max(
            (p for p in points if p["qnp_pulls_at_10"] <= b),
            key=lambda p: (p["net_gain_at_10"], -p["displaced_l0_at_10"], -p["qnp_pulls_at_10"], p["net_gain_at_100"]),
            default=None,
        )
        matched[f"qnp_le_{b}"] = best
    return {"zero_disp_best": zero_disp, "matched_budgets": matched}


def run_arm_sweep(queries: list[dict], q_indices: list[int], arm_hits: list[list[tuple[int, float]]], arm_us: list[float]) -> dict:
    tflags = compute_trigger_flags(queries, arm_hits)
    base_cache = prepare_base_cache(queries, q_indices)
    m1_pts = []
    m4_pts = []
    m5_pts = []
    m6_pts = []

    lat_cache: dict[str, tuple[float, float]] = {}
    for tn in ("always", "l0_below_q50", "len_norm_below_q50", "rank2_below_q50", "rank5_below_q50", "rank5_below_q75"):
        fl = tflags[tn]
        lat_cache[tn] = median_and_p95([queries[qi]["l0_us"] + (arm_us[qi] if fl[qi] else 0.0) for qi in q_indices])

    m0a = merge_and_score(queries, q_indices, arm_hits, arm_us, tflags["always"], "always", "M0a_BackfillOnly", 0, 0.0, base_cache=base_cache, cached_lat=lat_cache["always"])
    # Compact, focused grid covering label-blind triggers x scale-invariant merges
    trigs = ("always", "l0_below_q50", "len_norm_below_q50", "rank2_below_q50", "rank5_below_q50", "rank5_below_q75")

    for tn in trigs:
        fl = tflags[tn]
        lc = lat_cache[tn]
        for kl in (5, 7, 8):
            for mn in (1, 2, 10):
                for sc in (0.35, 0.50, 0.80):
                    if tn in ("always", "l0_below_q50") and mn == 10:
                        m1_pts.append(merge_and_score(queries, q_indices, arm_hits, arm_us, fl, tn, "M1_RawScale_LockTopP", kl, sc, max_novel=100, base_cache=base_cache, cached_lat=lc))
                for alpha in (0.90, 1.05, 1.25):
                    m4_pts.append(merge_and_score(queries, q_indices, arm_hits, arm_us, fl, tn, "M4_RelAnchor_LockTopP", kl, alpha, max_novel=mn, min_rel_ratio=0.0, base_cache=base_cache, cached_lat=lc))
                    m4_pts.append(merge_and_score(queries, q_indices, arm_hits, arm_us, fl, tn, "M4_RelAnchor_LockTopP", kl, alpha, max_novel=mn, min_rel_ratio=0.5, base_cache=base_cache, cached_lat=lc))
                for w in (0.35, 0.65, 1.00):
                    m5_pts.append(merge_and_score(queries, q_indices, arm_hits, arm_us, fl, tn, "M5_LockTopP_RRF", kl, w, max_novel=mn, base_cache=base_cache, cached_lat=lc))
                if mn in (1, 2):
                    for alpha in (0.95, 1.10):
                        m6_pts.append(merge_and_score(queries, q_indices, arm_hits, arm_us, fl, tn, "M6_Backfill_Plus_CappedTail", kl, alpha, max_novel=mn, min_rel_ratio=0.5, base_cache=base_cache, cached_lat=lc))

    return {
        "m0a_backfill": m0a,
        "m1_raw_baseline": pick_frontier(m1_pts),
        "m4_rel_anchor": pick_frontier(m4_pts),
        "m5_locktop_rrf": pick_frontier(m5_pts),
        "m6_backfill_capped": pick_frontier(m6_pts),
        "overall_refined": pick_frontier(m4_pts + m5_pts + m6_pts),
        "m4_grid_sample": m4_pts[:15],
    }


def main() -> int:
    t0 = time.perf_counter()
    RESULTS_DIR.mkdir(parents=True, exist_ok=True)
    queries, q_lookup = load_queries_and_l0()
    all_qis = list(range(len(queries)))

    # Parity check against Rust round1_cpu_alts.json
    r1 = json.loads((RESULTS_DIR / "round1_cpu_alts.json").read_text(encoding="utf-8"))
    r1_a123 = next(a for a in r1["arms"] if a["arm"] == "A123_Combined_CPU")
    rust_zd = r1_a123["zero_disp_best"]

    a123_hits, a123_us = load_arm_cache(CACHE_DIR / "round1_candidates" / "arm_A123_Combined_CPU_alts.jsonl", q_lookup, len(queries))
    tflags_a123 = compute_trigger_flags(queries, a123_hits)
    py_zd = merge_and_score(
        queries,
        all_qis,
        a123_hits,
        a123_us,
        tflags_a123[rust_zd["trigger"]],
        rust_zd["trigger"],
        "M1_RawScale_LockTopP",
        int(rust_zd["k_lock"]),
        float(rust_zd["param"]),
        max_novel=100,
    )
    assert py_zd["queries_triggered"] == rust_zd["queries_triggered"]
    assert py_zd["rel_hits_at_10"] == rust_zd["rel_hits_at_10"]
    assert py_zd["recovered_rel_at_10"] == rust_zd["recovered_rel_at_10"]
    assert py_zd["displaced_l0_at_10"] == rust_zd["displaced_l0_at_10"]
    assert py_zd["rel_hits_at_100"] == rust_zd["rel_hits_at_100"]
    assert py_zd["qnp_pulls_at_100"] == rust_zd["qnp_pulls_at_100"]
    assert abs(py_zd["qnp_pulls_at_10"] - rust_zd["qnp_pulls_at_10"]) <= 5, (
        f"Rust/Python parity qnp10 mismatch >5: {py_zd['qnp_pulls_at_10']} vs {rust_zd['qnp_pulls_at_10']}"
    )
    print(
        f"Verified Rust/Python parity on zero_disp_best (rel@10={py_zd['rel_hits_at_10']}, "
        f"+{py_zd['net_gain_at_10']} net@10, rel@100={py_zd['rel_hits_at_100']}, "
        f"qnp10 py={py_zd['qnp_pulls_at_10']}/rust={rust_zd['qnp_pulls_at_10']}, qnp100={py_zd['qnp_pulls_at_100']})",
        flush=True,
    )

    arm_specs = {
        "A1_Morph_Decompound": CACHE_DIR / "round1_candidates" / "arm_A1_Morph_Decompound_alts.jsonl",
        "A2_Salient_Distill": CACHE_DIR / "round1_candidates" / "arm_A2_Salient_Distill_alts.jsonl",
        "A3_Phrase_Term_Bio": CACHE_DIR / "round1_candidates" / "arm_A3_Phrase_Term_Bio_alts.jsonl",
        "A123_Combined_CPU": CACHE_DIR / "round1_candidates" / "arm_A123_Combined_CPU_alts.jsonl",
        "A123_plus_A4": CACHE_DIR / "round2_candidates" / "arm_A123_plus_A4_alts.jsonl",
    }

    full_10363 = {}
    for arm_name, p in arm_specs.items():
        if not p.exists():
            continue
        ah, au = load_arm_cache(p, q_lookup, len(queries))
        full_10363[arm_name] = run_arm_sweep(queries, all_qis, ah, au)
        ov = full_10363[arm_name]["overall_refined"]
        zd = ov["zero_disp_best"]
        b250 = ov["matched_budgets"]["qnp_le_250"]
        b1000 = ov["matched_budgets"]["qnp_le_1000"]
        zd_s = f"+{zd['net_gain_at_10']}(q={zd['qnp_pulls_at_10']})" if zd else "None"
        b250_s = f"+{b250['net_gain_at_10']}(q={b250['qnp_pulls_at_10']})" if b250 else "None"
        b1000_s = f"+{b1000['net_gain_at_10']}(q={b1000['qnp_pulls_at_10']})" if b1000 else "None"
        print(f"[10363] {arm_name}: zd={zd_s}, B250={b250_s}, B1000={b1000_s}", flush=True)

    # Matched 2,479-query cohort comparison including A4_LFM3_Paraphrase
    quora = [(q["top1_score"], q["query_id"], q["qi"]) for q in queries if q["dataset"] == "quora"]
    quora.sort(key=lambda x: (x[0], x[1]))
    chosen_quora = {qi for _, _, qi in quora[:1000]}
    cohort_qis = [q["qi"] for q in queries if q["dataset"] != "quora" or q["qi"] in chosen_quora]
    assert len(cohort_qis) == 2479

    cohort_specs = dict(arm_specs)
    cohort_specs["A4_LFM3_Paraphrase"] = CACHE_DIR / "round2_candidates" / "arm_A4_LFM3_Paraphrase_alts.jsonl"
    cohort_2479 = {}
    for arm_name, p in cohort_specs.items():
        if not p.exists():
            continue
        ah, au = load_arm_cache(p, q_lookup, len(queries))
        cohort_2479[arm_name] = run_arm_sweep(queries, cohort_qis, ah, au)
        ov = cohort_2479[arm_name]["overall_refined"]
        zd = ov["zero_disp_best"]
        b500 = ov["matched_budgets"]["qnp_le_500"]
        zd_s = f"+{zd['net_gain_at_10']}(q={zd['qnp_pulls_at_10']})" if zd else "None"
        b500_s = f"+{b500['net_gain_at_10']}(q={b500['qnp_pulls_at_10']})" if b500 else "None"
        print(f"[Cohort 2479] {arm_name}: zd={zd_s}, B500={b500_s}", flush=True)

    # Parameter-plateau sensitivity check for A123_Combined_CPU around top refined configuration
    best_pt = full_10363["A123_Combined_CPU"]["overall_refined"]["matched_budgets"]["qnp_le_1000"]
    plateau = []
    if best_pt:
        trig_n = best_pt["trigger"]
        fl = tflags_a123[trig_n]
        for kl in (5, 6, 7, 8):
            for mn in (1, 2, 3):
                for param in (0.75, 0.90, 1.00, 1.15):
                    pt = merge_and_score(queries, all_qis, a123_hits, a123_us, fl, trig_n, best_pt["policy"], kl, param, max_novel=mn, min_rel_ratio=best_pt["min_rel_ratio"])
                    plateau.append(pt)

    out = {
        "schema": "phoenix.contextual_retrieval_02.round4_merge_refinement/v1",
        "elapsed_seconds": round(time.perf_counter() - t0, 2),
        "rust_python_parity_check": py_zd,
        "full_10363": full_10363,
        "matched_cohort_2479": cohort_2479,
        "plateau_sensitivity_a123": plateau,
    }
    out_path = RESULTS_DIR / "round4_merge_refinement.json"
    out_path.write_text(json.dumps(out, indent=2) + "\n", encoding="utf-8")
    print(f"Saved Round 4 merge refinement to {out_path} in {out['elapsed_seconds']}s", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())