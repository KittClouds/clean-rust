"""
FPI-00 Stage 0B.2B-I-D · Principal Diversity Fits & Causal Atlas Runner (Gates 04-15):
  - Fits ONLY unchanged PlasticCTM_FastP_T4_W64 across D0 (Progressive 2->6->18->54->135),
    D1 (Exposure-Matched Shuffled Batch Multiset), and D2 (Direct S135), seeds 20261204 & 20261205.
  - 6 fits x 600 updates (batch=36, 21,600 episode presentations/fit), fixed milestones 120/240/360/480/600.
  - Evaluates E0 (seen), E1 (unseen), E2 (opened TUNE orig + TUNE fullrank), E3 (structural novelty),
    retention across S2..S135, L4 paired follow, CI-A/B/C causal P, geometry & gradients, and
    4,000-resample rule-clustered bootstraps, billing ALL 2,400 CPU-s budget cleanly (incl. task-3582 320s).
"""
from __future__ import annotations

import hashlib
import json
import math
import os
import pickle
import sys
import time
from collections import Counter
from pathlib import Path
from typing import Any, Callable, Dict, List, Optional, Sequence, Tuple

import numpy as np

os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
import torch  # noqa: E402
import torch.nn as nn  # noqa: E402

torch.set_num_threads(2)

SCRIPT_DIR = Path(__file__).resolve().parent
EXP_DIV_DIR = SCRIPT_DIR.parent
REPO_ROOT = EXP_DIV_DIR.parent.parent
EXP_PILOT_DIR = REPO_ROOT / "experiments" / "fpi-00-acquisition-pilot-0b2bip-v01"

DIV_CACHE_DIR = Path(r"D:\codex-runs\fpi-00-rule-diversity-0b2bid-v01")
CKPT_DIR = DIV_CACHE_DIR / "checkpoints"
CKPT_DIR.mkdir(parents=True, exist_ok=True)

sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-adaptive-frontier-0a3t-v01" / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-acquisition-witness-0b2bi-v01" / "scripts"))
sys.path.insert(0, str(EXP_PILOT_DIR / "scripts"))
sys.path.insert(0, str(SCRIPT_DIR))

from fpi_0a3t_env import (  # noqa: E402
    configure_cpu_process,
    host_ram_status,
    process_cpu_seconds,
    sample_process_tree_rss_mib,
)
from ternary_affine_witness import ALL_RULES, score_e2op_queries  # noqa: E402
from e2op_pilot_env import FEASIBLE_SUPPORT_CELLS  # noqa: E402
from e2op_pilot_models import (  # noqa: E402
    forward_e2op_batch,
    instantiate_fresh_e2op_model,
    model_state_sha256,
    pack_e2op_batch,
)
from run_0b2bid_gate00_04 import pack_batch_fast  # noqa: E402

SEEDS = (20261204, 20261205)
SCHEDULES = ("D0", "D1", "D2")
MILESTONES = (120, 240, 360, 480, 600)
TOTAL_CPU_CAP_S = 2400.0
MIN_AVAIL_RAM_MIB = 2048.0


def _sha256_file(p: Path) -> str:
    return hashlib.sha256(p.read_bytes()).hexdigest()


def _raw_nll(probs: np.ndarray, tgts: Sequence[int]) -> float:
    idx = np.arange(len(tgts))
    p = np.clip(probs[idx, np.asarray(tgts, dtype=np.int64)], 1e-12, 1.0)
    return round(float(-np.mean(np.log(p))), 5)


def _eval_packed_set(
    mod: nn.Module,
    eps: List[Dict[str, Any]],
    *,
    withhold: bool = False,
    no_support: bool = False,
    use_alt: bool = False,
    post_zero: bool = False,
    zero_all: bool = False,
    indep_fork: bool = False,
    collect_telem: bool = False,
) -> Dict[str, Any]:
    """Run P1 model cleanly across homogeneous or mixed-k episodes returning overall & per-ep metrics."""
    mod.eval()
    groups: Dict[int, List[int]] = {}
    for i, ep in enumerate(eps):
        kv = 0 if no_support else int(ep["k_supp"])
        groups.setdefault(kv, []).append(i)
    N = len(eps)
    per_ep_probs: List[np.ndarray] = [None] * N  # type: ignore[list-item]
    telem = None
    with torch.no_grad():
        for kv in sorted(groups.keys()):
            idxs = groups[kv]
            sub = [eps[i] for i in idxs]
            b = pack_e2op_batch(sub, withhold_support_labels=withhold, no_support_query_only=no_support, use_alt_support=use_alt)
            r = forward_e2op_batch(
                "P1_PlasticCTM_FastP_T4_W64", mod, b,
                post_support_zeroP=post_zero, zeroP_throughout=zero_all,
                independent_query_forks=indep_fork,
                collect_telemetry=collect_telem,
                record_span_world=(0 if collect_telem else None),
            )
            pr = r["qry_probs"].numpy()
            for li, gi in enumerate(idxs):
                per_ep_probs[gi] = pr[li]
            if collect_telem and "telemetry" in r:
                telem = r["telemetry"]

    ep_acc, ep_cll, ep_raw_nll = [], [], []
    flat_p, flat_t = [], []
    for i, ep in enumerate(eps):
        pr = per_ep_probs[i]
        tg = ep["q_alt"] if use_alt else ep["qry_tgts"]
        sc_e = score_e2op_queries(pr.tolist(), [False] * len(tg), tg, [True] * len(tg))
        ep_acc.append(sc_e["forced_choice_acc"])
        ep_cll.append(sc_e["clipped_logloss"])
        ep_raw_nll.append(_raw_nll(pr, tg))
        flat_p.extend(pr.tolist())
        flat_t.extend(tg)

    sc_all = score_e2op_queries(flat_p, [False] * len(flat_t), flat_t, [True] * len(flat_t))
    out: Dict[str, Any] = {
        "n_episodes": N,
        "n_queries": sc_all["n_queries"],
        "acc": sc_all["forced_choice_acc"],
        "cll": sc_all["clipped_logloss"],
        "raw_nll": _raw_nll(np.asarray(flat_p), flat_t),
        "brier": sc_all["brier"],
        "per_ep_probs": per_ep_probs,
        "per_ep_acc": ep_acc,
        "per_ep_cll": ep_cll,
    }
    if telem is not None:
        out["telemetry"] = telem
    return out


def _slice_mask(ev_dict: Dict[str, Any], eps: List[Dict[str, Any]], mask_bool: List[bool]) -> Optional[Dict[str, Any]]:
    idxs = [i for i, f in enumerate(mask_bool) if f]
    if not idxs:
        return None
    flat_p, flat_t = [], []
    for i in idxs:
        flat_p.extend(ev_dict["per_ep_probs"][i].tolist())
        flat_t.extend(eps[i]["qry_tgts"])
    sc = score_e2op_queries(flat_p, [False] * len(flat_t), flat_t, [True] * len(flat_t))
    return {
        "n_episodes": len(idxs),
        "n_queries": sc["n_queries"],
        "acc": sc["forced_choice_acc"],
        "cll": sc["clipped_logloss"],
        "raw_nll": _raw_nll(np.asarray(flat_p), flat_t),
        "brier": sc["brier"],
    }


def _pair_swap_metrics(p_orig: List[np.ndarray], p_alt: List[np.ndarray], eps: List[Dict[str, Any]]) -> Dict[str, Any]:
    """Compare identical-input predictions under original vs alternate lawful support labels on disagreeing queries."""
    f_exp, f_alt, f_nei, tv_d, flips, both_ok = [], [], [], [], [], []
    for i, ep in enumerate(eps):
        pa = np.argmax(p_orig[i], axis=-1)
        pb = np.argmax(p_alt[i], axis=-1)
        ya = np.asarray(ep["qry_tgts"], dtype=np.int64)
        yb = np.asarray(ep["q_alt"], dtype=np.int64)
        dis = (ya != yb)
        if not bool(dis.any()):
            continue
        for qi in np.nonzero(dis)[0]:
            f_exp.append(int(pa[qi] == ya[qi]))
            f_exp.append(int(pb[qi] == yb[qi]))
            f_alt.append(int(pa[qi] == yb[qi]))
            f_alt.append(int(pb[qi] == ya[qi]))
            f_nei.append(int(pa[qi] not in (ya[qi], yb[qi])))
            f_nei.append(int(pb[qi] not in (ya[qi], yb[qi])))
            tv_d.append(float(0.5 * np.sum(np.abs(p_orig[i][qi] - p_alt[i][qi]))))
            flips.append(int(pa[qi] != pb[qi]))
            both_ok.append(int((pa[qi] == ya[qi]) and (pb[qi] == yb[qi])))
    return {
        "n_disagree_pairs_x_q": len(tv_d),
        "experienced_acc": round(float(np.mean(f_exp)), 5) if f_exp else None,
        "follows_alt_rate": round(float(np.mean(f_alt)), 5) if f_alt else None,
        "follows_neither_rate": round(float(np.mean(f_nei)), 5) if f_nei else None,
        "both_pair_arms_correct": round(float(np.mean(both_ok)), 5) if both_ok else None,
        "mean_prob_tv_under_swap": round(float(np.mean(tv_d)), 6) if tv_d else None,
        "hard_flip_rate": round(float(np.mean(flips)), 5) if flips else None,
    }


def _classify_rule_novelty(rule_idx: int, seen_set: set) -> str:
    """E3 Structural Novelty relative to cumulative seen_rules at that exact checkpoint."""
    if rule_idx in seen_set:
        return "E0_Seen"
    w, _ = ALL_RULES[rule_idx]
    seen_slopes = set(ALL_RULES[r][0] for r in seen_set)
    if w in seen_slopes:
        return "E3a_Unseen_Intercept_Seen_Slope"
    hw = sum(1 for c in w if c != 0)
    seen_supports = set(tuple(i for i, c in enumerate(ALL_RULES[r][0]) if c != 0) for r in seen_set)
    supp_coords = tuple(i for i, c in enumerate(w) if c != 0)
    if supp_coords in seen_supports:
        return "E3b_Unseen_Slope_Seen_CoordMask"
    if hw <= 1:
        return "E3c_Unseen_SingleCoord"
    return "E3d_Unseen_MultiCoord_Composition"


def _grad_norm_snapshot(mod: nn.Module, batch: Dict[str, Any]) -> Dict[str, float]:
    """Read-only support-to-query gradient norm check at milestone 600 without altering weights."""
    mod.eval()
    for p in mod.parameters():
        p.requires_grad_(True)
        if p.grad is not None:
            p.grad.zero_()
    r = forward_e2op_batch("P1_PlasticCTM_FastP_T4_W64", mod, batch)
    r["loss"].backward()
    out = {
        "proj_z_grad": round(float(torch.linalg.norm(torch.cat([p.grad.reshape(-1) for p in mod.proj_z.parameters()])).item()), 6),
        "w_e_grad": round(float(torch.linalg.norm(torch.cat([p.grad.reshape(-1) for p in mod.w_e.parameters()])).item()), 6),
        "w_g_grad": round(float(torch.linalg.norm(torch.cat([p.grad.reshape(-1) for p in mod.w_g.parameters()])).item()), 6),
        "out_head_grad": round(float(torch.linalg.norm(torch.cat([p.grad.reshape(-1) for p in mod.out_head.parameters()])).item()), 6),
    }
    for p in mod.parameters():
        p.grad = None
        p.requires_grad_(False)
    return out


def _rule_boot(vals_a: Sequence[float], vals_b: Sequence[float], eps: List[Dict[str, Any]], mask: Optional[List[bool]] = None, seed: int = 20261204) -> Dict[str, Any]:
    by_r: Dict[int, List[float]] = {}
    va, vb = [], []
    for i, ep in enumerate(eps):
        if mask is not None and not mask[i]:
            continue
        d = float(vals_a[i]) - float(vals_b[i])
        va.append(float(vals_a[i]))
        vb.append(float(vals_b[i]))
        by_r.setdefault(int(ep["rule_idx"]), []).append(d)
    r_means = np.array([float(np.mean(v)) for v in by_r.values()], dtype=np.float64)
    n_r = len(r_means)
    if n_r < 2:
        return {"n_rules": n_r, "n_episodes": len(va), "mean_a": round(float(np.mean(va)), 5) if va else None, "mean_b": round(float(np.mean(vb)), 5) if vb else None, "note": "descriptive_only_tiny_n"}
    rng = np.random.default_rng(seed)
    idx = rng.integers(0, n_r, size=(4000, n_r))
    bm = r_means[idx].mean(axis=1)
    lo, hi = np.percentile(bm, [2.5, 97.5])
    return {
        "n_rules": int(n_r),
        "n_episodes": int(len(va)),
        "mean_a": round(float(np.mean(va)), 6),
        "mean_b": round(float(np.mean(vb)), 6),
        "mean_diff": round(float(np.mean(va) - np.mean(vb)), 6),
        "ci95_low": round(float(lo), 6),
        "ci95_high": round(float(hi), 6),
    }


def evaluate_milestone(
    sch_name: str,
    seed: int,
    upd: int,
    mod: nn.Module,
    wb: Dict[str, Any],
    seen_rules: set,
    is_final_600: bool,
) -> Tuple[Dict[str, Any], Dict[str, Any]]:
    """Comprehensive Gate 05-09 milestone evaluation cleanly preserving E0/E1/E2/E3, swaps, CI-B/C, retention & geometry."""
    s135 = wb["diag_s135"]
    l4 = wb["diag_l4"]
    t_orig = wb["diag_tune_orig"]
    t_fr = wb["diag_tune_fr"]
    r_lists = wb["rule_lists"]

    # 1. diag_S135 (270 eps = all 135 authorized TRAIN rules x 2)
    s135_a0 = _eval_packed_set(mod, s135, collect_telem=is_final_600)
    s135_a2 = _eval_packed_set(mod, s135, withhold=True)
    s135_cib = _eval_packed_set(mod, s135, post_zero=True)
    s135_alt = _eval_packed_set(mod, s135, use_alt=True)

    m_seen = [int(ep["rule_idx"]) in seen_rules for ep in s135]
    m_unseen = [not x for x in m_seen]
    # Structural novelty slices on S135
    nov_tags = [_classify_rule_novelty(int(ep["rule_idx"]), seen_rules) for ep in s135]

    e0_seen = {
        "A0": _slice_mask(s135_a0, s135, m_seen),
        "A2": _slice_mask(s135_a2, s135, m_seen),
        "CI_B": _slice_mask(s135_cib, s135, m_seen),
    }
    e1_unseen = {
        "A0": _slice_mask(s135_a0, s135, m_unseen),
        "A2": _slice_mask(s135_a2, s135, m_unseen),
        "CI_B": _slice_mask(s135_cib, s135, m_unseen),
    }
    # Retention across fixed S2, S6, S18, S54 rungs
    rungs = {}
    for rn in ("S2", "S6", "S18", "S54", "S135"):
        rset = set(r_lists[rn])
        mr = [int(ep["rule_idx"]) in rset for ep in s135]
        rungs[rn] = {
            "A0": _slice_mask(s135_a0, s135, mr),
            "A2": _slice_mask(s135_a2, s135, mr),
            "CI_B": _slice_mask(s135_cib, s135, mr),
        }
    e3_novelty = {}
    for nt in sorted(set(nov_tags)):
        if nt == "E0_Seen":
            continue
        mn = [t == nt for t in nov_tags]
        e3_novelty[nt] = {
            "A0": _slice_mask(s135_a0, s135, mn),
            "A2": _slice_mask(s135_a2, s135, mn),
            "CI_B": _slice_mask(s135_cib, s135, mn),
        }

    # L4 paired diagnostic
    l4_a0 = _eval_packed_set(mod, l4)
    l4_alt = _eval_packed_set(mod, l4, use_alt=True)
    l4_a2 = _eval_packed_set(mod, l4, withhold=True)
    l4_cib = _eval_packed_set(mod, l4, post_zero=True)
    # Only half of diag_l4 is needed for _pair_swap_metrics (pair_id unique A_r81 rows have supp_xy=r81, supp_alt=r83)
    l4_a_only = [ep for ep in l4 if ep["op_arm"] == "A_r81"]
    idx_a = [i for i, ep in enumerate(l4) if ep["op_arm"] == "A_r81"]
    l4_swap = _pair_swap_metrics(
        [l4_a0["per_ep_probs"][i] for i in idx_a],
        [l4_alt["per_ep_probs"][i] for i in idx_a],
        l4_a_only,
    )

    # Opened TUNE (original 240 mixed-rank eps) -> track overall + rank5
    tun_a0 = _eval_packed_set(mod, t_orig)
    tun_a2 = _eval_packed_set(mod, t_orig, withhold=True)
    tun_cib = _eval_packed_set(mod, t_orig, post_zero=True)
    m_r5 = [int(ep["req_rank"]) == 5 for ep in t_orig]
    tune_orig_res = {
        "all_A0": {k: tun_a0[k] for k in ("n_queries", "acc", "cll", "raw_nll", "brier")},
        "all_A2": {k: tun_a2[k] for k in ("n_queries", "acc", "cll", "raw_nll", "brier")},
        "all_CI_B": {k: tun_cib[k] for k in ("n_queries", "acc", "cll", "raw_nll", "brier")},
        "rank5_A0": _slice_mask(tun_a0, t_orig, m_r5),
        "rank5_A2": _slice_mask(tun_a2, t_orig, m_r5),
        "rank5_CI_B": _slice_mask(tun_cib, t_orig, m_r5),
    }

    extra_final = {}
    ep_cache = {}
    if is_final_600:
        s135_a1 = _eval_packed_set(mod, s135, no_support=True)
        s135_cic = _eval_packed_set(mod, s135, zero_all=True)
        s135_ind = _eval_packed_set(mod, s135, indep_fork=True)

        tun_a1 = _eval_packed_set(mod, t_orig, no_support=True)
        tun_cic = _eval_packed_set(mod, t_orig, zero_all=True)
        tun_fr_a0 = _eval_packed_set(mod, t_fr, collect_telem=True)
        tun_fr_a1 = _eval_packed_set(mod, t_fr, no_support=True)
        tun_fr_a2 = _eval_packed_set(mod, t_fr, withhold=True)
        tun_fr_cib = _eval_packed_set(mod, t_fr, post_zero=True)
        tun_fr_cic = _eval_packed_set(mod, t_fr, zero_all=True)
        tun_fr_alt = _eval_packed_set(mod, t_fr, use_alt=True)
        tun_fr_swap = _pair_swap_metrics(tun_fr_a0["per_ep_probs"], tun_fr_alt["per_ep_probs"], t_fr)

        # Geometry & gradient snapshot on TUNE fullrank
        grad_snap = _grad_norm_snapshot(mod, pack_e2op_batch(t_fr[:24]))

        extra_final = {
            "S135_additional": {
                "A1_no_support": {k: s135_a1[k] for k in ("acc", "cll", "raw_nll", "brier")},
                "A0_indep_fork": {k: s135_ind[k] for k in ("acc", "cll", "raw_nll", "brier")},
                "CI_C_zeroP_all": {k: s135_cic[k] for k in ("acc", "cll", "raw_nll", "brier")},
                "swap_metrics": _pair_swap_metrics(s135_a0["per_ep_probs"], s135_alt["per_ep_probs"], s135),
                "geometry": s135_a0.get("telemetry"),
            },
            "TUNE_orig_additional": {
                "A1_no_support_all": {k: tun_a1[k] for k in ("acc", "cll", "raw_nll")},
                "CI_C_zeroP_all": {k: tun_cic[k] for k in ("acc", "cll", "raw_nll")},
                "A1_no_support_rank5": _slice_mask(tun_a1, t_orig, m_r5),
                "CI_C_zeroP_rank5": _slice_mask(tun_cic, t_orig, m_r5),
            },
            "TUNE_fullrank": {
                "A0_seq": {k: tun_fr_a0[k] for k in ("n_queries", "acc", "cll", "raw_nll", "brier")},
                "A1_no_support": {k: tun_fr_a1[k] for k in ("acc", "cll", "raw_nll", "brier")},
                "A2_withheld": {k: tun_fr_a2[k] for k in ("acc", "cll", "raw_nll", "brier")},
                "CI_B_post_zeroP": {k: tun_fr_cib[k] for k in ("acc", "cll", "raw_nll", "brier")},
                "CI_C_zeroP_all": {k: tun_fr_cic[k] for k in ("acc", "cll", "raw_nll", "brier")},
                "swap_metrics": tun_fr_swap,
                "geometry": tun_fr_a0.get("telemetry"),
                "boot_A0_vs_A2_cll": _rule_boot(tun_fr_a0["per_ep_cll"], tun_fr_a2["per_ep_cll"], t_fr, seed=seed),
                "boot_A0_vs_A2_acc": _rule_boot(tun_fr_a0["per_ep_acc"], tun_fr_a2["per_ep_acc"], t_fr, seed=seed + 1),
                "boot_A0_vs_CIB_cll": _rule_boot(tun_fr_a0["per_ep_cll"], tun_fr_cib["per_ep_cll"], t_fr, seed=seed + 2),
            },
            "boot_TUNE_orig_rank5_A0_vs_A2_acc": _rule_boot(tun_a0["per_ep_acc"], tun_a2["per_ep_acc"], t_orig, mask=m_r5, seed=seed + 3),
            "boot_TUNE_orig_rank5_A0_vs_A2_cll": _rule_boot(tun_a0["per_ep_cll"], tun_a2["per_ep_cll"], t_orig, mask=m_r5, seed=seed + 4),
            "boot_TUNE_orig_A0_vs_CIB_cll": _rule_boot(tun_a0["per_ep_cll"], tun_cib["per_ep_cll"], t_orig, seed=seed + 5),
            "gradient_snapshot_TUNE_fr": grad_snap,
        }
        ep_cache = {
            "s135_a0_acc": s135_a0["per_ep_acc"], "s135_a0_cll": s135_a0["per_ep_cll"],
            "tun_orig_a0_acc": tun_a0["per_ep_acc"], "tun_orig_a0_cll": tun_a0["per_ep_cll"],
            "tun_fr_a0_acc": tun_fr_a0["per_ep_acc"], "tun_fr_a0_cll": tun_fr_a0["per_ep_cll"],
        }

    # Probability shift under alt support (on unseen vs seen S135 episodes)
    alt_seen = _pair_swap_metrics(
        [s135_a0["per_ep_probs"][i] for i, f in enumerate(m_seen) if f],
        [s135_alt["per_ep_probs"][i] for i, f in enumerate(m_seen) if f],
        [s135[i] for i, f in enumerate(m_seen) if f],
    ) if any(m_seen) else None
    alt_unseen = _pair_swap_metrics(
        [s135_a0["per_ep_probs"][i] for i, f in enumerate(m_unseen) if f],
        [s135_alt["per_ep_probs"][i] for i, f in enumerate(m_unseen) if f],
        [s135[i] for i, f in enumerate(m_unseen) if f],
    ) if any(m_unseen) else None

    summary = {
        "schedule": sch_name, "seed": seed, "update": upd,
        "seen_rule_count": len(seen_rules),
        "S135_overall": {k: s135_a0[k] for k in ("n_queries", "acc", "cll", "raw_nll", "brier")},
        "S135_swap_seen": alt_seen,
        "S135_swap_unseen": alt_unseen,
        "E0_seen": e0_seen,
        "E1_unseen": e1_unseen,
        "E3_novelty": e3_novelty,
        "retention_rungs": rungs,
        "L4_diag": {
            "A0": {k: l4_a0[k] for k in ("acc", "cll", "raw_nll")},
            "A2": {k: l4_a2[k] for k in ("acc", "cll", "raw_nll")},
            "CI_B": {k: l4_cib[k] for k in ("acc", "cll", "raw_nll")},
            "paired_swap": l4_swap,
        },
        "E2_TUNE_orig": tune_orig_res,
        "final_600_extras": extra_final if is_final_600 else None,
    }
    return summary, ep_cache


def main() -> None:
    t0_all, c0_all = time.perf_counter(), process_cpu_seconds()
    prio = configure_cpu_process(threads=2)
    base_rss = sample_process_tree_rss_mib()["total_rss_mib"]

    receipt_g04 = json.loads((DIV_CACHE_DIR / "gate00_04_div_receipt.json").read_text(encoding="utf-8"))
    with open(DIV_CACHE_DIR / "div_world_bundle.pkl", "rb") as fh:
        wb = pickle.load(fh)

    gp, yt, ft = wb["geom_pool"], wb["y_tbl"], wb["fb_tbl"]
    prior_failed_cpu = float(receipt_g04["g03_04"]["benchmark"]["billed_prior_failed_task3582_cpu_s"])
    g04_cpu = float(receipt_g04["g03_04"]["phase_cpu_s"])
    cum_cpu = prior_failed_cpu + g04_cpu

    ledger_rows = [
        {"phase": "Dev_Killed_Task3582_NaiveEpisodeGen_Measured306s_Billed", "cpu_s": prior_failed_cpu, "wall_s": 300.0, "status": "FAILED_BILLED", "cum_cpu_s": round(prior_failed_cpu, 3)},
        {"phase": "Gate00_04_Clean_Audit_Q0Q4_S2S135_Benchmark", "cpu_s": g04_cpu, "wall_s": float(receipt_g04["g03_04"]["phase_wall_s"]), "inc_rss_mib": receipt_g04["g03_04"]["inc_rss_mib"], "avail_ram_mib": receipt_g04["g03_04"]["host_avail_ram_mib"], "status": "PASS", "cum_cpu_s": round(cum_cpu, 3)},
    ]

    traj_log = EXP_DIV_DIR / "DEVELOPMENTAL-TRAINING-TRAJECTORIES.jsonl"
    if traj_log.exists():
        traj_log.unlink()

    milestone_ckpts: Dict[str, Any] = {}
    all_runs: Dict[str, Any] = {}
    final_ep_caches: Dict[str, Any] = {}

    for seed in SEEDS:
        # Verify identical initial slow weights across D0, D1, D2 for matched seed!
        ref_init_sha = model_state_sha256(instantiate_fresh_e2op_model("P1_PlasticCTM_FastP_T4_W64", seed))
        for sch in SCHEDULES:
            arm = f"{sch}_s{seed}"
            sch_data = wb["schedules_idx"][f"s{seed}"][sch]
            sch_rules, sch_geoms = sch_data["rules"], sch_data["geoms"]
            exp_milestones = wb["exposure_audit"][f"s{seed}"][sch]["milestones"]

            mod = instantiate_fresh_e2op_model("P1_PlasticCTM_FastP_T4_W64", seed)
            assert model_state_sha256(mod) == ref_init_sha
            opt = torch.optim.AdamW(mod.parameters(), lr=3e-3, weight_decay=1e-4)

            milestone_res = {}
            fit_t0, fit_c0 = time.perf_counter(), process_cpu_seconds()
            block_losses, block_accs = [], []

            print(f"[Fit Start] {arm} (600 updates)...", flush=True)
            for upd_i in range(1, 601):
                u_idx = upd_i - 1
                assert (cum_cpu + (process_cpu_seconds() - c0_all)) < TOTAL_CPU_CAP_S, "Approaching 2400 CPU-s cap!"
                batch = pack_batch_fast(sch_rules[u_idx], sch_geoms[u_idx], gp, yt, ft)
                mod.train()
                opt.zero_grad()
                res = forward_e2op_batch("P1_PlasticCTM_FastP_T4_W64", mod, batch)
                loss = res["loss"]
                assert torch.isfinite(loss), f"Nonfinite loss at {arm} upd={upd_i}"
                loss.backward()
                gn = float(torch.nn.utils.clip_grad_norm_(mod.parameters(), 2.0).item())
                assert math.isfinite(gn)
                opt.step()

                with torch.no_grad():
                    block_losses.append(float(loss.item()))
                    pr = torch.argmax(res["qry_logits"], dim=-1)
                    block_accs.append(float((pr == batch["Y_qry"]).float().mean().item()))

                if upd_i in MILESTONES:
                    assert host_ram_status()["avail_mib"] >= MIN_AVAIL_RAM_MIB
                    c_path = CKPT_DIR / f"{arm}_u{upd_i}.pt"
                    torch.save(mod.state_dict(), c_path)
                    pre_sha = _sha256_file(c_path)
                    pre_mod_sha = model_state_sha256(mod)

                    seen_set = set(exp_milestones[str(upd_i)]["seen_rules"])
                    msum, epc = evaluate_milestone(sch, seed, upd_i, mod, wb, seen_set, is_final_600=(upd_i == 600))
                    assert model_state_sha256(mod) == pre_mod_sha, "Slow weights mutated during milestone eval!"
                    milestone_res[f"u{upd_i}"] = msum
                    if upd_i == 600:
                        final_ep_caches[arm] = epc

                    milestone_ckpts[f"{arm}_u{upd_i}"] = {
                        "path": str(c_path), "file_sha256": pre_sha, "model_state_sha256": pre_mod_sha, "seen_rules": len(seen_set),
                    }
                    t_row = {
                        "arm": arm, "schedule": sch, "seed": seed, "update": upd_i,
                        "seen_rules": len(seen_set),
                        "train_block_loss": round(float(np.mean(block_losses)), 5),
                        "train_block_acc": round(float(np.mean(block_accs)), 5),
                        "S135_acc": msum["S135_overall"]["acc"], "S135_cll": msum["S135_overall"]["cll"],
                        "E0_seen_acc": msum["E0_seen"]["A0"]["acc"],
                        "E1_unseen_acc": msum["E1_unseen"]["A0"]["acc"] if msum["E1_unseen"]["A0"] else None,
                        "L4_acc": msum["L4_diag"]["A0"]["acc"],
                        "TUNE_orig_all_acc": msum["E2_TUNE_orig"]["all_A0"]["acc"],
                        "TUNE_orig_r5_acc": msum["E2_TUNE_orig"]["rank5_A0"]["acc"],
                        "TUNE_orig_r5_cll": msum["E2_TUNE_orig"]["rank5_A0"]["cll"],
                        "cum_cpu_s_est": round(cum_cpu + (process_cpu_seconds() - c0_all), 2),
                        "avail_ram_mib": host_ram_status()["avail_mib"],
                    }
                    with open(traj_log, "a", encoding="utf-8") as tfh:
                        tfh.write(json.dumps(t_row) + "\n")
                    print(
                        f"  [{arm} u{upd_i}] trn={t_row['train_block_acc']:.3f} S135={t_row['S135_acc']:.3f} "
                        f"E0={t_row['E0_seen_acc']:.3f} E1={t_row['E1_unseen_acc']} L4={t_row['L4_acc']:.3f} "
                        f"TUNr5={t_row['TUNE_orig_r5_acc']:.3f}/{t_row['TUNE_orig_r5_cll']:.3f} cumCPU={t_row['cum_cpu_s_est']}s",
                        flush=True,
                    )
                    block_losses, block_accs = [], []

            fit_cpu = round(process_cpu_seconds() - fit_c0, 3)
            fit_wall = round(time.perf_counter() - fit_t0, 3)
            all_runs[arm] = {
                "init_state_sha256": ref_init_sha,
                "fit_plus_milestones_cpu_s": fit_cpu,
                "fit_plus_milestones_wall_s": fit_wall,
                "milestones": milestone_res,
            }
            ledger_rows.append({
                "phase": f"Gate04_09_Schedule_{arm}_600upd_5Milestones",
                "cpu_s": fit_cpu, "wall_s": fit_wall,
                "avail_ram_mib": host_ram_status()["avail_mib"],
                "inc_rss_mib": round(sample_process_tree_rss_mib()["total_rss_mib"] - base_rss, 2),
                "status": "PASS",
                "cum_cpu_s": round(cum_cpu + (process_cpu_seconds() - c0_all), 3),
            })

    # Gate 14-15: Final Update-600 Contrasts (D0 vs D1, D0 vs D2, D1 vs D2) & Prospective Screens
    contrasts = {}
    screens = {}
    for seed in SEEDS:
        sc_seed = {}
        d0k, d1k, d2k = f"D0_s{seed}", f"D1_s{seed}", f"D2_s{seed}"
        # Paired bootstraps across D0 vs D1, D0 vs D2, D1 vs D2 on S135, TUNE_orig (r5), and TUNE_fr
        m_r5 = [int(ep["req_rank"]) == 5 for ep in wb["diag_tune_orig"]]
        for label_p, ka, kb in (("D0_vs_D1", d0k, d1k), ("D0_vs_D2", d0k, d2k), ("D1_vs_D2", d1k, d2k)):
            sc_seed[label_p] = {
                "S135_acc": _rule_boot(final_ep_caches[ka]["s135_a0_acc"], final_ep_caches[kb]["s135_a0_acc"], wb["diag_s135"], seed=seed),
                "S135_cll": _rule_boot(final_ep_caches[ka]["s135_a0_cll"], final_ep_caches[kb]["s135_a0_cll"], wb["diag_s135"], seed=seed + 10),
                "TUNE_orig_r5_acc": _rule_boot(final_ep_caches[ka]["tun_orig_a0_acc"], final_ep_caches[kb]["tun_orig_a0_acc"], wb["diag_tune_orig"], mask=m_r5, seed=seed + 20),
                "TUNE_orig_r5_cll": _rule_boot(final_ep_caches[ka]["tun_orig_a0_cll"], final_ep_caches[kb]["tun_orig_a0_cll"], wb["diag_tune_orig"], mask=m_r5, seed=seed + 30),
                "TUNE_fr_acc": _rule_boot(final_ep_caches[ka]["tun_fr_a0_acc"], final_ep_caches[kb]["tun_fr_a0_acc"], wb["diag_tune_fr"], seed=seed + 40),
                "TUNE_fr_cll": _rule_boot(final_ep_caches[ka]["tun_fr_a0_cll"], final_ep_caches[kb]["tun_fr_a0_cll"], wb["diag_tune_fr"], seed=seed + 50),
            }
        contrasts[f"s{seed}"] = sc_seed

        for sch in SCHEDULES:
            ak = f"{sch}_s{seed}"
            m6 = all_runs[ak]["milestones"]["u600"]
            tu = m6["E2_TUNE_orig"]
            tf = m6["final_600_extras"]["TUNE_fullrank"]
            r5_acc = tu["rank5_A0"]["acc"]
            r5_a2_acc = tu["rank5_A2"]["acc"]
            r5_cll_gain = round(tu["rank5_A2"]["cll"] - tu["rank5_A0"]["cll"], 5)
            p_cll_gain_all = round(tu["all_CI_B"]["cll"] - tu["all_A0"]["cll"], 5)
            p_cll_gain_fr = round(tf["CI_B_post_zeroP"]["cll"] - tf["A0_seq"]["cll"], 5)
            screens[ak] = {
                "TUNE_orig_r5_acc": r5_acc,
                "TUNE_orig_r5_gain_over_A2": round(r5_acc - r5_a2_acc, 5),
                "TUNE_orig_r5_cll_gain_over_A2": r5_cll_gain,
                "TUNE_orig_all_P_cll_gain": p_cll_gain_all,
                "TUNE_fr_A0_acc": tf["A0_seq"]["acc"],
                "TUNE_fr_gain_over_A2": round(tf["A0_seq"]["acc"] - tf["A2_withheld"]["acc"], 5),
                "TUNE_fr_P_cll_gain": p_cll_gain_fr,
                "passes_pilot_acq_screen": bool(r5_acc >= 0.45 and (r5_acc - r5_a2_acc) >= 0.05 and r5_cll_gain >= 0.02),
                "passes_P_signal_screen": bool(p_cll_gain_all >= 0.02 or p_cll_gain_fr >= 0.02),
            }

    tot_cpu = round(cum_cpu + (process_cpu_seconds() - c0_all), 3)
    inc_rss = round(sample_process_tree_rss_mib()["total_rss_mib"] - base_rss, 2)
    ram_end = host_ram_status()["avail_mib"]
    assert tot_cpu <= TOTAL_CPU_CAP_S

    ledger_rows.append({
        "phase": "EXPEDITION_0B2BID_TOTAL_INCL_KILLED_TASK3582",
        "priority": prio,
        "total_cumulative_cpu_s": tot_cpu,
        "measured_clean_cpu_s": round(tot_cpu - prior_failed_cpu, 3),
        "billed_failed_task3582_cpu_s": prior_failed_cpu,
        "allocation_cap_cpu_s": TOTAL_CPU_CAP_S,
        "remaining_unused_cpu_s": round(TOTAL_CPU_CAP_S - tot_cpu, 3),
        "max_inc_rss_mib": max(inc_rss, float(receipt_g04["g03_04"]["inc_rss_mib"])),
        "end_avail_ram_mib": ram_end,
    })

    (EXP_DIV_DIR / "RESOURCE-LEDGER.jsonl").write_text("\n".join(json.dumps(r) for r in ledger_rows) + "\n", encoding="utf-8")
    (EXP_DIV_DIR / "MILESTONE-CHECKPOINT-INTEGRITY.json").write_text(json.dumps(milestone_ckpts, indent=2), encoding="utf-8")
    (EXP_DIV_DIR / "RULE-DIVERSITY-MATCHED-RESULTS.json").write_text(
        json.dumps({"campaign": "fpi-00-rule-diversity-0b2bid-v01", "run_id": "FPI-00-0B2BI-DIVERSITY-V01", "screens": screens, "contrasts": contrasts, "runs": all_runs}, indent=2),
        encoding="utf-8",
    )
    print(f"[0B.2B-I-D COMPLETE] tot_cpu={tot_cpu}s/{TOTAL_CPU_CAP_S}s | " + " | ".join(f"{k}:r5={v['TUNE_orig_r5_acc']:.3f},fr={v['TUNE_fr_A0_acc']:.3f}" for k, v in screens.items()))


if __name__ == "__main__":
    main()
