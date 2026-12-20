"""
FPI-00 Stage 0B.2A Metrics, Adaptive Diagnostics, 12-Cluster Bootstrap,
and Information-Boundary (Public-Prefix Ambiguity + Identifiable History) Scorer.
"""
from __future__ import annotations

import math
from typing import Any, Dict, List, Optional, Sequence, Tuple

import numpy as np

from fpi_0a3t_env import argmax_seeded_forced_choice, argmax_tie_aware
from fpi_0b2a_env import TransferWorldSpec


def _ece_10bin(confs: np.ndarray, corrs: np.ndarray) -> float:
    if len(confs) == 0:
        return 0.0
    ece = 0.0
    n = float(len(confs))
    for b in range(10):
        lo, hi = b * 0.1, (b + 1) * 0.1
        m = (confs >= lo) & (confs <= hi if b == 9 else confs < hi)
        cnt = int(m.sum())
        if cnt > 0:
            ece += (cnt / n) * abs(float(corrs[m].mean()) - float(confs[m].mean()))
    return round(float(ece), 5)


def score_probs_0b2a(
    probs_list: Sequence[np.ndarray],   # list length N of [T_i, 3] arrays (supports mixed T=64 & T=96!)
    world_pairs: Sequence[Tuple[TransferWorldSpec, List[dict]]],
    *,
    seed_tie: int = 20261202,
) -> Dict[str, Any]:
    rng = np.random.default_rng(seed_tie)
    n_worlds = len(world_pairs)
    assert len(probs_list) == n_worlds

    # Flattened event arrays for vectorized core scoring
    all_probs = np.concatenate([np.asarray(p, dtype=np.float64) for p in probs_list], axis=0)
    all_tgts = np.array([int(e["truth"]["target_index"]) for _, evs in world_pairs for e in evs], dtype=np.int64)
    total_events = len(all_tgts)

    all_probs = np.clip(all_probs, 0.0, 1.0)
    sums = all_probs.sum(axis=-1, keepdims=True)
    all_probs = all_probs / np.maximum(sums, 1e-12)

    max_p = all_probs.max(axis=-1)
    is_tie = np.sum((max_p[:, None] - all_probs) <= 1e-12, axis=-1) != 1
    pred_tie = np.where(is_tie, -1, np.argmax(all_probs, axis=-1))
    corr_tie = (pred_tie == all_tgts).astype(np.float64)

    # Seeded tiebreak for ties only
    pred_fc = np.argmax(all_probs, axis=-1).copy()
    tie_indices = np.nonzero(is_tie)[0]
    for ti in tie_indices.tolist():
        winners = [c for c in range(3) if (max_p[ti] - all_probs[ti, c]) <= 1e-12]
        pred_fc[ti] = int(rng.choice(winners))
    corr_fc = (pred_fc == all_tgts).astype(np.float64)

    p_true = all_probs[np.arange(total_events), all_tgts]
    clipped_ll = -np.log(np.maximum(p_true, 1e-12))
    inf_mask = p_true <= 0.0
    inf_count = int(inf_mask.sum())
    raw_finite = float((-np.log(p_true[~inf_mask])).mean()) if (~inf_mask).any() else 0.0

    onehot = np.zeros((total_events, 3), dtype=np.float64)
    onehot[np.arange(total_events), all_tgts] = 1.0
    brier = np.sum((all_probs - onehot) ** 2, axis=-1)

    cov = float((~is_tie).mean())
    non_tie_acc = float(corr_tie[~is_tie].mean()) if (~is_tie).any() else 0.0

    def _agg_idx(idxs: Sequence[int]) -> Dict[str, Any]:
        if not idxs:
            return {"n": 0, "tie_aware_acc": 0.0, "forced_choice_acc": 0.0, "clipped_logloss": 0.0, "brier": 0.0}
        ix = np.asarray(idxs, dtype=np.int64)
        return {
            "n": int(len(ix)),
            "tie_aware_acc": round(float(corr_tie[ix].mean()), 5),
            "forced_choice_acc": round(float(corr_fc[ix].mean()), 5),
            "clipped_logloss": round(float(clipped_ll[ix].mean()), 5),
            "brier": round(float(brier[ix].mean()), 5),
        }

    # Build partition index buckets & cluster series
    by_feedback: Dict[str, List[int]] = {}
    by_track: Dict[str, List[int]] = {}
    by_corr: Dict[str, List[int]] = {}
    by_cond: Dict[str, List[int]] = {}
    by_family: Dict[str, List[int]] = {}
    cluster_ev: Dict[str, List[int]] = {}
    cluster_ctx1_late: Dict[str, List[int]] = {}
    cluster_post_sw: Dict[str, List[int]] = {}

    pre_sw_idxs, post_sw_idxs = [], []
    sup_chg_idxs, sup_unchg_idxs = [], []
    ctx1_late_idxs, ctx0_late_idxs = [], []
    false_ev_idxs, clean_obs_idxs = [], []
    late_ret_idxs = []

    rec_passed = 0
    rec_censored = 0
    rec_ineligible = 0
    rec_latencies: List[int] = []

    pos = 0
    for wi, (spec, evs) in enumerate(world_pairs):
        T_i = len(evs)
        c_id = spec.cluster_id
        cluster_ev.setdefault(c_id, [])
        cluster_ctx1_late.setdefault(c_id, [])
        cluster_post_sw.setdefault(c_id, [])

        # Determine switch events cleanly
        sw_list = evs[0]["truth"].get("switch_events") or []
        first_sw = int(sw_list[0]) if sw_list else None
        last_sw = int(sw_list[-1]) if sw_list else None

        # Initial world state at t=0 for supersession check
        ws0 = evs[0]["truth"]["world_state"]

        for t, raw in enumerate(evs):
            gi = pos + t
            by_feedback.setdefault(spec.feedback, []).append(gi)
            by_track.setdefault(spec.track, []).append(gi)
            corr = str(raw["truth"]["expected_corr"])
            by_corr.setdefault(corr, []).append(gi)
            by_cond.setdefault(spec.condition, []).append(gi)
            by_family.setdefault(spec.family, []).append(gi)
            cluster_ev[c_id].append(gi)

            if first_sw is not None:
                if t < first_sw:
                    pre_sw_idxs.append(gi)
                else:
                    post_sw_idxs.append(gi)
                    cluster_post_sw[c_id].append(gi)

            qk = int(raw["truth"]["qry_key"])
            cid_gen = (qk % 4) // 2
            if spec.track == "CONTEXT_BOUND" and t >= T_i // 2:
                if cid_gen == 1:
                    ctx1_late_idxs.append(gi)
                    cluster_ctx1_late[c_id].append(gi)
                else:
                    ctx0_late_idxs.append(gi)

            if int(raw["truth"]["target_index"]) != int(ws0[qk]):
                sup_chg_idxs.append(gi)
            else:
                sup_unchg_idxs.append(gi)

            if bool(raw["truth"]["visible"]):
                if bool(raw["truth"]["false_ev"]):
                    false_ev_idxs.append(gi)
                else:
                    clean_obs_idxs.append(gi)

            if t >= max(0, T_i - 16):
                late_ret_idxs.append(gi)

        # Contracted 7-of-8 recovery criterion (with explicit ineligible vs censored separation)
        if last_sw is None:
            rec_ineligible += 1
        elif (last_sw + 8) > T_i:
            rec_censored += 1
        else:
            # Check earliest t in [last_sw, T_i - 8] where >=7/8 forced-or-tie hits occur (tie_aware consistent with 0B1)
            # Note: Stage 0B.1 used tie-aware hits >= 7 of 8 consecutive steps post last switch
            found_lat = None
            for t_start in range(last_sw, T_i - 7):
                hits = sum(int(corr_tie[pos + t_start + k]) for k in range(8))
                if hits >= 7:
                    found_lat = t_start - last_sw
                    break
            if found_lat is not None:
                rec_passed += 1
                rec_latencies.append(found_lat)

        pos += T_i

    rec_eligible = n_worlds - rec_ineligible - rec_censored
    clusters_sorted = sorted(cluster_ev.keys())

    return {
        "overall": {
            "n_worlds": n_worlds,
            "n_events": total_events,
            "tie_aware_acc": round(float(corr_tie.mean()), 5),
            "forced_choice_acc": round(float(corr_fc.mean()), 5),
            "tie_rate": round(float(is_tie.mean()), 5),
            "coverage": round(cov, 5),
            "non_tie_acc": round(non_tie_acc, 5),
            "clipped_logloss": round(float(clipped_ll.mean()), 5),
            "raw_logloss_finite_mean": round(raw_finite, 5),
            "raw_logloss_inf_count": inf_count,
            "raw_logloss_inf_rate": round(float(inf_count / max(1, total_events)), 5),
            "brier": round(float(brier.mean()), 5),
            "ece_10bin_forced": _ece_10bin(max_p, corr_fc),
        },
        "by_feedback": {k: _agg_idx(v) for k, v in sorted(by_feedback.items())},
        "by_track": {k: _agg_idx(v) for k, v in sorted(by_track.items())},
        "by_correspondence": {k: _agg_idx(v) for k, v in sorted(by_corr.items())},
        "by_condition": {k: _agg_idx(v) for k, v in sorted(by_cond.items())},
        "by_family": {k: _agg_idx(v) for k, v in sorted(by_family.items())},
        "diagnostics": {
            "pre_transition": _agg_idx(pre_sw_idxs),
            "post_transition": _agg_idx(post_sw_idxs),
            "supersession_changed": _agg_idx(sup_chg_idxs),
            "supersession_unchanged": _agg_idx(sup_unchg_idxs),
            "ctx1_late": _agg_idx(ctx1_late_idxs),
            "ctx0_late": _agg_idx(ctx0_late_idxs),
            "false_obs": _agg_idx(false_ev_idxs),
            "clean_obs": _agg_idx(clean_obs_idxs),
            "late_retention": _agg_idx(late_ret_idxs),
            "recovery_7_of_8_passed": rec_passed,
            "recovery_7_of_8_eligible": rec_eligible,
            "recovery_7_of_8_censored": rec_censored,
            "recovery_7_of_8_ineligible": rec_ineligible,
            "recovery_7_of_8_rate_eligible": round(float(rec_passed / max(1, rec_eligible)), 5),
            "recovery_mean_latency_steps": round(float(np.mean(rec_latencies)), 3) if rec_latencies else None,
        },
        "cluster_series": {
            "clusters": clusters_sorted,
            "tie_aware_acc": [round(float(corr_tie[np.asarray(cluster_ev[c])].mean()), 6) for c in clusters_sorted],
            "clipped_logloss": [round(float(clipped_ll[np.asarray(cluster_ev[c])].mean()), 6) for c in clusters_sorted],
            "ctx1_late_acc": [
                round(float(corr_tie[np.asarray(cluster_ctx1_late[c])].mean()), 6) if cluster_ctx1_late[c] else None
                for c in clusters_sorted
            ],
            "post_trans_acc": [
                round(float(corr_tie[np.asarray(cluster_post_sw[c])].mean()), 6) if cluster_post_sw[c] else None
                for c in clusters_sorted
            ],
        },
    }


def paired_cluster_bootstrap(vals_a: Sequence[float], vals_b: Sequence[float], n_boot: int = 4000, seed: int = 0) -> Dict[str, float]:
    a = np.asarray(vals_a, dtype=np.float64)
    b = np.asarray(vals_b, dtype=np.float64)
    diffs = a - b
    n = len(diffs)
    rng = np.random.default_rng(seed)
    idx = rng.integers(0, n, size=(n_boot, n))
    boot_m = diffs[idx].mean(axis=1)
    return {
        "n_clusters": int(n),
        "mean_a": round(float(a.mean()), 6),
        "mean_b": round(float(b.mean()), 6),
        "mean_diff": round(float(diffs.mean()), 6),
        "ci95_low": round(float(np.quantile(boot_m, 0.025)), 6),
        "ci95_high": round(float(np.quantile(boot_m, 0.975)), 6),
    }


def cluster_series_for_subset(
    probs_list: Sequence[np.ndarray],
    world_pairs: Sequence[Tuple[TransferWorldSpec, List[dict]]],
    filter_fn,
    *,
    seed_tie: int = 20261202,
) -> Dict[str, Any]:
    """Compute exact per-cluster overall acc & clipped_logloss strictly for an axis/slice subset."""
    sub_pairs = []
    sub_probs = []
    for pr, (sp, evs) in zip(probs_list, world_pairs):
        if filter_fn(sp):
            sub_pairs.append((sp, evs))
            sub_probs.append(pr)
    return score_probs_0b2a(sub_probs, sub_pairs, seed_tie=seed_tie)
