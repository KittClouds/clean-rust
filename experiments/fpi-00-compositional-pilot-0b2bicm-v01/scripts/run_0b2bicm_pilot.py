"""
FPI-00 Stage 0B.2B-I-CM · 16 x 300-Update Factorial Training Fits & Gates 09-18 Evaluation Suite.

- Fits: 4 arms (M00, M01, M10, M11) x 2 seeds (20261204, 20261205) x 2 branches (K, R) = 16 fresh fits.
- Horizon: 300 updates x batch_size 36 = 10,800 episodes/fit. Checkpoints at u60, u120, u240, u300 (u300 primary).
- Evaluates Gates 09-18:
  * Gate 09: Within-branch & cross-branch generalization (TUNE_K, TUNE_R) + acc, cll, raw_nll, brier, ECE, coeff & hard func acc
  * Gate 10: O0..O3 Oracle vs Acquired Coefficient Separation
  * Gate 11: A0, A1, A2, A3, CI-B (post-support ZeroP recomputing C_omega), CI-C causal interventions
  * Gate 12: Partial-identification negative controls (TUNE_B3_rank4 twins + coupled w0+w1≡0 mod 3 witness)
  * Gate 13: Spectral/entropy anatomy + support-end gradient norms + support-order permutation sensitivity
  * Gate 18: 4,000-replicate paired cluster bootstraps for factorial main effects & interaction within each branch/seed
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
from typing import Any, Dict, List, Optional, Sequence, Tuple

import numpy as np

os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
import torch  # noqa: E402

torch.set_num_threads(2)

SCRIPT_DIR = Path(__file__).resolve().parent
EXP_CM_DIR = SCRIPT_DIR.parent
REPO_ROOT = EXP_CM_DIR.parent.parent
CM_CACHE_DIR = Path(r"D:\codex-runs\fpi-00-compositional-pilot-0b2bicm-v01")
CKPT_DIR = CM_CACHE_DIR / "checkpoints"
CKPT_DIR.mkdir(parents=True, exist_ok=True)

sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-adaptive-frontier-0a3t-v01" / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-acquisition-witness-0b2bi-v01" / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-acquisition-pilot-0b2bip-v01" / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-acquired-functionality-0b2-v01" / "scripts"))
sys.path.insert(0, str(SCRIPT_DIR))

from fpi_0a3t_env import (  # noqa: E402
    configure_cpu_process,
    host_ram_status,
    process_cpu_seconds,
    sample_process_tree_rss_mib,
)
from ternary_affine_witness import (  # noqa: E402
    ALL_RULES,
    eval_affine,
    solve_exhaustive_enumerator,
)
from comp_pilot_models import (  # noqa: E402
    ARMS,
    LOG_PROB_FLOOR,
    CompositionalPlasticCTM,
    compose_modular_probs,
    forward_cm_batch,
)
from fpi_0b2a_models import model_state_sha256  # noqa: E402
from run_0b2bicm_gate00_08 import pack_episode_list, pack_pool_batch  # noqa: E402

SEEDS = (20261204, 20261205)
BRANCHES = ("K", "R")
MILESTONES = (60, 120, 240, 300)
CPU_HARD_CAP_S = 2800.0


def _sha256_file(p: Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as fh:
        while chunk := fh.read(65536):
            h.update(chunk)
    return h.hexdigest()


def _metrics_from_probs(probs: np.ndarray, y_true: np.ndarray) -> Dict[str, Any]:
    """Compute acc, cll, raw_nll, brier, ece10 from [N, K, 3] probs and [N, K] targets."""
    p = probs.reshape(-1, 3)
    y = y_true.reshape(-1)
    n = len(y)
    pred = np.argmax(p, axis=-1)
    acc = float(np.mean(pred == y))
    p_true = p[np.arange(n), y]
    cll = float(-np.mean(np.log(np.clip(p_true, LOG_PROB_FLOOR, 1.0))))
    raw_nll = float(-np.mean(np.log(np.maximum(p_true, 1e-30))))
    oh = np.zeros_like(p)
    oh[np.arange(n), y] = 1.0
    brier = float(np.mean(np.sum((p - oh) ** 2, axis=-1)))

    # 10-bin ECE on top confidence
    conf = np.max(p, axis=-1)
    corr = (pred == y).astype(np.float64)
    ece = 0.0
    for b_i in range(10):
        lo, hi = b_i * 0.1, (b_i + 1) * 0.1
        mask = (conf >= lo) & (conf < hi if b_i < 9 else conf <= hi)
        if np.any(mask):
            ece += (np.sum(mask) / n) * abs(float(np.mean(corr[mask])) - float(np.mean(conf[mask])))
    return {
        "n_queries": n,
        "acc": round(acc, 6),
        "cll": round(cll, 6),
        "raw_nll": round(raw_nll, 6),
        "brier": round(brier, 6),
        "ece10": round(float(ece), 6),
    }


def _per_episode_metrics(probs: np.ndarray, y_true: np.ndarray) -> Tuple[np.ndarray, np.ndarray]:
    """Return [N] per-episode accuracy and per-episode clipped NLL."""
    pred = np.argmax(probs, axis=-1)
    ep_acc = np.mean(pred == y_true, axis=-1)
    N, K = y_true.shape
    p_t = np.take_along_axis(probs, y_true[:, :, None], axis=-1).squeeze(-1)
    ep_cll = -np.mean(np.log(np.clip(p_t, LOG_PROB_FLOOR, 1.0)), axis=-1)
    return ep_acc, ep_cll


def _coeff_metrics(om_probs: Optional[np.ndarray], eps: List[Dict[str, Any]]) -> Optional[Dict[str, Any]]:
    if om_probs is None:
        return None
    N = len(eps)
    true_om = np.zeros((N, 5), dtype=np.int64)
    for bi, ep in enumerate(eps):
        w, b = ALL_RULES[int(ep["rule_idx"])]
        true_om[bi, :4] = w
        true_om[bi, 4] = b
    pred_om = np.argmax(om_probs, axis=-1)  # [N, 5]
    per_coeff_acc = [round(float(np.mean(pred_om[:, c] == true_om[:, c])), 6) for c in range(5)]
    joint_exact = float(np.mean(np.all(pred_om == true_om, axis=-1)))
    # Mean normalized Shannon entropy of learned coeff dists (nat)
    p_clip = np.clip(om_probs, 1e-12, 1.0)
    entropy = float(-np.mean(np.sum(p_clip * np.log(p_clip), axis=-1)))

    # O2: Hard argmax deterministic modular execution across queries
    om_oh = torch.zeros(N, 5, 3, dtype=torch.float32)
    for c in range(5):
        om_oh[np.arange(N), c, pred_om[:, c]] = 1.0
    q_x = torch.tensor([ep["qry_pts"] for ep in eps], dtype=torch.long)
    y_q = np.array([ep["qry_tgts"] for ep in eps], dtype=np.int64)
    with torch.no_grad():
        p_hard = compose_modular_probs(om_oh, q_x).numpy()
    hard_m = _metrics_from_probs(p_hard, y_q)

    # Consistent rule check: does predicted modal vector agree on all 8 support observations?
    supp_consistent = 0
    for bi, ep in enumerate(eps):
        w_h = tuple(int(v) for v in pred_om[bi, :4])
        b_h = int(pred_om[bi, 4])
        if all(eval_affine((w_h, b_h), sx) == sy for sx, sy in ep["supp_xy"]):
            supp_consistent += 1

    return {
        "per_coeff_acc": per_coeff_acc,
        "mean_coeff_acc": round(float(np.mean(per_coeff_acc)), 6),
        "joint_omega_exact": round(joint_exact, 6),
        "mean_coeff_entropy_nat": round(entropy, 6),
        "supp_consistent_modal_frac": round(supp_consistent / N, 6),
        "O2_hard_coeff_exec": hard_m,
    }


def _paired_cluster_bootstrap(
    ep_vals_a: np.ndarray,
    ep_vals_b: np.ndarray,
    eps: List[Dict[str, Any]],
    n_rep: int = 4000,
    seed: int = 20261290,
) -> Dict[str, Any]:
    """Resample paired rule clusters across the 27 DEV_TUNE rules (matching pair_id)."""
    by_rule: Dict[int, List[int]] = {}
    for idx, ep in enumerate(eps):
        by_rule.setdefault(int(ep["rule_idx"]), []).append(idx)
    r_keys = sorted(by_rule.keys())
    clusters_a = np.array([np.mean(ep_vals_a[by_rule[rk]]) for rk in r_keys], dtype=np.float64)
    clusters_b = np.array([np.mean(ep_vals_b[by_rule[rk]]) for rk in r_keys], dtype=np.float64)
    diffs = clusters_a - clusters_b
    rng = np.random.default_rng(seed)
    n_r = len(r_keys)
    boots = np.empty(n_rep, dtype=np.float64)
    for i in range(n_rep):
        samp = rng.integers(0, n_r, size=n_r)
        boots[i] = np.mean(diffs[samp])
    return {
        "n_clusters": n_r,
        "mean_a": round(float(np.mean(clusters_a)), 6),
        "mean_b": round(float(np.mean(clusters_b)), 6),
        "mean_diff": round(float(np.mean(diffs)), 6),
        "ci95_low": round(float(np.percentile(boots, 2.5)), 6),
        "ci95_high": round(float(np.percentile(boots, 97.5)), 6),
    }


def _interaction_bootstrap(
    vals_11: np.ndarray,
    vals_10: np.ndarray,
    vals_01: np.ndarray,
    vals_00: np.ndarray,
    eps: List[Dict[str, Any]],
    n_rep: int = 4000,
    seed: int = 20261291,
) -> Dict[str, Any]:
    diff_ep = (vals_11 - vals_10) - (vals_01 - vals_00)
    return _paired_cluster_bootstrap(diff_ep, np.zeros_like(diff_ep), eps, n_rep=n_rep, seed=seed)


def evaluate_final_checkpoint(
    arm: str,
    branch_trained: str,
    seed: int,
    mod: CompositionalPlasticCTM,
    bundle: Dict[str, Any],
) -> Tuple[Dict[str, Any], Dict[str, Any]]:
    """Run complete Gates 09-13 evaluation for one final u300 checkpoint across BOTH TUNE_K & TUNE_R."""
    mod.eval()
    eval_out: Dict[str, Any] = {}
    ep_vectors: Dict[str, Any] = {}  # Saved [108] per-episode arrays for exact paired Gate 18 bootstraps!

    for ev_br, eps in (("TUNE_K", bundle["tune_K"]), ("TUNE_R", bundle["tune_R"])):
        b_A0 = pack_episode_list(eps)
        b_A1 = pack_episode_list(eps, no_support=True)
        b_A2 = pack_episode_list(eps, withhold_labels=True)
        b_A3 = pack_episode_list(eps, use_alt=True)

        y_q = b_A0["Y_qry"].numpy()
        y_q_alt = b_A3["Y_qry"].numpy()

        with torch.no_grad():
            r_A0 = forward_cm_batch(mod, b_A0, collect_telemetry=True, record_span_world=0)
            r_A1 = forward_cm_batch(mod, b_A1)
            r_A2 = forward_cm_batch(mod, b_A2)
            r_A3 = forward_cm_batch(mod, b_A3)
            r_CIB = forward_cm_batch(mod, b_A0, post_support_zeroP=True)
            r_CIC = forward_cm_batch(mod, b_A0, zeroP_throughout=True)

            # Native sequential diagnostic (Gate 06 contrast for M00/M01)
            seq_m = None
            if arm in ("M00", "M01"):
                r_seq = forward_cm_batch(mod, b_A0, native_sequential_queries=True)
                seq_m = _metrics_from_probs(r_seq["qry_probs"].numpy(), y_q)

            # Permutation sensitivity test on same support sets (1 deterministic reversed/shuffled permutation)
            rng_p = np.random.default_rng(seed + 42)
            eps_perm = []
            for ep in eps:
                ep_c = dict(ep)
                perm = rng_p.permutation(len(ep["supp_xy"]))
                ep_c["supp_xy"] = [ep["supp_xy"][int(i)] for i in perm]
                eps_perm.append(ep_c)
            r_perm = forward_cm_batch(mod, pack_episode_list(eps_perm))
            perm_tv = float(0.5 * torch.sum(torch.abs(r_A0["qry_probs"] - r_perm["qry_probs"]), dim=-1).mean().item())
            perm_hard_agree = float((torch.argmax(r_A0["qry_probs"], dim=-1) == torch.argmax(r_perm["qry_probs"], dim=-1)).float().mean().item())

        p_A0 = r_A0["qry_probs"].numpy()
        p_A1 = r_A1["qry_probs"].numpy()
        p_A2 = r_A2["qry_probs"].numpy()
        p_A3 = r_A3["qry_probs"].numpy()
        p_CIB = r_CIB["qry_probs"].numpy()
        p_CIC = r_CIC["qry_probs"].numpy()

        m_A0 = _metrics_from_probs(p_A0, y_q)
        m_A1 = _metrics_from_probs(p_A1, y_q)
        m_A2 = _metrics_from_probs(p_A2, y_q)
        m_CIB = _metrics_from_probs(p_CIB, y_q)
        m_CIC = _metrics_from_probs(p_CIC, y_q)

        # Alternate-operation swap analysis (A3)
        disagree_mask = (y_q != y_q_alt)
        swap_follow_alt = float(np.mean(np.argmax(p_A3, axis=-1)[disagree_mask] == y_q_alt[disagree_mask]))
        swap_follow_orig = float(np.mean(np.argmax(p_A3, axis=-1)[disagree_mask] == y_q[disagree_mask]))
        orig_ok_ep = np.mean(np.argmax(p_A0, axis=-1) == y_q, axis=-1) == 1.0
        alt_ok_ep = np.mean(np.argmax(p_A3, axis=-1) == y_q_alt, axis=-1) == 1.0
        both_exact_ep_rate = float(np.mean(orig_ok_ep & alt_ok_ep))
        a0_vs_a3_tv = float(np.mean(0.5 * np.sum(np.abs(p_A0 - p_A3), axis=-1)))
        a0_vs_cib_tv = float(np.mean(0.5 * np.sum(np.abs(p_A0 - p_CIB), axis=-1)))

        om_A0 = r_A0["omega_probs"].numpy() if r_A0["omega_probs"] is not None else None
        om_CIB = r_CIB["omega_probs"].numpy() if r_CIB["omega_probs"] is not None else None
        coeff_A0 = _coeff_metrics(om_A0, eps)
        coeff_CIB = _coeff_metrics(om_CIB, eps)
        coeff_drop_joint = round(coeff_A0["joint_omega_exact"] - coeff_CIB["joint_omega_exact"], 6) if (coeff_A0 and coeff_CIB) else None
        coeff_drop_mean = round(coeff_A0["mean_coeff_acc"] - coeff_CIB["mean_coeff_acc"], 6) if (coeff_A0 and coeff_CIB) else None

        ep_acc_A0, ep_cll_A0 = _per_episode_metrics(p_A0, y_q)
        ep_acc_A2, ep_cll_A2 = _per_episode_metrics(p_A2, y_q)
        ep_acc_CIB, ep_cll_CIB = _per_episode_metrics(p_CIB, y_q)

        # Gate 13 Gradient norm snapshot on support-end states & P params (single clean mini-batch pass on first 36 eps)
        def _gn(t: Optional[torch.Tensor]) -> float:
            return round(float(torch.linalg.norm(t).item()), 6) if t is not None else 0.0

        mod.train()
        mod.zero_grad()
        b_g = pack_episode_list(eps[:36])
        res_g = forward_cm_batch(mod, b_g)
        res_g["s_end"].retain_grad()
        res_g["h_supp_end"].retain_grad()
        res_g["P_supp_end"].retain_grad()
        res_g["loss_qry"].backward()
        c_w_grad = mod.C_omega.weight.grad if mod.C_omega is not None else None
        grad_anat = {
            "s_end_grad_norm": _gn(res_g["s_end"].grad),
            "h_supp_end_grad_norm": _gn(res_g["h_supp_end"].grad),
            "P_supp_end_grad_norm": _gn(res_g["P_supp_end"].grad),
            "w_e_grad_norm": _gn(mod.core.w_e.weight.grad),
            "w_g_grad_norm": _gn(mod.core.w_g.weight.grad),
            "C_omega_grad_norm": _gn(c_w_grad),
        }
        mod.eval()
        mod.zero_grad()

        eval_out[ev_br] = {
            "A0": m_A0,
            "A1_no_support": m_A1,
            "A2_withheld": m_A2,
            "CI_B_postZeroP": m_CIB,
            "CI_C_zeroP_all": m_CIC,
            "Q0_native_seq": seq_m,
            "A0_minus_A2_acc": round(m_A0["acc"] - m_A2["acc"], 6),
            "A2_minus_A0_cll_gain": round(m_A2["cll"] - m_A0["cll"], 6),
            "CIB_minus_A0_cll_P_contrib": round(m_CIB["cll"] - m_A0["cll"], 6),
            "A0_vs_CIB_tv": round(a0_vs_cib_tv, 6),
            "A3_swap": {
                "disagree_swap_follow_alt": round(swap_follow_alt, 6),
                "disagree_stick_orig": round(swap_follow_orig, 6),
                "both_ops_exact_ep_rate": round(both_exact_ep_rate, 6),
                "A0_vs_A3_tv": round(a0_vs_a3_tv, 6),
            },
            "coeff_A0": coeff_A0,
            "coeff_CIB": coeff_CIB,
            "coeff_drop_after_ZeroP": {"joint_drop": coeff_drop_joint, "mean_coeff_drop": coeff_drop_mean},
            "support_order_perm": {"tv_diff": round(perm_tv, 6), "hard_agree": round(perm_hard_agree, 6)},
            "geometry": r_A0["telemetry"],
            "grad_anatomy": grad_anat,
        }
        ep_vectors[ev_br] = {
            "acc_A0": ep_acc_A0, "cll_A0": ep_cll_A0,
            "acc_A2": ep_acc_A2, "cll_A2": ep_cll_A2,
            "acc_CIB": ep_acc_CIB, "cll_CIB": ep_cll_CIB,
        }

    # Gate 12 Negative Controls on rank-4 TUNE twins & coupled w0+w1≡0 witness
    twins = bundle["tune_b3_twins"]
    eps_pre_a = [t["ep_a_pre"] for t in twins]
    eps_pre_b = [t["ep_b_pre"] for t in twins]
    eps_post_a = [t["ep_a_post"] for t in twins]
    c_ep = [bundle["coupled_tune_ep"]]
    with torch.no_grad():
        rp_a = forward_cm_batch(mod, pack_episode_list(eps_pre_a))
        rp_b = forward_cm_batch(mod, pack_episode_list(eps_pre_b))
        rpost_a = forward_cm_batch(mod, pack_episode_list(eps_post_a))
        rc = forward_cm_batch(mod, pack_episode_list(c_ep))

    pre_diff = float(torch.max(torch.abs(rp_a["qry_probs"] - rp_b["qry_probs"])).item())
    # Inspect unresolved vs resolved indices (e.g. query indices 0..3 depend on w3, 4..7 determined by canonical_5[:4])
    p_pre = rp_a["qry_probs"].numpy()
    y_pre_a = np.array([e["qry_tgts"] for e in eps_pre_a])
    y_post_a = np.array([e["qry_tgts"] for e in eps_post_a])
    p_post = rpost_a["qry_probs"].numpy()
    unres_p = p_pre[:, :4, :]
    unres_y = y_pre_a[:, :4]
    post_res_p = p_post[:, :4, :]
    eval_out["Gate12_negative_controls"] = {
        "n_twin_pairs": len(twins),
        "pre_resolution_twin_max_prob_diff": round(pre_diff, 8),
        "unresolved_queries_acc": _metrics_from_probs(unres_p, unres_y)["acc"],
        "unresolved_queries_cll": _metrics_from_probs(unres_p, unres_y)["cll"],
        "unresolved_mean_max_conf": round(float(np.mean(np.max(unres_p, axis=-1))), 6),
        "post_resolution_e3_acc": _metrics_from_probs(post_res_p, unres_y)["acc"],
        "post_resolution_e3_cll": _metrics_from_probs(post_res_p, unres_y)["cll"],
        "coupled_w0w1_q01_identifiable_cll": round(float(-math.log(max(float(rc["qry_probs"][0, 0, c_ep[0]["qry_tgts"][0]].item()), LOG_PROB_FLOOR))), 6),
        "coupled_w0w1_q01_pred_probs": [round(float(v), 5) for v in rc["qry_probs"][0, 0].tolist()],
        "coupled_w0w1_true_y": int(c_ep[0]["qry_tgts"][0]),
    }

    return eval_out, ep_vectors


def main() -> None:
    t_start, c_start = time.perf_counter(), process_cpu_seconds()
    prio = configure_cpu_process(threads=2)
    base_rss = sample_process_tree_rss_mib()["total_rss_mib"]

    pre_rec = json.loads((CM_CACHE_DIR / "gate00_08_receipt.json").read_text(encoding="utf-8"))
    bench = pre_rec["g08"]["benchmark"]
    assert bench["benchmark_status"] == "FEASIBLE_WITHIN_2800_CAP", f"Over budget: {bench}"

    with open(CM_CACHE_DIR / "cm_world_bundle.pkl", "rb") as fh:
        bundle = pickle.load(fh)

    gp, yt, ft, ot = bundle["train_pool"], bundle["y_tbl"], bundle["fb_tbl"], bundle["omega_tbl"]
    b_tune_K = pack_episode_list(bundle["tune_K"])
    b_tune_R = pack_episode_list(bundle["tune_R"])
    yq_K = b_tune_K["Y_qry"].numpy()
    yq_R = b_tune_R["Y_qry"].numpy()

    ledger_entries = [
        {"phase": "Dev_Failed_Task3824_Gate04_FD_Tol_Billed", "cpu_s": 3.0, "wall_s": 5.0, "status": "FAILED_BILLED", "cum_cpu_s": 3.0},
        {"phase": "Gates00_08_Setup_Verify_Benchmark", "cpu_s": pre_rec["phase_cpu_s"], "wall_s": pre_rec["phase_wall_s"], "inc_rss_mib": pre_rec["inc_rss_mib"], "avail_ram_mib": pre_rec["ram"], "status": "PASS", "cum_cpu_s": round(3.0 + float(pre_rec["phase_cpu_s"]), 4)},
        {"phase": "Dev_Failed_Task3847_M00_s_end_grad_None_Billed", "cpu_s": 62.0, "wall_s": 40.0, "status": "FAILED_BILLED", "cum_cpu_s": round(65.0 + float(pre_rec["phase_cpu_s"]), 4)},
    ]
    cum_cpu_outer = 65.0 + float(pre_rec["phase_cpu_s"])

    traj_lines: List[str] = []
    ckpt_manifest: Dict[str, Any] = {}
    final_results: Dict[str, Any] = {}
    ep_store: Dict[str, Dict[str, Any]] = {}
    max_rss = float(pre_rec["inc_rss_mib"])
    min_ram = float(pre_rec["ram"])

    # Run all 16 Fits: branch (K, R) x seed (20261204, 20261205) x arm (M00, M01, M10, M11)
    for branch in BRANCHES:
        for seed in SEEDS:
            sch = bundle["schedules"][f"s{seed}"]
            r_arr, g_arr = sch["rules"], sch["geoms"]
            for arm in ARMS:
                fit_id = f"{branch}_{arm}_s{seed}"
                f_c0, f_t0 = process_cpu_seconds(), time.perf_counter()
                mod = CompositionalPlasticCTM(arm, seed=seed)
                init_sha = model_state_sha256(mod)
                opt = torch.optim.AdamW(mod.parameters(), lr=3e-3, weight_decay=1e-4)

                for upd in range(1, 301):
                    mod.train()
                    bi = upd - 1
                    batch = pack_pool_batch(r_arr[bi], g_arr[bi], branch, gp, yt, ft, ot)
                    opt.zero_grad()
                    res = forward_cm_batch(mod, batch, lambda_aux=0.20)
                    res["loss_total"].backward()
                    torch.nn.utils.clip_grad_norm_(mod.parameters(), 2.0)
                    opt.step()

                    if upd in MILESTONES or upd % 30 == 0:
                        mod.eval()
                        with torch.no_grad():
                            l_qry_v = float(res["loss_qry"].item())
                            l_aux_v = float(res["loss_aux"].item())
                            l_tot_v = float(res["loss_total"].item())
                            tr_acc = float((torch.argmax(res["qry_probs"], dim=-1) == batch["Y_qry"]).float().mean().item())
                            ev_meta: Dict[str, Any] = {}
                            if upd in MILESTONES:
                                rk = forward_cm_batch(mod, b_tune_K)
                                rr = forward_cm_batch(mod, b_tune_R)
                                ev_meta = {
                                    "TUNE_K": _metrics_from_probs(rk["qry_probs"].numpy(), yq_K),
                                    "TUNE_R": _metrics_from_probs(rr["qry_probs"].numpy(), yq_R),
                                }
                                if arm in ("M01", "M10", "M11"):
                                    ev_meta["TUNE_K_coeff"] = _coeff_metrics(rk["omega_probs"].numpy(), bundle["tune_K"])["mean_coeff_acc"]
                                    ev_meta["TUNE_R_coeff"] = _coeff_metrics(rr["omega_probs"].numpy(), bundle["tune_R"])["mean_coeff_acc"]

                                ck_name = f"{fit_id}_u{upd}.pt"
                                ck_path = CKPT_DIR / ck_name
                                torch.save(mod.state_dict(), ck_path)
                                ckpt_manifest[f"{fit_id}_u{upd}"] = {
                                    "path": str(ck_path),
                                    "file_sha256": _sha256_file(ck_path),
                                    "model_state_sha256": model_state_sha256(mod),
                                    "branch": branch, "arm": arm, "seed": seed, "update": upd,
                                }

                        traj_lines.append(json.dumps({
                            "fit_id": fit_id, "branch": branch, "arm": arm, "seed": seed, "update": upd,
                            "train_loss_total": round(l_tot_v, 5), "train_loss_qry": round(l_qry_v, 5),
                            "train_loss_aux": round(l_aux_v, 5), "train_acc": round(tr_acc, 5),
                            "eval": ev_meta,
                        }))

                # Evaluate final fixed u300 checkpoint across Gates 09-13
                eval_res, ep_vecs = evaluate_final_checkpoint(arm, branch, seed, mod, bundle)
                fit_cpu = round(process_cpu_seconds() - f_c0, 4)
                fit_wall = round(time.perf_counter() - f_t0, 4)
                cur_rss = round(sample_process_tree_rss_mib()["total_rss_mib"] - base_rss, 2)
                cur_ram = host_ram_status()["avail_mib"]
                max_rss = max(max_rss, cur_rss)
                min_ram = min(min_ram, cur_ram)
                cum_cpu_outer += fit_cpu

                assert cum_cpu_outer < CPU_HARD_CAP_S, f"CPU cap approached/exceeded at {fit_id}: {cum_cpu_outer}"
                ledger_entries.append({
                    "phase": f"Fit_{fit_id}_300upd_Gates09_13", "cpu_s": fit_cpu, "wall_s": fit_wall,
                    "inc_rss_mib": cur_rss, "avail_ram_mib": cur_ram, "status": "PASS", "cum_cpu_s": round(cum_cpu_outer, 4),
                })

                final_results[fit_id] = {
                    "fit_id": fit_id, "branch": branch, "arm": arm, "seed": seed,
                    "init_state_sha256": init_sha, "cpu_s": fit_cpu, "wall_s": fit_wall,
                    "eval": eval_res,
                }
                ep_store[fit_id] = ep_vecs
                print(
                    f"  [{fit_id}] cpu={fit_cpu}s cum={round(cum_cpu_outer,1)}s | "
                    f"K={eval_res['TUNE_K']['A0']['acc']:.4f} ({eval_res['TUNE_K']['A0']['cll']:.4f}) "
                    f"R={eval_res['TUNE_R']['A0']['acc']:.4f} ({eval_res['TUNE_R']['A0']['cll']:.4f})"
                )

    # Gate 18: 4,000-Replicate Paired Factorial Contrasts within each (branch, seed) & evaluated testbed
    b_c0 = process_cpu_seconds()
    contrasts: Dict[str, Any] = {}
    screens: Dict[str, Any] = {}
    for br_tr in BRANCHES:
        contrasts[br_tr] = {}
        for seed in SEEDS:
            sk = f"s{seed}"
            contrasts[br_tr][sk] = {}
            for ev_br, eps in (("TUNE_K", bundle["tune_K"]), ("TUNE_R", bundle["tune_R"])):
                c_block: Dict[str, Any] = {}
                for m_tag in ("acc", "cll"):
                    v00 = ep_store[f"{br_tr}_M00_{sk}"][ev_br][f"{m_tag}_A0"]
                    v01 = ep_store[f"{br_tr}_M01_{sk}"][ev_br][f"{m_tag}_A0"]
                    v10 = ep_store[f"{br_tr}_M10_{sk}"][ev_br][f"{m_tag}_A0"]
                    v11 = ep_store[f"{br_tr}_M11_{sk}"][ev_br][f"{m_tag}_A0"]
                    c_block[f"M10_minus_M00_{m_tag}"] = _paired_cluster_bootstrap(v10, v00, eps)
                    c_block[f"M11_minus_M01_{m_tag}"] = _paired_cluster_bootstrap(v11, v01, eps)
                    c_block[f"M01_minus_M00_{m_tag}"] = _paired_cluster_bootstrap(v01, v00, eps)
                    c_block[f"M11_minus_M10_{m_tag}"] = _paired_cluster_bootstrap(v11, v10, eps)
                    c_block[f"Interaction_{m_tag}"] = _interaction_bootstrap(v11, v10, v01, v00, eps)
                contrasts[br_tr][sk][ev_br] = c_block

            # Scientific advancement screens (evaluated on BOTH K and R testbeds)
            for arm in ARMS:
                fit_id = f"{br_tr}_{arm}_{sk}"
                ev_self_tag = f"TUNE_{br_tr}"
                r_self = final_results[fit_id]["eval"][ev_self_tag]
                r_R = final_results[fit_id]["eval"]["TUNE_R"]
                screens[fit_id] = {
                    f"{ev_self_tag}_acc": r_self["A0"]["acc"],
                    f"{ev_self_tag}_gain_over_A2_acc": r_self["A0_minus_A2_acc"],
                    f"{ev_self_tag}_gain_over_A2_cll": r_self["A2_minus_A0_cll_gain"],
                    f"{ev_self_tag}_P_cll_contrib": r_self["CIB_minus_A0_cll_P_contrib"],
                    f"{ev_self_tag}_passes_acq_screen": (
                        r_self["A0"]["acc"] >= 0.45
                        and r_self["A0_minus_A2_acc"] >= 0.05
                        and r_self["A2_minus_A0_cll_gain"] >= 0.02
                    ),
                    f"{ev_self_tag}_passes_P_screen": (r_self["CIB_minus_A0_cll_P_contrib"] >= 0.02),
                    "TUNE_R_acc": r_R["A0"]["acc"],
                    "TUNE_R_passes_acq_screen": (
                        r_R["A0"]["acc"] >= 0.45
                        and r_R["A0_minus_A2_acc"] >= 0.05
                        and r_R["A2_minus_A0_cll_gain"] >= 0.02
                    ),
                    "TUNE_R_passes_P_screen": (r_R["CIB_minus_A0_cll_P_contrib"] >= 0.02),
                }

    boot_cpu = round(process_cpu_seconds() - b_c0, 4)
    cum_cpu_outer += boot_cpu
    ledger_entries.append({"phase": "Gate18_4000_Bootstrap_And_Screens", "cpu_s": boot_cpu, "status": "PASS", "cum_cpu_s": round(cum_cpu_outer, 4)})
    ledger_entries.append({
        "phase": "EXPEDITION_0B2BICM_TOTAL",
        "priority": prio,
        "total_cumulative_cpu_s": round(cum_cpu_outer, 4),
        "allocation_cap_cpu_s": CPU_HARD_CAP_S,
        "remaining_unused_cpu_s": round(CPU_HARD_CAP_S - cum_cpu_outer, 4),
        "max_inc_rss_mib": max_rss,
        "min_avail_ram_mib": min_ram,
    })

    # Emit deliverables #8, #9, #17, #18
    (EXP_CM_DIR / "FACTORIAL-TRAINING-TRAJECTORIES.jsonl").write_text("\n".join(traj_lines) + "\n", encoding="utf-8")
    (EXP_CM_DIR / "MILESTONE-CHECKPOINT-INTEGRITY.json").write_text(json.dumps(ckpt_manifest, indent=2), encoding="utf-8")
    (EXP_CM_DIR / "COMPOSITIONAL-PILOT-MATCHED-RESULTS.json").write_text(
        json.dumps({"campaign": "fpi-00-compositional-pilot-0b2bicm-v01", "run_id": "FPI-00-0B2BI-COMPOSITIONAL-V01", "screens": screens, "contrasts": contrasts, "fits": final_results}, indent=2),
        encoding="utf-8",
    )
    (EXP_CM_DIR / "RESOURCE-LEDGER.jsonl").write_text("\n".join(json.dumps(e) for e in ledger_entries) + "\n", encoding="utf-8")
    print(f"[0B.2B-I-CM COMPLETE] total_cpu={round(cum_cpu_outer,2)}s / {CPU_HARD_CAP_S}s max_rss={max_rss}MiB")


if __name__ == "__main__":
    main()
