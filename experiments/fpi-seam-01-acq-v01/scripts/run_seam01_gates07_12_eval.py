"""
FPI-SEAM-01 · Gates 07, 08, 10, & 12:
  - Evaluates all 10 fitted checkpoints (F16, F0, J16, J0, Matched_M11 x 2 seeds)
    + historical frozen K_M11_u300 + analytical baselines (Empty_Uniform, Exact_GF3_30B, Exact_Joint_Bayes_972B)
  - Populations (0 DEV_CONFIRM!):
      * Fresh_Canon_Full_108 (steps 0..8, accuracy/CLL/Brier/exact posterior regret, norms/clips, 4000-rep rule-cluster CIs)
      * Fresh_Coord_G1_108 (both orig_rule_idx and transformed rule_idx 4000-rep rule-cluster CIs)
      * PartialRank_Stratified_162 (ranks 0..5, determined vs unresolved query calibration & regret)
      * Coupled_Witness_AB_54 (correlated q_corr vs ambiguous q_unr comparing Family J vs Family F vs Exact Bayes)
      * Secondary III-H1 Pop_K (216) & Pop_G (85) (resolving vs redundant suffixes under steps 4->8)
  - Gate 08: 8 causal d-interventions on F16 and J16 (step 4 -> steps 5..8) + secondary Pop_K/Pop_G checks
  - Gate 10: Canonical serialize -> runtime destroy -> deserialize -> query + 4-step continuation parity
  - Gate 12: Complete Lifecycle Economics vs 30 B Exact GF(3) & 972 B Exact Joint Bayes

Outputs:
  - EXP_SEAM_DIR / NATIVE-ACQUISITION-MATCHED-RESULTS.json (compact < 2 MiB)
  - SEAM_CACHE_DIR / eval_raw_cache.pkl
"""
from __future__ import annotations

import hashlib
import json
import pickle
import sys
import time
from pathlib import Path
from typing import Any, Dict, List, Optional, Sequence, Tuple

SCRIPT_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(SCRIPT_DIR))

import seam01_core  # noqa: E402 - MUST precede numpy/torch!
import numpy as np  # noqa: E402
import torch  # noqa: E402

from seam01_core import (  # noqa: E402
    ALL_INPUTS,
    CM_CACHE_DIR,
    EXP_SEAM_DIR,
    H1_CACHE_DIR,
    SEAM_CACHE_DIR,
    CompositionalPlasticCTM,
    ExperienceEvent,
    ExternalEventValidator,
    Seam01Watchdog,
    SeamSeparatedOrgan,
    compose_modular_probs,
    deserialize_seam_state,
    serialize_seam_state,
)
from run_seam01_gate02_06_pop_preflight import (  # noqa: E402
    compute_exact_uniform_posteriors_batch,
    forward_m11_multi_boundary,
)
from fpi_0a3t_env import configure_cpu_process, sample_process_tree_rss_mib  # noqa: E402
from ternary_affine_witness import _INPUT_TO_IDX  # noqa: E402


def _sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        while True:
            b = fh.read(65536)
            if not b:
                break
            h.update(b)
    return h.hexdigest()


def paired_cluster_bootstrap(
    diff_vals: np.ndarray,   # [N]
    cluster_ids: np.ndarray, # [N] int
    *,
    n_boot: int = 4000,
    seed: int = 20261204,
) -> Dict[str, Any]:
    """Paired cluster bootstrap across unique rule clusters (deterministic RNG)."""
    uniq = np.unique(cluster_ids)
    C = len(uniq)
    if C == 0:
        return {"n_clusters": 0, "mean": 0.0, "ci95_low": 0.0, "ci95_high": 0.0}
    c_means = np.array([np.mean(diff_vals[cluster_ids == u]) for u in uniq], dtype=np.float64)
    # Also weight properly by cluster sizes in case clusters vary slightly (e.g. G1 transformed rules)
    c_sizes = np.array([np.sum(cluster_ids == u) for u in uniq], dtype=np.float64)
    c_sums = np.array([np.sum(diff_vals[cluster_ids == u]) for u in uniq], dtype=np.float64)
    rng = np.random.default_rng(seed)
    idx = rng.integers(0, C, size=(n_boot, C))
    boot_means = np.sum(c_sums[idx], axis=1) / np.sum(c_sizes[idx], axis=1)
    obs_mean = float(np.mean(diff_vals))
    return {
        "n_clusters": int(C),
        "n_obs": int(len(diff_vals)),
        "mean": round(obs_mean, 6),
        "ci95_low": round(float(np.percentile(boot_means, 2.5)), 6),
        "ci95_high": round(float(np.percentile(boot_means, 97.5)), 6),
    }


def _episodes_to_arrays(eps: List[Dict[str, Any]], max_supp: Optional[int] = None) -> Dict[str, Any]:
    """Convert episode list into stacked integer arrays."""
    N = len(eps)
    S = len(eps[0]["supp_xy"]) if max_supp is None else max_supp
    K = len(eps[0]["qry_pts"])
    sx_int = np.zeros((N, S, 4), dtype=np.int64)
    sx_idx = np.zeros((N, S), dtype=np.int64)
    sy = np.zeros((N, S), dtype=np.int64)
    qx_int = np.zeros((N, K, 4), dtype=np.int64)
    qx_idx = np.zeros((N, K), dtype=np.int64)
    qy = np.zeros((N, K), dtype=np.int64)
    rule_idx = np.array([int(e["rule_idx"]) for e in eps], dtype=np.int64)
    orig_rule_idx = np.array([int(e.get("orig_rule_idx", e["rule_idx"])) for e in eps], dtype=np.int64)

    for i, e in enumerate(eps):
        for t in range(S):
            pt, yv = e["supp_xy"][t]
            sx_int[i, t] = pt
            sx_idx[i, t] = _INPUT_TO_IDX[tuple(int(v) for v in pt)]
            sy[i, t] = int(yv)
        for j in range(K):
            qp = e["qry_pts"][j]
            qx_int[i, j] = qp
            qx_idx[i, j] = _INPUT_TO_IDX[tuple(int(v) for v in qp)]
            qy[i, j] = int(e["qry_tgts"][j])
    return {
        "sx_int": sx_int,
        "sx_idx": sx_idx,
        "sy": sy,
        "qx_int": qx_int,
        "qx_idx": qx_idx,
        "qy": qy,
        "rule_idx": rule_idx,
        "orig_rule_idx": orig_rule_idx,
    }


def _compute_metrics_vs_oracle(
    probs: np.ndarray,      # [N, K, 3]
    qy: np.ndarray,         # [N, K]
    post_probs: np.ndarray, # [N, K, 3]
) -> Dict[str, Any]:
    """Compute per-episode and population-mean metrics cleanly."""
    N, K, _ = probs.shape
    p = np.clip(probs.astype(np.float64), 1e-12, 1.0)
    po = np.clip(post_probs.astype(np.float64), 1e-12, 1.0)
    acc_ep = np.mean((np.argmax(p, axis=-1) == qy).astype(np.float64), axis=1)
    pt = np.take_along_axis(p, qy[:, :, None], axis=-1).squeeze(-1)
    cll_ep = np.mean(-np.log(pt), axis=1)
    oh = np.eye(3, dtype=np.float64)[qy]
    brier_ep = np.mean(np.sum((p - oh) ** 2, axis=-1), axis=1)
    kl_ep = np.mean(np.sum(po * (np.log(po) - np.log(p)), axis=-1), axis=1)
    l1_ep = np.mean(np.sum(np.abs(p - po), axis=-1), axis=1)
    return {
        "acc_mean": round(float(np.mean(acc_ep)), 6),
        "cll_mean": round(float(np.mean(cll_ep)), 6),
        "brier_mean": round(float(np.mean(brier_ep)), 6),
        "kl_regret_mean": round(float(np.mean(kl_ep)), 6),
        "l1_oracle_mean": round(float(np.mean(l1_ep)), 6),
        "ep_acc": acc_ep,
        "ep_cll": cll_ep,
        "ep_kl": kl_ep,
    }


@torch.no_grad()
def evaluate_seam_trajectory(
    m: SeamSeparatedOrgan,
    arr: Dict[str, Any],
    *,
    boundaries: Sequence[int] = tuple(range(0, 9)),
) -> Dict[str, Any]:
    """Run SeamSeparatedOrgan over steps 0..S, capturing probs and telemetry at boundaries."""
    m.eval()
    N, S, _ = arr["sx_int"].shape
    e, d = m.init_state(N)
    qx_t = torch.from_numpy(arr["qx_int"])
    b_set = set(boundaries)
    probs_by_b: Dict[int, np.ndarray] = {}
    telem_by_b: Dict[int, Dict[str, float]] = {}

    if 0 in b_set:
        qp0, _ = m.query_pure(e, qx_t)
        probs_by_b[0] = qp0.numpy()
        telem_by_b[0] = {
            "e_norm_mean": float(torch.linalg.norm(e, dim=-1).mean().item()),
            "d_norm_mean": float(torch.linalg.norm(d, dim=-1).mean().item()) if m.d_dim > 0 else 0.0,
            "mean_de_raw": 0.0,
            "mean_de_bounded": 0.0,
            "mean_dd_raw": 0.0,
            "e_clip_hits": 0,
            "d_clip_hits": 0,
        }

    sx_t = torch.from_numpy(arr["sx_int"])
    sy_t = torch.from_numpy(arr["sy"])
    for t in range(S):
        e, d, tel = m.update_step(e, d, sx_t[:, t, :], sy_t[:, t])
        st = t + 1
        if st in b_set:
            qp, _ = m.query_pure(e, qx_t)
            probs_by_b[st] = qp.numpy()
            tel_full = dict(tel)
            tel_full["e_norm_mean"] = float(torch.linalg.norm(e, dim=-1).mean().item())
            tel_full["d_norm_mean"] = float(torch.linalg.norm(d, dim=-1).mean().item()) if m.d_dim > 0 else 0.0
            telem_by_b[st] = tel_full

    return {"probs_by_b": probs_by_b, "telem_by_b": telem_by_b}


@torch.no_grad()
def evaluate_m11_trajectory(
    mod: CompositionalPlasticCTM,
    arr: Dict[str, Any],
    *,
    boundaries: Sequence[int] = tuple(range(0, 9)),
) -> Dict[str, Any]:
    """Run CompositionalPlasticCTM over steps 0..S cleanly."""
    mod.eval()
    N, S, _ = arr["sx_int"].shape
    qx_t = torch.from_numpy(arr["qx_int"])
    probs_by_b: Dict[int, np.ndarray] = {}
    telem_by_b: Dict[int, Dict[str, float]] = {}

    if 0 in boundaries:
        s0 = torch.zeros(N, 320, dtype=torch.float32)
        om_p0 = torch.softmax(mod.C_omega(s0).view(N, 5, 3), dim=-1)
        probs_by_b[0] = compose_modular_probs(om_p0, qx_t).numpy()
        telem_by_b[0] = {"p_norm_mean": 0.0}

    pos_b = [b for b in boundaries if b >= 1]
    if pos_b and S > 0:
        preds = forward_m11_multi_boundary(
            mod,
            torch.from_numpy(arr["sx_int"]),
            torch.from_numpy(arr["sy"]),
            qx_t,
            boundaries=pos_b,
        )
        for b, pr in zip(pos_b, preds):
            probs_by_b[b] = pr.numpy()
            telem_by_b[b] = {}
    return {"probs_by_b": probs_by_b, "telem_by_b": telem_by_b}


@torch.no_grad()
def run_gate08_interventions(
    arm_f16_or_j16: str,
    m_d: SeamSeparatedOrgan,
    m_0: SeamSeparatedOrgan,
    arr: Dict[str, Any],
    post_b8: np.ndarray,
    *,
    prefix_steps: int = 4,
    total_steps: int = 8,
    seed: int = 20261204,
) -> Dict[str, Any]:
    """Run all 8 causal interventions on d at step 4 -> step 8 cleanly."""
    m_d.eval()
    m_0.eval()
    N = arr["sx_int"].shape[0]
    sx_t = torch.from_numpy(arr["sx_int"])
    sy_t = torch.from_numpy(arr["sy"])
    qx_t = torch.from_numpy(arr["qx_int"])
    qy = arr["qy"]

    # Prefix steps 1..4 for m_d
    e4, d4 = m_d.init_state(N)
    for t in range(prefix_steps):
        e4, d4, _ = m_d.update_step(e4, d4, sx_t[:, t, :], sy_t[:, t])

    # Build derangement permutation over episodes with strictly different rule_idx!
    rids = arr["rule_idx"]
    perm = np.arange(N)
    for i in range(N):
        j = (i + 1) % N
        while rids[j] == rids[i]:
            j = (j + 1) % N
        perm[i] = j
    assert np.all(rids[perm] != rids), "Cross-rule shuffle failed!"

    # Norm-matched Gaussian vector for d4
    rng = np.random.default_rng(seed + 777)
    g_raw = torch.from_numpy(rng.normal(size=(N, m_d.d_dim)).astype(np.float32))
    g_norm = torch.clamp(torch.linalg.norm(g_raw, dim=-1, keepdim=True), min=1e-12)
    d4_norm = torch.linalg.norm(d4, dim=-1, keepdim=True)
    d4_rand = g_raw * (d4_norm / g_norm)

    def _roll_suffix(e_init: torch.Tensor, d_init: torch.Tensor, *, suppress_d: bool = False, freeze_all: bool = False, mod: SeamSeparatedOrgan = m_d) -> np.ndarray:
        e_c, d_c = e_init.clone(), d_init.clone()
        for t in range(prefix_steps, total_steps):
            if freeze_all:
                break
            e_c, d_c, _ = mod.update_step(e_c, d_c, sx_t[:, t, :], sy_t[:, t])
            if suppress_d and mod.d_dim > 0:
                d_c = torch.zeros_like(d_c)
        qp, _ = mod.query_pure(e_c, qx_t)
        return qp.numpy()

    p_native = _roll_suffix(e4, d4)
    p_zero_regrow = _roll_suffix(e4, torch.zeros_like(d4), suppress_d=False)
    p_zero_persist = _roll_suffix(e4, torch.zeros_like(d4), suppress_d=True)
    p_shuffle_d = _roll_suffix(e4, d4[torch.from_numpy(perm)])
    p_rand_d = _roll_suffix(e4, d4_rand)

    # Separate d=0 arm across steps 1..8
    e_0, d_0 = m_0.init_state(N)
    for t in range(total_steps):
        e_0, d_0, _ = m_0.update_step(e_0, d_0, sx_t[:, t, :], sy_t[:, t])
    p_sep_d0 = m_0.query_pure(e_0, qx_t)[0].numpy()

    p_frozen_e_d = _roll_suffix(e4, d4, freeze_all=True)
    e_wh, _ = m_d.init_state(N)
    p_withheld = m_d.query_pure(e_wh, qx_t)[0].numpy()

    arms = {
        "1_full_native": p_native,
        "2_zero_d_regrow": p_zero_regrow,
        "3_zero_d_persistent": p_zero_persist,
        "4_cross_rule_shuffle_d": p_shuffle_d,
        "5_norm_matched_random_d": p_rand_d,
        "6_separately_trained_d0": p_sep_d0,
        "7_frozen_e_d_at_step4": p_frozen_e_d,
        "8_withheld_feedback": p_withheld,
    }
    met_native = _compute_metrics_vs_oracle(p_native, qy, post_b8)
    out: Dict[str, Any] = {}
    for name, probs in arms.items():
        met = _compute_metrics_vs_oracle(probs, qy, post_b8)
        d_acc = met_native["ep_acc"] - met["ep_acc"]
        d_cll = met["ep_cll"] - met_native["ep_cll"]  # positive = intervention worsened CLL relative to native!
        out[name] = {
            "acc": met["acc_mean"],
            "cll": met["cll_mean"],
            "brier": met["brier_mean"],
            "kl_regret": met["kl_regret_mean"],
            "prob_max_diff_vs_native": round(float(np.max(np.abs(probs - p_native))), 6),
            "acc_drop_vs_native_ci": paired_cluster_bootstrap(d_acc, rids, seed=seed + 11),
            "cll_increase_vs_native_ci": paired_cluster_bootstrap(d_cll, rids, seed=seed + 13),
        }
    return out


def _eval_h1_res_vs_red(
    m_d: SeamSeparatedOrgan,
    m_0: SeamSeparatedOrgan,
    h1_eps: List[Dict[str, Any]],
    *,
    seed: int = 20261204,
) -> Dict[str, Any]:
    """Run Gate 08 secondary check on III-H1 Pop_K (216) or Pop_G (85) separating resolving vs redundant suffix."""
    N = len(h1_eps)
    K = len(h1_eps[0]["qry_pts"])
    sx_pref = np.zeros((N, 4, 4), dtype=np.int64)
    sy_pref = np.zeros((N, 4), dtype=np.int64)
    sx_res = np.zeros((N, 4, 4), dtype=np.int64)
    sy_res = np.zeros((N, 4), dtype=np.int64)
    sx_red = np.zeros((N, 4, 4), dtype=np.int64)
    sy_red = np.zeros((N, 4), dtype=np.int64)
    qx_int = np.zeros((N, K, 4), dtype=np.int64)
    qy = np.zeros((N, K), dtype=np.int64)
    rids = np.array([int(e["rule_idx"]) for e in h1_eps], dtype=np.int64)

    for i, e in enumerate(h1_eps):
        for t in range(4):
            sx_pref[i, t], sy_pref[i, t] = e["prefix_xy"][t]
            sx_res[i, t], sy_res[i, t] = e["res_suffix_xy"][t]
            sx_red[i, t], sy_red[i, t] = e["red_suffix_xy"][t]
        for j in range(K):
            qx_int[i, j] = e["qry_pts"][j]
            qy[i, j] = int(e["qry_tgts"][j])

    def _run_model(mod: SeamSeparatedOrgan, zero_d_at_4: bool = False, persist_zero_d: bool = False) -> Dict[str, Any]:
        mod.eval()
        with torch.no_grad():
            ep, dp = mod.init_state(N)
            sp_t, syp_t = torch.from_numpy(sx_pref), torch.from_numpy(sy_pref)
            for t in range(4):
                ep, dp, _ = mod.update_step(ep, dp, sp_t[:, t, :], syp_t[:, t])
            qx_t = torch.from_numpy(qx_int)
            p_4 = mod.query_pure(ep, qx_t)[0].numpy()

            # Resolving suffix
            er, dr = ep.clone(), (torch.zeros_like(dp) if zero_d_at_4 else dp.clone())
            sr_t, syr_t = torch.from_numpy(sx_res), torch.from_numpy(sy_res)
            for t in range(4):
                er, dr, _ = mod.update_step(er, dr, sr_t[:, t, :], syr_t[:, t])
                if persist_zero_d and mod.d_dim > 0:
                    dr = torch.zeros_like(dr)
            p_res = mod.query_pure(er, qx_t)[0].numpy()

            # Redundant suffix
            ed, dd = ep.clone(), (torch.zeros_like(dp) if zero_d_at_4 else dp.clone())
            sd_t, syd_t = torch.from_numpy(sx_red), torch.from_numpy(sy_red)
            for t in range(4):
                ed, dd, _ = mod.update_step(ed, dd, sd_t[:, t, :], syd_t[:, t])
                if persist_zero_d and mod.d_dim > 0:
                    dd = torch.zeros_like(dd)
            p_red = mod.query_pure(ed, qx_t)[0].numpy()

        def _cll(p):
            pt = np.take_along_axis(np.clip(p, 1e-12, 1.0), qy[:, :, None], axis=-1).squeeze(-1)
            return np.mean(-np.log(pt), axis=1)

        def _acc(p):
            return np.mean((np.argmax(p, axis=-1) == qy).astype(np.float64), axis=1)

        c4, cres, cred = _cll(p_4), _cll(p_res), _cll(p_red)
        a4, ares, ared = _acc(p_4), _acc(p_res), _acc(p_red)
        return {
            "acc_step4": round(float(np.mean(a4)), 6),
            "acc_res8": round(float(np.mean(ares)), 6),
            "acc_red8": round(float(np.mean(ared)), 6),
            "cll_step4": round(float(np.mean(c4)), 6),
            "cll_res8": round(float(np.mean(cres)), 6),
            "cll_red8": round(float(np.mean(cred)), 6),
            "res_cll_gain_ci": paired_cluster_bootstrap(c4 - cres, rids, seed=seed + 101),
            "red_cll_gain_ci": paired_cluster_bootstrap(c4 - cred, rids, seed=seed + 103),
            "res_vs_red_cll_adv_ci": paired_cluster_bootstrap(cred - cres, rids, seed=seed + 107),
        }

    return {
        "native_d16": _run_model(m_d, zero_d_at_4=False, persist_zero_d=False),
        "zero_d_regrow": _run_model(m_d, zero_d_at_4=True, persist_zero_d=False),
        "zero_d_persistent": _run_model(m_d, zero_d_at_4=True, persist_zero_d=True),
        "separate_d0": _run_model(m_0, zero_d_at_4=False, persist_zero_d=False),
    }


def _aggregate_two_seeds(records_by_seed: Dict[int, Dict[str, Any]], keys: Sequence[str]) -> Dict[str, float]:
    out = {}
    for k in keys:
        vals = [float(records_by_seed[sd][k]) for sd in sorted(records_by_seed.keys())]
        out[k] = round(float(np.mean(vals)), 6)
    return out


def main() -> None:
    configure_cpu_process(threads=2)
    base_rss = sample_process_tree_rss_mib()["total_rss_mib"]
    wd = Seam01Watchdog(stage_name="Gates07_12_Eval_Interventions_Serialization", base_rss_mib=base_rss)
    wd.start()

    try:
        with open(SEAM_CACHE_DIR / "gate02_06_preflight.pkl", "rb") as fh:
            pf = pickle.load(fh)
        with open(H1_CACHE_DIR / "pops_h1_cache.pkl", "rb") as fh:
            h1_pc = pickle.load(fh)
        fit_ledger = json.loads((EXP_SEAM_DIR / "TRAINING-PREFLIGHT-AND-FIT-LEDGER.json").read_text(encoding="utf-8"))

        pop_canon = pf["pop_canon"]
        pop_g1 = pf["pop_g1"]
        pop_part = pf["pop_part"]
        pop_coupled = pf["pop_coupled"]

        arr_canon = _episodes_to_arrays(pop_canon, max_supp=8)
        arr_g1 = _episodes_to_arrays(pop_g1, max_supp=8)
        arr_coupled = _episodes_to_arrays(pop_coupled, max_supp=8)

        # Compute exact uniform posteriors across all boundaries 0..8 once per population
        post_canon, cnt_canon = compute_exact_uniform_posteriors_batch(
            arr_canon["sx_idx"], arr_canon["sy"], arr_canon["qx_idx"], boundaries=tuple(range(0, 9))
        )
        post_g1, cnt_g1 = compute_exact_uniform_posteriors_batch(
            arr_g1["sx_idx"], arr_g1["sy"], arr_g1["qx_idx"], boundaries=tuple(range(0, 9))
        )
        post_coupled, cnt_coupled = compute_exact_uniform_posteriors_batch(
            arr_coupled["sx_idx"], arr_coupled["sy"], arr_coupled["qx_idx"], boundaries=(0, 4, 8)
        )

        # PartialRank_Stratified_162 grouped by target_rank in {0..5}
        part_by_rank: Dict[int, Dict[str, Any]] = {}
        for r_t in (0, 1, 2, 3, 4, 5):
            sub_eps = [e for e in pop_part if int(e["target_rank"]) == r_t]
            arr_r = _episodes_to_arrays(sub_eps, max_supp=len(sub_eps[0]["supp_xy"]))
            pb, cb = compute_exact_uniform_posteriors_batch(
                arr_r["sx_idx"], arr_r["sy"], arr_r["qx_idx"], boundaries=(len(sub_eps[0]["supp_xy"]),)
            )
            part_by_rank[r_t] = {"eps": sub_eps, "arr": arr_r, "post": pb[0], "compat": cb[0]}

        # Load all 10 fresh checkpoints + 2 historical K_M11_u300 checkpoints
        models: Dict[str, Dict[int, Any]] = {k: {} for k in ("F16", "F0", "J16", "J0", "Matched_M11", "Hist_K_M11")}
        ckpt_hashes: Dict[str, str] = {}
        for sd in (20261204, 20261205):
            for arm, fam, dd in (("F16", "F", 16), ("F0", "F", 0), ("J16", "J", 16), ("J0", "J", 0)):
                p = SEAM_CACHE_DIR / "checkpoints" / f"{arm}_s{sd}_u300.pt"
                m = SeamSeparatedOrgan(fam, dd, seed=sd)
                m.load_state_dict(torch.load(p, map_location="cpu", weights_only=True))
                m.eval()
                models[arm][sd] = m
                ckpt_hashes[f"{arm}_s{sd}"] = _sha256_file(p)
            pm = SEAM_CACHE_DIR / "checkpoints" / f"Matched_M11_s{sd}_u300.pt"
            mm = CompositionalPlasticCTM("M11", seed=sd)
            mm.load_state_dict(torch.load(pm, map_location="cpu", weights_only=True))
            mm.eval()
            models["Matched_M11"][sd] = mm
            ckpt_hashes[f"Matched_M11_s{sd}"] = _sha256_file(pm)

            ph = CM_CACHE_DIR / "checkpoints" / f"K_M11_s{sd}_u300.pt"
            mh = CompositionalPlasticCTM("M11", seed=sd)
            mh.load_state_dict(torch.load(ph, map_location="cpu", weights_only=False))
            mh.eval()
            models["Hist_K_M11"][sd] = mh
            ckpt_hashes[f"Hist_K_M11_s{sd}"] = _sha256_file(ph)

        # Analytical comparators on Fresh_Canon_Full_108 & Fresh_Coord_G1_108 & PartialRank & Coupled
        empty_canon_p = np.full((108, 16, 3), 1.0 / 3.0, dtype=np.float32)
        empty_canon_met = _compute_metrics_vs_oracle(empty_canon_p, arr_canon["qy"], post_canon[8])
        exact_canon_b4 = _compute_metrics_vs_oracle(post_canon[4], arr_canon["qy"], post_canon[4])
        exact_canon_b8 = _compute_metrics_vs_oracle(post_canon[8], arr_canon["qy"], post_canon[8])

        empty_g1_p = np.full((108, 16, 3), 1.0 / 3.0, dtype=np.float32)
        empty_g1_met = _compute_metrics_vs_oracle(empty_g1_p, arr_g1["qy"], post_g1[8])
        exact_g1_b8 = _compute_metrics_vs_oracle(post_g1[8], arr_g1["qy"], post_g1[8])

        # Store raw eval cache for Gate 17 independent verifier
        eval_raw_probs: Dict[str, Any] = {}

        # ------------------------------------------------------------------
        # 1. Trajectory Evaluation on Fresh_Canon_Full_108 & Fresh_Coord_G1_108
        # ------------------------------------------------------------------
        canon_results: Dict[str, Any] = {
            "Empty_Uniform": {"acc_step8": empty_canon_met["acc_mean"], "cll_step8": empty_canon_met["cll_mean"], "brier_step8": empty_canon_met["brier_mean"], "kl_regret_step8": empty_canon_met["kl_regret_mean"]},
            "Exact_GF3_30B_and_JointBayes_972B": {
                "acc_step4": exact_canon_b4["acc_mean"], "cll_step4": exact_canon_b4["cll_mean"], "kl_regret_step4": exact_canon_b4["kl_regret_mean"],
                "acc_step8": exact_canon_b8["acc_mean"], "cll_step8": exact_canon_b8["cll_mean"], "brier_step8": exact_canon_b8["brier_mean"], "kl_regret_step8": exact_canon_b8["kl_regret_mean"],
            },
        }
        g1_results: Dict[str, Any] = {
            "Empty_Uniform": {"acc_step8": empty_g1_met["acc_mean"], "cll_step8": empty_g1_met["cll_mean"], "kl_regret_step8": empty_g1_met["kl_regret_mean"]},
            "Exact_GF3_30B_and_JointBayes_972B": {"acc_step8": exact_g1_b8["acc_mean"], "cll_step8": exact_g1_b8["cll_mean"], "kl_regret_step8": exact_g1_b8["kl_regret_mean"]},
        }

        arm_list = ("F16", "F0", "J16", "J0", "Matched_M11", "Hist_K_M11")
        for arm in arm_list:
            canon_results[arm] = {"per_seed": {}}
            g1_results[arm] = {"per_seed": {}}
            for sd in (20261204, 20261205):
                mod = models[arm][sd]
                if arm in ("F16", "F0", "J16", "J0"):
                    res_c = evaluate_seam_trajectory(mod, arr_canon, boundaries=tuple(range(0, 9)))
                    res_g = evaluate_seam_trajectory(mod, arr_g1, boundaries=(0, 4, 8))
                else:
                    res_c = evaluate_m11_trajectory(mod, arr_canon, boundaries=tuple(range(0, 9)))
                    res_g = evaluate_m11_trajectory(mod, arr_g1, boundaries=(0, 4, 8))

                eval_raw_probs[f"{arm}_s{sd}_canon"] = res_c["probs_by_b"]
                eval_raw_probs[f"{arm}_s{sd}_g1"] = res_g["probs_by_b"]

                step_curve = {}
                for st in range(0, 9):
                    m_st = _compute_metrics_vs_oracle(res_c["probs_by_b"][st], arr_canon["qy"], post_canon[st])
                    tel = res_c["telem_by_b"].get(st, {})
                    step_curve[str(st)] = {
                        "acc": m_st["acc_mean"],
                        "cll": m_st["cll_mean"],
                        "brier": m_st["brier_mean"],
                        "kl_regret": m_st["kl_regret_mean"],
                        "l1_oracle": m_st["l1_oracle_mean"],
                        **{k: round(float(v), 4) for k, v in tel.items()},
                    }
                mc4 = _compute_metrics_vs_oracle(res_c["probs_by_b"][4], arr_canon["qy"], post_canon[4])
                mc8 = _compute_metrics_vs_oracle(res_c["probs_by_b"][8], arr_canon["qy"], post_canon[8])
                canon_results[arm]["per_seed"][str(sd)] = {
                    "acc_step4": mc4["acc_mean"], "cll_step4": mc4["cll_mean"], "kl_regret_step4": mc4["kl_regret_mean"],
                    "acc_step8": mc8["acc_mean"], "cll_step8": mc8["cll_mean"], "brier_step8": mc8["brier_mean"], "kl_regret_step8": mc8["kl_regret_mean"],
                    "vs_empty_cll_gain_ci": paired_cluster_bootstrap(empty_canon_met["ep_cll"] - mc8["ep_cll"], arr_canon["rule_idx"], seed=sd),
                    "vs_empty_acc_gain_ci": paired_cluster_bootstrap(mc8["ep_acc"] - empty_canon_met["ep_acc"], arr_canon["rule_idx"], seed=sd + 1),
                    "steps": step_curve,
                }

                mg8 = _compute_metrics_vs_oracle(res_g["probs_by_b"][8], arr_g1["qy"], post_g1[8])
                g1_results[arm]["per_seed"][str(sd)] = {
                    "acc_step8": mg8["acc_mean"], "cll_step8": mg8["cll_mean"], "brier_step8": mg8["brier_mean"], "kl_regret_step8": mg8["kl_regret_mean"],
                    "vs_empty_cll_gain_orig_ci": paired_cluster_bootstrap(empty_g1_met["ep_cll"] - mg8["ep_cll"], arr_g1["orig_rule_idx"], seed=sd + 2),
                    "vs_empty_cll_gain_trans_ci": paired_cluster_bootstrap(empty_g1_met["ep_cll"] - mg8["ep_cll"], arr_g1["rule_idx"], seed=sd + 3),
                }

            # 2-seed summary + matched bootstrap contrasts vs Matched_M11 on canon & G1
            canon_results[arm]["two_seed_mean"] = _aggregate_two_seeds(
                {int(s): canon_results[arm]["per_seed"][str(s)] for s in (20261204, 20261205)},
                ("acc_step4", "cll_step4", "kl_regret_step4", "acc_step8", "cll_step8", "brier_step8", "kl_regret_step8"),
            )
            g1_results[arm]["two_seed_mean"] = _aggregate_two_seeds(
                {int(s): g1_results[arm]["per_seed"][str(s)] for s in (20261204, 20261205)},
                ("acc_step8", "cll_step8", "brier_step8", "kl_regret_step8"),
            )

        # Direct paired contrasts against Matched_M11 (plus F16 vs F0, J16 vs J0, J16 vs F16) on Canon & G1
        paired_contrasts: Dict[str, Any] = {"canon_step8": {}, "canon_step4": {}, "g1_step8": {}}
        for sd in (20261204, 20261205):
            mm8 = _compute_metrics_vs_oracle(eval_raw_probs[f"Matched_M11_s{sd}_canon"][8], arr_canon["qy"], post_canon[8])
            mm4 = _compute_metrics_vs_oracle(eval_raw_probs[f"Matched_M11_s{sd}_canon"][4], arr_canon["qy"], post_canon[4])
            mmg8 = _compute_metrics_vs_oracle(eval_raw_probs[f"Matched_M11_s{sd}_g1"][8], arr_g1["qy"], post_g1[8])
            for arm in ("F16", "F0", "J16", "J0", "Hist_K_M11"):
                am8 = _compute_metrics_vs_oracle(eval_raw_probs[f"{arm}_s{sd}_canon"][8], arr_canon["qy"], post_canon[8])
                am4 = _compute_metrics_vs_oracle(eval_raw_probs[f"{arm}_s{sd}_canon"][4], arr_canon["qy"], post_canon[4])
                amg8 = _compute_metrics_vs_oracle(eval_raw_probs[f"{arm}_s{sd}_g1"][8], arr_g1["qy"], post_g1[8])
                paired_contrasts["canon_step8"][f"{arm}_minus_MatchedM11_s{sd}"] = {
                    "acc_diff_ci": paired_cluster_bootstrap(am8["ep_acc"] - mm8["ep_acc"], arr_canon["rule_idx"], seed=sd + 21),
                    "cll_diff_ci": paired_cluster_bootstrap(am8["ep_cll"] - mm8["ep_cll"], arr_canon["rule_idx"], seed=sd + 23),
                }
                paired_contrasts["canon_step4"][f"{arm}_minus_MatchedM11_s{sd}"] = {
                    "acc_diff_ci": paired_cluster_bootstrap(am4["ep_acc"] - mm4["ep_acc"], arr_canon["rule_idx"], seed=sd + 25),
                    "cll_diff_ci": paired_cluster_bootstrap(am4["ep_cll"] - mm4["ep_cll"], arr_canon["rule_idx"], seed=sd + 27),
                }
                paired_contrasts["g1_step8"][f"{arm}_minus_MatchedM11_s{sd}"] = {
                    "cll_diff_orig_ci": paired_cluster_bootstrap(amg8["ep_cll"] - mmg8["ep_cll"], arr_g1["orig_rule_idx"], seed=sd + 31),
                    "cll_diff_trans_ci": paired_cluster_bootstrap(amg8["ep_cll"] - mmg8["ep_cll"], arr_g1["rule_idx"], seed=sd + 33),
                }
            for pair_name, lhs, rhs in (("F16_minus_F0", "F16", "F0"), ("J16_minus_J0", "J16", "J0"), ("J16_minus_F16", "J16", "F16")):
                l8 = _compute_metrics_vs_oracle(eval_raw_probs[f"{lhs}_s{sd}_canon"][8], arr_canon["qy"], post_canon[8])
                r8 = _compute_metrics_vs_oracle(eval_raw_probs[f"{rhs}_s{sd}_canon"][8], arr_canon["qy"], post_canon[8])
                paired_contrasts["canon_step8"][f"{pair_name}_s{sd}"] = {
                    "acc_diff_ci": paired_cluster_bootstrap(l8["ep_acc"] - r8["ep_acc"], arr_canon["rule_idx"], seed=sd + 41),
                    "cll_diff_ci": paired_cluster_bootstrap(l8["ep_cll"] - r8["ep_cll"], arr_canon["rule_idx"], seed=sd + 43),
                }

        # ------------------------------------------------------------------
        # 2. Rank-Stratified Calibration & Unresolved-Query Diagnostics (PartialRank_162)
        # ------------------------------------------------------------------
        partial_rank_results: Dict[str, Any] = {}
        for arm in ("F16", "F0", "J16", "J0", "Matched_M11"):
            partial_rank_results[arm] = {}
            for r_t in (0, 1, 2, 3, 4, 5):
                pack = part_by_rank[r_t]
                s_len = len(pack["eps"][0]["supp_xy"])
                seed_stats = []
                for sd in (20261204, 20261205):
                    mod = models[arm][sd]
                    if arm in ("F16", "F0", "J16", "J0"):
                        res_r = evaluate_seam_trajectory(mod, pack["arr"], boundaries=(s_len,))
                    else:
                        res_r = evaluate_m11_trajectory(mod, pack["arr"], boundaries=(s_len,))
                    p_r = res_r["probs_by_b"][s_len]
                    po_r = pack["post"]
                    qy_r = pack["arr"]["qy"]
                    met_r = _compute_metrics_vs_oracle(p_r, qy_r, po_r)

                    det_mask = np.max(po_r, axis=-1) > 0.9999  # exact posterior == 1 on single answer
                    unr_mask = ~det_mask
                    det_acc = float(np.mean(np.argmax(p_r, axis=-1)[det_mask] == qy_r[det_mask])) if np.any(det_mask) else None
                    unr_acc = float(np.mean(np.argmax(p_r, axis=-1)[unr_mask] == qy_r[unr_mask])) if np.any(unr_mask) else None
                    unr_conf = float(np.mean(np.max(p_r, axis=-1)[unr_mask])) if np.any(unr_mask) else None
                    unr_kl = float(np.mean(np.sum(np.clip(po_r[unr_mask], 1e-12, 1.0) * (np.log(np.clip(po_r[unr_mask], 1e-12, 1.0)) - np.log(np.clip(p_r[unr_mask], 1e-12, 1.0))), axis=-1))) if np.any(unr_mask) else None
                    seed_stats.append({
                        "acc": met_r["acc_mean"],
                        "cll": met_r["cll_mean"],
                        "kl_regret": met_r["kl_regret_mean"],
                        "det_frac": round(float(np.mean(det_mask)), 4),
                        "det_acc": round(det_acc, 6) if det_acc is not None else None,
                        "unr_acc": round(unr_acc, 6) if unr_acc is not None else None,
                        "unr_mean_max_conf": round(unr_conf, 6) if unr_conf is not None else None,
                        "unr_kl_regret": round(unr_kl, 6) if unr_kl is not None else None,
                    })
                partial_rank_results[arm][f"rank_{r_t}"] = {
                    "support_len": s_len,
                    "mean_compat_rules": round(float(np.mean(pack["compat"])), 2),
                    "two_seed_mean": {
                        k: round(float(np.mean([s[k] for s in seed_stats])), 6) if seed_stats[0][k] is not None else None
                        for k in ("acc", "cll", "kl_regret", "det_frac", "det_acc", "unr_acc", "unr_mean_max_conf", "unr_kl_regret")
                    },
                }

        # ------------------------------------------------------------------
        # 3. Correlated Rank-4 Coupled Witness (Family J vs Family F vs Exact Bayes)
        # ------------------------------------------------------------------
        coupled_results: Dict[str, Any] = {}
        # Analytical factorized marginal over compatible rules on witness A & B
        # Exact oracle step 4 on q_corr (idx 0..3) and q_unr (idx 4..7)
        po4 = post_coupled[1]  # boundary index 1 -> step 4
        po8 = post_coupled[2]  # boundary index 2 -> step 8
        for arm in ("Exact_Joint_Bayes_243", "F16", "F0", "J16", "J0", "Matched_M11"):
            if arm == "Exact_Joint_Bayes_243":
                p_corr4, p_unr4 = po4[:, :4, :], po4[:, 4:, :]
                m_c4 = _compute_metrics_vs_oracle(p_corr4, arr_coupled["qy"][:, :4], po4[:, :4, :])
                m_u4 = _compute_metrics_vs_oracle(p_unr4, arr_coupled["qy"][:, 4:], po4[:, 4:, :])
                coupled_results[arm] = {
                    "step4_corr_acc": m_c4["acc_mean"], "step4_corr_cll": m_c4["cll_mean"], "step4_corr_kl": m_c4["kl_regret_mean"],
                    "step4_unr_acc": m_u4["acc_mean"], "step4_unr_cll": m_u4["cll_mean"], "step4_unr_kl": m_u4["kl_regret_mean"],
                }
                continue
            per_s = {}
            for sd in (20261204, 20261205):
                mod = models[arm][sd]
                if arm in ("F16", "F0", "J16", "J0"):
                    rc = evaluate_seam_trajectory(mod, arr_coupled, boundaries=(4, 8))
                else:
                    rc = evaluate_m11_trajectory(mod, arr_coupled, boundaries=(4, 8))
                p4 = rc["probs_by_b"][4]
                p8 = rc["probs_by_b"][8]
                m_c4 = _compute_metrics_vs_oracle(p4[:, :4, :], arr_coupled["qy"][:, :4], po4[:, :4, :])
                m_u4 = _compute_metrics_vs_oracle(p4[:, 4:, :], arr_coupled["qy"][:, 4:], po4[:, 4:, :])
                m_c8 = _compute_metrics_vs_oracle(p8[:, :4, :], arr_coupled["qy"][:, :4], po8[:, :4, :])
                per_s[sd] = {
                    "step4_corr_acc": m_c4["acc_mean"], "step4_corr_cll": m_c4["cll_mean"], "step4_corr_kl": m_c4["kl_regret_mean"],
                    "step4_unr_acc": m_u4["acc_mean"], "step4_unr_cll": m_u4["cll_mean"], "step4_unr_kl": m_u4["kl_regret_mean"],
                    "step8_corr_acc": m_c8["acc_mean"], "step8_corr_cll": m_c8["cll_mean"], "step8_corr_kl": m_c8["kl_regret_mean"],
                }
            coupled_results[arm] = {
                "per_seed": {str(k): v for k, v in per_s.items()},
                "two_seed_mean": _aggregate_two_seeds(per_s, tuple(per_s[20261204].keys())),
            }

        # ------------------------------------------------------------------
        # 4. Gate 08: Causal d Interventions (F16 & J16 on Canon + Secondary Pop_K / Pop_G)
        # ------------------------------------------------------------------
        gate08_canon: Dict[str, Any] = {}
        gate08_secondary_h1: Dict[str, Any] = {}
        for d_arm, z_arm in (("F16", "F0"), ("J16", "J0")):
            gate08_canon[d_arm] = {}
            gate08_secondary_h1[d_arm] = {}
            for sd in (20261204, 20261205):
                gate08_canon[d_arm][str(sd)] = run_gate08_interventions(
                    d_arm, models[d_arm][sd], models[z_arm][sd], arr_canon, post_canon[8], seed=sd
                )
                gate08_secondary_h1[d_arm][str(sd)] = {
                    "Pop_K_216": _eval_h1_res_vs_red(models[d_arm][sd], models[z_arm][sd], h1_pc["pop_K"], seed=sd),
                    "Pop_G_85": _eval_h1_res_vs_red(models[d_arm][sd], models[z_arm][sd], h1_pc["pop_G"], seed=sd + 1000),
                }

        # ------------------------------------------------------------------
        # 5. Gate 10: Explicit Serialization, Runtime Destruction, and Continuation Parity
        # ------------------------------------------------------------------
        arr_ser = _episodes_to_arrays(pop_canon[:24], max_supp=8)
        sx_ser = torch.from_numpy(arr_ser["sx_int"])
        sy_ser = torch.from_numpy(arr_ser["sy"])
        qx_ser = torch.from_numpy(arr_ser["qx_int"])
        gate10_ser: Dict[str, Any] = {}

        for arm, fam, dd in (("F16", "F", 16), ("F0", "F", 0), ("J16", "J", 16), ("J0", "J", 0)):
            sd = 20261204
            m_orig = models[arm][sd]
            ckpt_p = SEAM_CACHE_DIR / "checkpoints" / f"{arm}_s{sd}_u300.pt"
            op_sha = ckpt_hashes[f"{arm}_s{sd}"]
            with torch.no_grad():
                e4, d4 = m_orig.init_state(24)
                for t in range(4):
                    e4, d4, _ = m_orig.update_step(e4, d4, sx_ser[:, t, :], sy_ser[:, t])
                qp4_orig, _ = m_orig.query_pure(e4, qx_ser)
                # Serialize all 24 episodes
                e4_np, d4_np = e4.numpy(), d4.numpy()
                t_ser0 = time.perf_counter()
                blobs = [serialize_seam_state(e4_np[i], d4_np[i], seed_int=sd, op_sha256=op_sha) for i in range(24)]
                ser_ms = 1000.0 * (time.perf_counter() - t_ser0) / 24.0

                # Uninterrupted continuous steps 5..8 on original runtime
                ec, dc = e4.clone(), d4.clone()
                for t in range(4, 8):
                    ec, dc, _ = m_orig.update_step(ec, dc, sx_ser[:, t, :], sy_ser[:, t])
                qp8_cont, _ = m_orig.query_pure(ec, qx_ser)

                # Destroy reference, load brand-new runtime from disk, deserialize blobs, run steps 5..8!
                del m_orig
                m_new = SeamSeparatedOrgan(fam, dd, seed=sd)
                m_new.load_state_dict(torch.load(ckpt_p, map_location="cpu", weights_only=True))
                m_new.eval()
                t_des0 = time.perf_counter()
                dec = [deserialize_seam_state(b, expected_op_sha256=op_sha) for b in blobs]
                deser_ms = 1000.0 * (time.perf_counter() - t_des0) / 24.0
                e4_rest = torch.from_numpy(np.stack([x[0] for x in dec], axis=0))
                d4_rest = torch.from_numpy(np.stack([x[1] for x in dec], axis=0))
                qp4_rest, _ = m_new.query_pure(e4_rest, qx_ser)
                er, dr = e4_rest.clone(), d4_rest.clone()
                for t in range(4, 8):
                    er, dr, _ = m_new.update_step(er, dr, sx_ser[:, t, :], sy_ser[:, t])
                qp8_rest, _ = m_new.query_pure(er, qx_ser)

                max_e_err = float(torch.max(torch.abs(e4_rest - e4)).item())
                max_d_err = float(torch.max(torch.abs(d4_rest - d4)).item()) if dd > 0 else 0.0
                max_q4_err = float(torch.max(torch.abs(qp4_rest - qp4_orig)).item())
                max_q8_err = float(torch.max(torch.abs(qp8_rest - qp8_cont)).item())
                max_e8_err = float(torch.max(torch.abs(er - ec)).item())

                assert max_e_err == 0.0 and max_d_err == 0.0
                assert max_q4_err <= 1e-6 and max_q8_err <= 1e-6

                gate10_ser[arm] = {
                    "packet_bytes": len(blobs[0]),
                    "e_dim": m_new.e_dim,
                    "d_dim": m_new.d_dim,
                    "max_e4_restore_abs_err": max_e_err,
                    "max_d4_restore_abs_err": max_d_err,
                    "max_step4_query_prob_diff": max_q4_err,
                    "max_step8_continuation_prob_diff": max_q8_err,
                    "max_step8_e_diff": max_e8_err,
                    "serialize_ms_per_ep": round(ser_ms, 5),
                    "deserialize_ms_per_ep": round(deser_ms, 5),
                    "restoration_parity_pass": True,
                }
                models[arm][sd] = m_new  # restore clean reference

        # ------------------------------------------------------------------
        # 6. Gate 12: Complete Lifecycle Economics
        # ------------------------------------------------------------------
        # Measure external validator accounting bytes after 8 valid events + 16-query latency per ep
        ev_val = ExternalEventValidator()
        for t in range(8):
            ev = ExperienceEvent(
                operand_x=tuple(int(v) for v in arr_ser["sx_int"][0, t]),
                feedback_y=int(arr_ser["sy"][0, t]),
                authority="AUTHORIZED_PUBLIC_FB",
                context_id=0,
                event_seq_id=t + 1,
            )
            ok, _ = ev_val.validate(ev)
            assert ok
        validator_8events_bytes = ev_val.accounting_bytes()

        econ_rows: Dict[str, Any] = {}
        for arm in ("F16", "F0", "J16", "J0", "Matched_M11"):
            sd = 20261204
            mod = models[arm][sd]
            ckpt_p = SEAM_CACHE_DIR / "checkpoints" / f"{arm}_s{sd}_u300.pt"
            t_run0 = time.perf_counter()
            if arm in ("F16", "F0", "J16", "J0"):
                _ = evaluate_seam_trajectory(mod, arr_ser, boundaries=(8,))
                dormant_b = gate10_ser[arm]["packet_bytes"]
                active_b = 4 * (mod.e_dim + mod.d_dim)
            else:
                _ = evaluate_m11_trajectory(mod, arr_ser, boundaries=(8,))
                dormant_b = 1024 + 256  # P_blocks + h (M excluded or +384 full runtime)
                active_b = 1024 + 256 + 384
            run_ms_per_ep = 1000.0 * (time.perf_counter() - t_run0) / 24.0
            econ_rows[arm] = {
                "trainable_params": sum(p.numel() for p in mod.parameters() if p.requires_grad),
                "operator_ckpt_bytes": int(ckpt_p.stat().st_size),
                "dormant_packet_bytes": dormant_b,
                "active_state_bytes": active_b,
                "external_validator_8ev_bytes": validator_8events_bytes,
                "runtime_8steps_16qry_ms_per_ep": round(run_ms_per_ep, 4),
                "canon_step8_2seed_acc": canon_results[arm]["two_seed_mean"]["acc_step8"],
                "canon_step8_2seed_cll": canon_results[arm]["two_seed_mean"]["cll_step8"],
                "canon_step8_2seed_kl_regret": canon_results[arm]["two_seed_mean"]["kl_regret_step8"],
            }
        econ_rows["Exact_GF3_30B"] = {
            "trainable_params": 0,
            "operator_ckpt_bytes": 0,
            "dormant_packet_bytes": 30,
            "active_state_bytes": 30,
            "external_validator_8ev_bytes": 0,
            "canon_step8_2seed_acc": exact_canon_b8["acc_mean"],
            "canon_step8_2seed_cll": exact_canon_b8["cll_mean"],
            "canon_step8_2seed_kl_regret": exact_canon_b8["kl_regret_mean"],
        }
        econ_rows["Exact_Joint_Bayes_972B"] = {
            "trainable_params": 0,
            "operator_ckpt_bytes": 0,
            "dormant_packet_bytes": 972,
            "active_state_bytes": 972,
            "external_validator_8ev_bytes": 0,
            "canon_step8_2seed_acc": exact_canon_b8["acc_mean"],
            "canon_step8_2seed_cll": exact_canon_b8["cll_mean"],
            "canon_step8_2seed_kl_regret": exact_canon_b8["kl_regret_mean"],
        }

        led = wd.finish(status="succeeded")

        results_doc = {
            "run_id": "FPI-SEAM-01-ACQ-V01",
            "status": "COMPLETED",
            "dev_confirm_54_touched": False,
            "checkpoint_sha256": ckpt_hashes,
            "population_canon_full_108": canon_results,
            "population_coord_g1_108": g1_results,
            "paired_contrasts": paired_contrasts,
            "partial_rank_stratified_162": partial_rank_results,
            "coupled_witness_ab_54": coupled_results,
            "gate08_d_causality_canon": gate08_canon,
            "gate08_secondary_h1_pop_k_g": gate08_secondary_h1,
            "gate10_serialization_parity": gate10_ser,
            "gate12_lifecycle_economics": econ_rows,
            "ledger_entry": led,
        }
        # Compact JSON (< 2 MiB!)
        out_json = EXP_SEAM_DIR / "NATIVE-ACQUISITION-MATCHED-RESULTS.json"
        out_json.write_text(json.dumps(results_doc, separators=(",", ":")), encoding="utf-8")
        json_sz = out_json.stat().st_size
        assert json_sz < 2 * 1024 * 1024, f"JSON too large: {json_sz}"

        with open(SEAM_CACHE_DIR / "eval_raw_cache.pkl", "wb") as fh:
            pickle.dump({
                "eval_raw_probs": eval_raw_probs,
                "post_canon": post_canon,
                "post_g1": post_g1,
                "post_coupled": post_coupled,
                "ckpt_hashes": ckpt_hashes,
            }, fh, protocol=pickle.HIGHEST_PROTOCOL)

        summary_print = {
            "json_bytes": json_sz,
            "canon_two_seed": {a: canon_results[a]["two_seed_mean"] for a in arm_list},
            "exact_canon_b8": canon_results["Exact_GF3_30B_and_JointBayes_972B"],
            "coupled_corr_step4": {a: coupled_results[a]["two_seed_mean"] if "two_seed_mean" in coupled_results[a] else coupled_results[a] for a in ("Exact_Joint_Bayes_243", "F16", "J16", "Matched_M11")},
            "cum_cpu_s": led["cum_cpu_s"],
        }
        print("FPI-SEAM-01 GATES 07-12 EVAL PASS:", json.dumps(summary_print, indent=2))
    except Exception as exc:
        wd.finish(status="failed", error_msg=str(exc))
        raise


if __name__ == "__main__":
    main()
