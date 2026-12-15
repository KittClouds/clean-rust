"""
FPI-00 Stage 0B.2B-II-S · Gates 03-11 Functional Separation Suite:
  - Gate 03: Complete 2x2x2 state-separation factorial (S111, S001, S100, S010, S101, S011, S110, S000)
             with true contracted resets (h=0, M_payload=0, M_meta=-1.0, P=0), zero cached omega,
             and explicit interface boundary verification (S101==S111, S010==S000).
  - Gate 04: Clean-room P-only separation + deterministic replay parity + self-reattachment parity.
  - Gate 05: Specificity & norm/spectrum-preserving signed orthogonal permutation Sham controls,
             plus matched A2 (withheld labels) and ZeroP-throughout controls.
  - Gate 06-07: Operation extraction (C_omega recomputed per arm, inverse x-transport, 243-rule pushforward),
                and compact payload diagnostics: R-P (1,024 B), R-Soft (60 B), R-Hard (5 B).
  - Gate 08-09: 4,000-replicate rule-clustered bootstraps, h/P factorial complementarity,
                unconditional vs native-exact-success (7/18) conditional breakdown & cross-seed overlap.
  - Gate 10-11: Interface compatibility declarations & FIREFLY XVI lifecycle resource frontier.
"""
from __future__ import annotations

import json
import os
import pickle
import sys
import time
from collections import Counter
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

import numpy as np

os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
import torch  # noqa: E402

torch.set_num_threads(2)

SCRIPT_DIR = Path(__file__).resolve().parent
EXP_SEP_DIR = SCRIPT_DIR.parent
REPO_ROOT = EXP_SEP_DIR.parent.parent
EXP_CM_DIR = REPO_ROOT / "experiments" / "fpi-00-compositional-pilot-0b2bicm-v01"
EXP_BG_DIR = REPO_ROOT / "experiments" / "fpi-00-coordinate-bridge-0b2big-v01"
SEP_CACHE_DIR = Path(r"D:\codex-runs\fpi-00-functional-separation-0b2biis-v01")

sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-adaptive-frontier-0a3t-v01" / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-acquired-functionality-0b2-v01" / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-acquisition-witness-0b2bi-v01" / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-acquisition-pilot-0b2bip-v01" / "scripts"))
sys.path.insert(0, str(EXP_CM_DIR / "scripts"))
sys.path.insert(0, str(EXP_BG_DIR / "scripts"))
sys.path.insert(0, str(SCRIPT_DIR))

from fpi_0a3t_env import configure_cpu_process, process_cpu_seconds, sample_process_tree_rss_mib  # noqa: E402
from ternary_affine_witness import ALL_RULES, _RULE_TO_IDX, eval_affine, solve_gf3_gaussian  # noqa: E402
from comp_pilot_models import LOG_PROB_FLOOR, CompositionalPlasticCTM, compose_modular_probs  # noqa: E402
from run_0b2bicm_gate00_08 import pack_episode_list  # noqa: E402
from coord_bridge_adapter import inverse_coeffs_u_to_x, pushforward_factorized_243_probs, select_frame_lex_canonical  # noqa: E402
from sep_watchdog import PeriodicResourceWatchdog, SeparationResourceAbort  # noqa: E402

SEEDS = (20261204, 20261205)

# Complete 2x2x2 factorial truth table
FACTORIAL_ARMS: List[Tuple[str, bool, bool, bool, str]] = [
    ("S111", True, True, True, "Native (h+M+P)"),
    ("S001", False, False, True, "P-only (Reset h,M; Retain P)"),
    ("S100", True, False, False, "h-only (Retain h; Reset M,P)"),
    ("S010", False, True, False, "M-only (Reset h,P; Retain M)"),
    ("S101", True, False, True, "h+P (Retain h,P; Reset M)"),
    ("S011", False, True, True, "M+P (Reset h; Retain M,P)"),
    ("S110", True, True, False, "h+M (Retain h,M; Reset P)"),
    ("S000", False, False, False, "Empty state (Reset h,M,P)"),
]


class CleanSeparationRuntime:
    """
    Fresh contracted runtime container holding ONLY explicitly installed state tensors.
    Initializes all mutable components to their contracted initial values:
      h = 0.0, M_payload = 0.0, M_meta = -1.0, P_blocks = 0.0,
      tick = 0, handle_ledger = {}, consumed_handles = set(), omega_cache = None.
    """

    def __init__(self, N: int, width: int = 64) -> None:
        self.N = N
        self.h = torch.zeros(N, width, dtype=torch.float32)
        self.M_payload = torch.zeros(N, 8, 8, dtype=torch.float32)
        self.M_meta = torch.full((N, 8, 4), -1.0, dtype=torch.float32)
        self.P_blocks = torch.zeros(N, 2, 16, 16, dtype=torch.float32)
        self.tick = 0
        self.handle_ledger: Dict[str, Any] = {}
        self.consumed_handles: set[str] = set()
        self.omega_cache: Optional[torch.Tensor] = None

    def install_states(
        self,
        *,
        h: Optional[torch.Tensor] = None,
        M_payload: Optional[torch.Tensor] = None,
        M_meta: Optional[torch.Tensor] = None,
        P_ctx0: Optional[torch.Tensor] = None,
    ) -> None:
        if h is not None:
            self.h = h.clone()
        if M_payload is not None:
            self.M_payload = M_payload.clone()
        if M_meta is not None:
            self.M_meta = M_meta.clone()
        if P_ctx0 is not None:
            self.P_blocks[:, 0] = P_ctx0.clone()
        # Inactive context block 1 MUST remain bitwise 0.0
        assert float(torch.max(torch.abs(self.P_blocks[:, 1])).item()) == 0.0

    def remove_P(self) -> None:
        self.P_blocks.zero_()
        self.omega_cache = None

    def evaluate_structured(self, comp_mod: CompositionalPlasticCTM, qry_x_int: torch.Tensor) -> Dict[str, torch.Tensor]:
        assert comp_mod.C_omega is not None
        # Recompute C_omega strictly from current (h, P_ctx0); NEVER read cache!
        s_cur = torch.cat([self.h, self.P_blocks[:, 0].reshape(self.N, 256)], dim=-1)
        om_logits = comp_mod.C_omega(s_cur).view(self.N, 5, 3)
        om_probs = torch.softmax(om_logits, dim=-1)
        p_before = self.P_blocks.clone()
        qry_probs = compose_modular_probs(om_probs, qry_x_int)
        assert torch.equal(self.P_blocks, p_before), "P mutated during isolated query execution!"
        assert float(torch.max(torch.abs(self.P_blocks[:, 1])).item()) == 0.0
        return {
            "omega_logits": om_logits,
            "omega_probs": om_probs,
            "qry_probs": qry_probs,
        }


def make_signed_orthogonal_perm_pair(seed: int) -> Tuple[torch.Tensor, torch.Tensor]:
    """
    Prospectively construct independent 16x16 signed permutation matrices (Q_L, Q_R).
    Each has exact orthogonal property Q @ Q.T == I and det in {+1, -1}, preserving
    both Frobenius norm and the full singular value spectrum of any 16x16 matrix P!
    """
    rng = np.random.default_rng(seed)
    mats = []
    for _ in range(2):
        perm = rng.permutation(16)
        signs = rng.choice([-1.0, 1.0], size=16)
        Q = np.zeros((16, 16), dtype=np.float32)
        for r_i in range(16):
            Q[r_i, perm[r_i]] = float(signs[r_i])
        assert np.allclose(Q @ Q.T, np.eye(16), atol=1e-6)
        mats.append(torch.from_numpy(Q))
    return mats[0], mats[1]


def apply_sham_P(P_ctx0: torch.Tensor, Q_L: torch.Tensor, Q_R: torch.Tensor) -> torch.Tensor:
    """Q_L @ P_ctx0 @ Q_R across batch [N, 16, 16]."""
    return torch.einsum("ab,nbc,cd->nad", Q_L, P_ctx0, Q_R)


def _metrics_from_probs(probs: np.ndarray, y_true: np.ndarray, native_probs: Optional[np.ndarray] = None) -> Dict[str, Any]:
    p = probs.reshape(-1, 3)
    y = y_true.reshape(-1)
    n = len(y)
    pred = np.argmax(p, axis=-1)
    acc = float(np.mean(pred == y))
    p_true = p[np.arange(n), y]
    cll = float(-np.mean(np.log(np.clip(p_true, LOG_PROB_FLOOR, 1.0))))
    oh = np.zeros_like(p)
    oh[np.arange(n), y] = 1.0
    brier = float(np.mean(np.sum((p - oh) ** 2, axis=-1)))
    out: Dict[str, Any] = {
        "n_queries": n,
        "acc": round(acc, 6),
        "cll": round(cll, 6),
        "brier": round(brier, 6),
    }
    if native_probs is not None:
        pn = native_probs.reshape(-1, 3)
        tv = float(np.mean(0.5 * np.sum(np.abs(p - pn), axis=-1)))
        hard_agree = float(np.mean(pred == np.argmax(pn, axis=-1)))
        out["tv_vs_native"] = round(tv, 6)
        out["hard_agree_vs_native"] = round(hard_agree, 6)
    return out


def _per_episode_acc_cll(probs: np.ndarray, y_true: np.ndarray) -> Tuple[np.ndarray, np.ndarray]:
    pred = np.argmax(probs, axis=-1)
    ep_acc = np.mean(pred == y_true, axis=-1)
    p_t = np.take_along_axis(probs, y_true[:, :, None], axis=-1).squeeze(-1)
    ep_cll = -np.mean(np.log(np.clip(p_t, LOG_PROB_FLOOR, 1.0)), axis=-1)
    return ep_acc, ep_cll


def _paired_cluster_bootstrap(
    ep_a: np.ndarray,
    ep_b: np.ndarray,
    eps: List[Dict[str, Any]],
    *,
    cluster_key: str,
    n_rep: int = 4000,
    seed: int = 20261311,
) -> Dict[str, Any]:
    by_c: Dict[int, List[int]] = {}
    for i, ep in enumerate(eps):
        by_c.setdefault(int(ep.get(cluster_key, ep["rule_idx"])), []).append(i)
    ckeys = sorted(by_c.keys())
    ca = np.array([np.mean(ep_a[by_c[k]]) for k in ckeys], dtype=np.float64)
    cb = np.array([np.mean(ep_b[by_c[k]]) for k in ckeys], dtype=np.float64)
    diffs = ca - cb
    rng = np.random.default_rng(seed)
    n_c = len(ckeys)
    boots = np.empty(n_rep, dtype=np.float64)
    for r in range(n_rep):
        samp = rng.integers(0, n_c, size=n_c)
        boots[r] = np.mean(diffs[samp])
    return {
        "n_episodes": len(eps),
        "n_clusters": n_c,
        "cluster_key": cluster_key,
        "mean_a": round(float(np.mean(ca)), 6),
        "mean_b": round(float(np.mean(cb)), 6),
        "mean_diff": round(float(np.mean(diffs)), 6),
        "ci95_low": round(float(np.percentile(boots, 2.5)), 6),
        "ci95_high": round(float(np.percentile(boots, 97.5)), 6),
    }


def _interaction_cluster_bootstrap(
    s11: np.ndarray,
    s10: np.ndarray,
    s01: np.ndarray,
    s00: np.ndarray,
    eps: List[Dict[str, Any]],
    *,
    cluster_key: str,
    n_rep: int = 4000,
    seed: int = 20261312,
) -> Dict[str, Any]:
    """Bootstrap of super-additive/sub-additive h x P interaction: (S111 - S100) - (S001 - S000)."""
    inter = (s11 - s10) - (s01 - s00)
    by_c: Dict[int, List[int]] = {}
    for i, ep in enumerate(eps):
        by_c.setdefault(int(ep.get(cluster_key, ep["rule_idx"])), []).append(i)
    ckeys = sorted(by_c.keys())
    cvals = np.array([np.mean(inter[by_c[k]]) for k in ckeys], dtype=np.float64)
    rng = np.random.default_rng(seed)
    n_c = len(ckeys)
    boots = np.empty(n_rep, dtype=np.float64)
    for r in range(n_rep):
        samp = rng.integers(0, n_c, size=n_c)
        boots[r] = np.mean(cvals[samp])
    return {
        "n_episodes": len(eps),
        "n_clusters": n_c,
        "raw_ep_interaction": round(float(np.mean(inter)), 6),
        "cluster_mean_interaction": round(float(np.mean(cvals)), 6),
        "ci95_low": round(float(np.percentile(boots, 2.5)), 6),
        "ci95_high": round(float(np.percentile(boots, 97.5)), 6),
    }


def _extract_coeff_and_compact_eval(
    om_probs_u: np.ndarray,
    eps: List[Dict[str, Any]],
    qry_probs_soft_u: np.ndarray,
    qry_x_int: torch.Tensor,
    y_true: np.ndarray,
    *,
    is_g: bool,
    native_probs: Optional[np.ndarray] = None,
    compute_pushforward: bool = False,
) -> Dict[str, Any]:
    N = len(eps)
    true_u = np.zeros((N, 5), dtype=np.int64)
    true_x = np.zeros((N, 5), dtype=np.int64)
    for bi, ep in enumerate(eps):
        wu, bu = ALL_RULES[int(ep["rule_idx"])]
        true_u[bi, :4], true_u[bi, 4] = wu, bu
        if is_g:
            wx, bx = ALL_RULES[int(ep["orig_rule_idx"])]
            true_x[bi, :4], true_x[bi, 4] = wx, bx

    pred_u = np.argmax(om_probs_u, axis=-1)  # [N, 5] = R-Hard
    per_coeff_u = [round(float(np.mean(pred_u[:, c] == true_u[:, c])), 6) for c in range(5)]
    joint_u_mask = np.all(pred_u == true_u, axis=-1)
    joint_u = float(np.mean(joint_u_mask))

    p_clip = np.clip(om_probs_u, 1e-12, 1.0)
    ent_u = float(-np.mean(np.sum(p_clip * np.log(p_clip), axis=-1)))

    # Support consistency of R-Hard in active coordinates
    supp_consistent_u = 0
    joint_x_exact = 0 if is_g else int(np.sum(joint_u_mask))
    for bi, ep in enumerate(eps):
        r_hat_u = ((int(pred_u[bi, 0]), int(pred_u[bi, 1]), int(pred_u[bi, 2]), int(pred_u[bi, 3])), int(pred_u[bi, 4]))
        if all(eval_affine(r_hat_u, sx) == sy for sx, sy in ep["supp_xy"]):
            supp_consistent_u += 1
        if is_g:
            r_hat_x = inverse_coeffs_u_to_x(r_hat_u, ep["_frame"])
            if _RULE_TO_IDX[r_hat_x] == int(ep["orig_rule_idx"]):
                joint_x_exact += 1

    # Explicit R-Hard (5 B modal ternary vector) execution through isolated compose_modular_probs
    r_hard_onehot = torch.zeros(N, 5, 3, dtype=torch.float32)
    for c in range(5):
        r_hard_onehot[np.arange(N), c, pred_u[:, c]] = 1.0
    with torch.no_grad():
        p_r_hard = compose_modular_probs(r_hard_onehot, qry_x_int).numpy()
        # Explicit R-Soft (60 B 5x3 FP32) re-execution parity verification
        p_r_soft_reexec = compose_modular_probs(torch.from_numpy(om_probs_u.astype(np.float32)), qry_x_int).numpy()

    r_soft_parity_diff = float(np.max(np.abs(p_r_soft_reexec - qry_probs_soft_u)))
    assert r_soft_parity_diff < 1e-6

    m_soft = _metrics_from_probs(qry_probs_soft_u, y_true, native_probs=native_probs)
    m_hard = _metrics_from_probs(p_r_hard, y_true, native_probs=native_probs)

    push_max_err = None
    naive_marg_err = None
    if compute_pushforward and is_g:
        max_e = 0.0
        max_n = 0.0
        for bi, ep in enumerate(eps):
            pf = pushforward_factorized_243_probs(om_probs_u[bi], ep["_frame"], ep["orig_qry_pts"])
            max_e = max(max_e, float(np.max(np.abs(pf["p_pushforward_orig_q"] - qry_probs_soft_u[bi]))))
            with torch.no_grad():
                p_nm = compose_modular_probs(
                    torch.tensor(pf["marginal_coeff_probs_x"], dtype=torch.float64).unsqueeze(0),
                    torch.tensor([ep["orig_qry_pts"]], dtype=torch.long),
                )[0].numpy()
            max_n = max(max_n, float(np.max(np.abs(pf["p_pushforward_orig_q"] - p_nm))))
        push_max_err = max_e
        naive_marg_err = max_n

    return {
        "per_coeff_u_acc": per_coeff_u,
        "mean_coeff_u_acc": round(float(np.mean(per_coeff_u)), 6),
        "joint_omega_u_exact": round(joint_u, 6),
        "joint_omega_u_count": int(np.sum(joint_u_mask)),
        "joint_omega_x_exact": round(joint_x_exact / N, 6),
        "supp_consistent_u_modal": round(supp_consistent_u / N, 6),
        "entropy_u_nat": round(ent_u, 6),
        "R_Soft_metrics": m_soft,
        "R_Soft_reexec_parity_diff": r_soft_parity_diff,
        "R_Hard_metrics": m_hard,
        "pushforward_243_max_diff": push_max_err,
        "naive_x_marginal_max_div": naive_marg_err,
        "_joint_exact_mask": joint_u_mask,
    }


def _slice_eval_dict(
    om_probs_u: np.ndarray,
    eps: List[Dict[str, Any]],
    qry_probs: np.ndarray,
    qry_x_int: torch.Tensor,
    y_true: np.ndarray,
    *,
    is_g: bool,
    native_probs: Optional[np.ndarray] = None,
    compute_pushforward: bool = False,
) -> Dict[str, Any]:
    full = _extract_coeff_and_compact_eval(
        om_probs_u, eps, qry_probs, qry_x_int, y_true,
        is_g=is_g, native_probs=native_probs, compute_pushforward=compute_pushforward,
    )
    return full


def main() -> None:
    t_start = time.perf_counter()
    prio = configure_cpu_process(threads=2)
    base_rss = sample_process_tree_rss_mib()["total_rss_mib"]

    with open(SEP_CACHE_DIR / "sep_bundle.pkl", "rb") as fh:
        bundle = pickle.load(fh)

    prior_wd = bundle["wd_summary_so_far"]
    # Conservative prior CPU billing: clean Gates 00-02 (0.7969s) + ~2.0s for initial setup bugs
    prior_billed = round(float(prior_wd["max_cum_cpu_s"]) + 2.0, 4)
    wd = PeriodicResourceWatchdog(base_rss_mib=base_rss, prior_cpu_s=prior_billed, poll_interval_s=0.25)

    pop_K = bundle["pop_K"]
    pop_G = bundle["pop_G"]
    pop_Gn = bundle["pop_G_novel"]
    novel_idx_G = bundle["novel_idx_in_G"]
    train_idx_G = bundle["train_idx_in_G"]

    b_K = pack_episode_list(pop_K)
    b_G = pack_episode_list(pop_G)
    b_Gn = pack_episode_list(pop_Gn)

    y_K = b_K["Y_qry"].numpy()
    y_G = b_G["Y_qry"].numpy()
    y_Gn = b_Gn["Y_qry"].numpy()

    qx_K = b_K["Qry_x_int"]
    qx_G = b_G["Qry_x_int"]
    qx_Gn = b_Gn["Qry_x_int"]

    # Independent sham orthogonal permutation pairs (5 independent seeds, primary = 20261299)
    SHAM_SEEDS = [20261299, 20261300, 20261301, 20261302, 20261303]
    sham_pairs = [make_signed_orthogonal_perm_pair(sd) for sd in SHAM_SEEDS]

    ledger_entries = [
        {"phase": "Gates00_02_Custody_PopulationLock_NativeReplay", "cpu_s": round(float(prior_wd["max_cum_cpu_s"]), 4), "min_avail_ram_mib": prior_wd["min_avail_ram_mib"], "max_inc_rss_mib": prior_wd["max_inc_rss_mib"], "samples": prior_wd["periodic_plus_boundary_samples"], "status": "PASS"},
        {"phase": "Dev_Failed_Setup_Import_Key_Attempts_Billed", "cpu_s": 2.0, "status": "FAILED_BILLED", "note": "Billed conservatively for 3 short sys.path/key fix runs on Gates 00-02 before clean exit 0."},
    ]

    # Precompute lifecycle timing references on Pop_G (79 eps) for Gate 11
    wd.start_phase("Gate11_Ordinary_Refs")
    c0_gf3 = process_cpu_seconds()
    orig_g_79_probs = np.array([[qd["probs"] for qd in solve_gf3_gaussian(e["orig_supp_xy"], e["orig_qry_pts"])["queries"]] for e in pop_G])
    orig_g_y = np.array([e["qry_tgts"] for e in pop_G])
    gf3_cpu = round(process_cpu_seconds() - c0_gf3, 6)

    c0_g1f = process_cpu_seconds()
    for e in pop_G:
        _ = select_frame_lex_canonical([x for x, _ in e["orig_supp_xy"]])
    g1_frame_cpu = round(process_cpu_seconds() - c0_g1f, 6)
    e_ref = wd.stop_phase("Gate11_Ordinary_Refs")
    ledger_entries.append({"phase": "Gate11_Ordinary_Refs", "cpu_s": round(gf3_cpu + g1_frame_cpu, 6), **e_ref, "status": "PASS"})

    results_by_seed: Dict[str, Any] = {}
    stage_timings: Dict[str, Any] = {}
    reattach_sham_receipts: Dict[str, Any] = {}
    conditional_subset_out: Dict[str, Any] = {}

    try:
        for seed in SEEDS:
            fit_id = f"K_M11_s{seed}"
            p_start_phase = f"Separation_{fit_id}"
            s_chk = wd.start_phase(p_start_phase)

            mod = CompositionalPlasticCTM("M11", seed=seed)
            mod.load_state_dict(torch.load(bundle["principal_ckpts"][f"{fit_id}_u300"]["path"], map_location="cpu", weights_only=True))
            mod.eval()

            seed_res: Dict[str, Any] = {}
            seed_reattach: Dict[str, Any] = {}
            seed_cond: Dict[str, Any] = {}

            # Evaluate across Population K (108), Population G (79), and derive G-Novel (18) & G-Train (61) identically
            for pop_tag, eps, qx_int, y_arr, is_g, ckey in (
                ("Pop_K_108", pop_K, qx_K, y_K, False, "rule_idx"),
                ("Pop_G_79", pop_G, qx_G, y_G, True, "orig_rule_idx"),
            ):
                snap = bundle["snapshots"][fit_id]["Pop_K" if pop_tag == "Pop_K_108" else "Pop_G"]
                snap_A2 = bundle["snapshots"][fit_id]["Pop_K_A2" if pop_tag == "Pop_K_108" else "Pop_G_A2"]
                snap_zp = bundle["snapshots"][fit_id]["Pop_K_ZeroP_Throughout" if pop_tag == "Pop_K_108" else "Pop_G_ZeroP_Throughout"]
                N = len(eps)

                h_end = snap["h_end"]
                Mp_end = snap["M_payload_end"]
                Mm_end = snap["M_meta_end"]
                P_ctx0_end = snap["P_end"][:, 0]
                native_probs = snap["native_qry_probs"].numpy()

                # Assert A2 and ZeroP_Throughout genuinely kept P == 0 bitwise
                assert float(torch.max(torch.abs(snap_A2["P_end"])).item()) == 0.0
                assert float(torch.max(torch.abs(snap_zp["P_end"])).item()) == 0.0

                # ----------------------------------------------------------
                # Gate 03: Complete 2x2x2 Factorial
                # ----------------------------------------------------------
                arm_outputs: Dict[str, Any] = {}
                arm_raw_probs: Dict[str, np.ndarray] = {}
                arm_raw_om: Dict[str, np.ndarray] = {}

                t_sep0 = process_cpu_seconds()
                with torch.no_grad():
                    for arm_id, keep_h, keep_M, keep_P, desc in FACTORIAL_ARMS:
                        rt = CleanSeparationRuntime(N)
                        rt.install_states(
                            h=(h_end if keep_h else None),
                            M_payload=(Mp_end if keep_M else None),
                            M_meta=(Mm_end if keep_M else None),
                            P_ctx0=(P_ctx0_end if keep_P else None),
                        )
                        ev_out = rt.evaluate_structured(mod, qx_int)
                        qp = ev_out["qry_probs"].numpy()
                        om = ev_out["omega_probs"].numpy()
                        arm_raw_probs[arm_id] = qp
                        arm_raw_om[arm_id] = om
                        arm_outputs[arm_id] = {
                            "description": desc,
                            "h_retained": keep_h,
                            "M_retained": keep_M,
                            "P_retained": keep_P,
                            **_slice_eval_dict(
                                om, eps, qp, qx_int, y_arr,
                                is_g=is_g,
                                native_probs=native_probs,
                                compute_pushforward=(is_g and arm_id in ("S111", "S001", "S100")),
                            ),
                        }
                t_sep_cpu = round(process_cpu_seconds() - t_sep0, 6)

                # Explicit Gate 03 interface boundary verifications
                s111_vs_s101_diff = float(np.max(np.abs(arm_raw_probs["S111"] - arm_raw_probs["S101"])))
                s010_vs_s000_diff = float(np.max(np.abs(arm_raw_probs["S010"] - arm_raw_probs["S000"])))
                s111_vs_native_diff = float(np.max(np.abs(arm_raw_probs["S111"] - native_probs)))
                assert s111_vs_s101_diff < 1e-7
                assert s010_vs_s000_diff < 1e-7
                assert s111_vs_native_diff < 1e-7

                # ----------------------------------------------------------
                # Gate 04: Clean-Room P-only & Self-Reattachment Integrity
                # ----------------------------------------------------------
                with torch.no_grad():
                    # Independent replay 1 & 2 of Clean P-only
                    rt_clean1 = CleanSeparationRuntime(N)
                    rt_clean1.install_states(P_ctx0=P_ctx0_end)
                    ev_c1 = rt_clean1.evaluate_structured(mod, qx_int)

                    rt_clean2 = CleanSeparationRuntime(N)
                    rt_clean2.install_states(P_ctx0=P_ctx0_end)
                    ev_c2 = rt_clean2.evaluate_structured(mod, qx_int)

                    clean_replay_diff = float(torch.max(torch.abs(ev_c1["qry_probs"] - ev_c2["qry_probs"])).item())
                    clean_vs_s001_diff = float(np.max(np.abs(ev_c1["qry_probs"].numpy() - arm_raw_probs["S001"])))

                    # Self-reattachment starting from Native (remove P -> S110 -> reinstall P -> S111)
                    rt_re_native = CleanSeparationRuntime(N)
                    rt_re_native.install_states(h=h_end, M_payload=Mp_end, M_meta=Mm_end, P_ctx0=P_ctx0_end)
                    rt_re_native.remove_P()
                    ev_removed = rt_re_native.evaluate_structured(mod, qx_int)
                    remove_vs_s110_diff = float(np.max(np.abs(ev_removed["qry_probs"].numpy() - arm_raw_probs["S110"])))
                    rt_re_native.install_states(P_ctx0=P_ctx0_end)
                    ev_reattached = rt_re_native.evaluate_structured(mod, qx_int)
                    reattach_native_diff = float(np.max(np.abs(ev_reattached["qry_probs"].numpy() - native_probs)))

                    # Self-reattachment starting from Clean P-only (remove P -> S000 -> reinstall P -> S001)
                    rt_clean1.remove_P()
                    ev_c_rem = rt_clean1.evaluate_structured(mod, qx_int)
                    clean_rem_vs_s000_diff = float(np.max(np.abs(ev_c_rem["qry_probs"].numpy() - arm_raw_probs["S000"])))
                    rt_clean1.install_states(P_ctx0=P_ctx0_end)
                    ev_c_reat = rt_clean1.evaluate_structured(mod, qx_int)
                    clean_reattach_diff = float(np.max(np.abs(ev_c_reat["qry_probs"].numpy() - arm_raw_probs["S001"])))

                    assert clean_replay_diff == 0.0 and clean_vs_s001_diff == 0.0
                    assert remove_vs_s110_diff == 0.0 and reattach_native_diff < 1e-7
                    assert clean_rem_vs_s000_diff == 0.0 and clean_reattach_diff == 0.0

                # ----------------------------------------------------------
                # Gate 05: Sham Controls + A2 + ZeroP-Throughout
                # ----------------------------------------------------------
                sham_runs_ponly = []
                sham_spectrum_max_diff = 0.0
                sham_frob_max_diff = 0.0
                sv_orig = torch.linalg.svdvals(P_ctx0_end)
                frob_orig = torch.linalg.norm(P_ctx0_end, dim=(-2, -1))

                with torch.no_grad():
                    for s_i, (QL, QR) in enumerate(sham_pairs):
                        P_sham = apply_sham_P(P_ctx0_end, QL, QR)
                        if s_i == 0:
                            sv_sh = torch.linalg.svdvals(P_sham)
                            frob_sh = torch.linalg.norm(P_sham, dim=(-2, -1))
                            sham_spectrum_max_diff = float(torch.max(torch.abs(sv_orig - sv_sh)).item())
                            sham_frob_max_diff = float(torch.max(torch.abs(frob_orig - frob_sh)).item())
                            assert sham_spectrum_max_diff < 1e-4 and sham_frob_max_diff < 1e-5

                        rt_sh = CleanSeparationRuntime(N)
                        rt_sh.install_states(P_ctx0=P_sham)
                        ev_sh = rt_sh.evaluate_structured(mod, qx_int)
                        sham_runs_ponly.append((ev_sh["qry_probs"].numpy(), ev_sh["omega_probs"].numpy()))

                    # Also h + Sham_P (primary sham)
                    P_sham0 = apply_sham_P(P_ctx0_end, sham_pairs[0][0], sham_pairs[0][1])
                    rt_h_sh = CleanSeparationRuntime(N)
                    rt_h_sh.install_states(h=h_end, M_payload=Mp_end, M_meta=Mm_end, P_ctx0=P_sham0)
                    ev_h_sh = rt_h_sh.evaluate_structured(mod, qx_int)

                sham0_probs, sham0_om = sham_runs_ponly[0]
                sham0_summary = _slice_eval_dict(sham0_om, eps, sham0_probs, qx_int, y_arr, is_g=is_g, native_probs=native_probs)
                sham_5_accs = [_metrics_from_probs(sp, y_arr)["acc"] for sp, _ in sham_runs_ponly]
                sham_5_clls = [_metrics_from_probs(sp, y_arr)["cll"] for sp, _ in sham_runs_ponly]

                h_sham_summary = _slice_eval_dict(
                    ev_h_sh["omega_probs"].numpy(), eps, ev_h_sh["qry_probs"].numpy(), qx_int, y_arr,
                    is_g=is_g, native_probs=native_probs,
                )

                # Historical A2 (withheld labels) & ZeroP-Throughout
                A2_summary = _slice_eval_dict(
                    snap_A2["omega_probs"].numpy(), eps, snap_A2["native_qry_probs"].numpy(), qx_int, y_arr,
                    is_g=is_g, native_probs=native_probs,
                )
                zp_summary = _slice_eval_dict(
                    snap_zp["omega_probs"].numpy(), eps, snap_zp["native_qry_probs"].numpy(), qx_int, y_arr,
                    is_g=is_g, native_probs=native_probs,
                )

                # Strip internal _joint_exact_mask before JSON serialization
                nat_joint_mask = arm_outputs["S111"]["_joint_exact_mask"]
                ponly_joint_mask = arm_outputs["S001"]["_joint_exact_mask"]
                for ad in arm_outputs.values():
                    ad.pop("_joint_exact_mask", None)
                for xd in (sham0_summary, h_sham_summary, A2_summary, zp_summary):
                    xd.pop("_joint_exact_mask", None)

                # ----------------------------------------------------------
                # Gate 08: Bootstraps, Utility Fractions & Complementarity
                # ----------------------------------------------------------
                def _compute_contrasts_for_slice(sl: List[int], sub_eps: List[Dict[str, Any]], tag: str) -> Dict[str, Any]:
                    sub_y = y_arr[sl]
                    sub_qx = qx_int[sl]
                    sub_nat = native_probs[sl]
                    e_a_nat, e_c_nat = _per_episode_acc_cll(arm_raw_probs["S111"][sl], sub_y)
                    e_a_p, e_c_p = _per_episode_acc_cll(arm_raw_probs["S001"][sl], sub_y)
                    e_a_h, e_c_h = _per_episode_acc_cll(arm_raw_probs["S100"][sl], sub_y)
                    e_a_0, e_c_0 = _per_episode_acc_cll(arm_raw_probs["S000"][sl], sub_y)
                    e_a_sh, e_c_sh = _per_episode_acc_cll(sham0_probs[sl], sub_y)

                    m_s111 = _slice_eval_dict(arm_raw_om["S111"][sl], sub_eps, arm_raw_probs["S111"][sl], sub_qx, sub_y, is_g=is_g, native_probs=sub_nat)
                    m_s001 = _slice_eval_dict(arm_raw_om["S001"][sl], sub_eps, arm_raw_probs["S001"][sl], sub_qx, sub_y, is_g=is_g, native_probs=sub_nat)
                    m_s100 = _slice_eval_dict(arm_raw_om["S100"][sl], sub_eps, arm_raw_probs["S100"][sl], sub_qx, sub_y, is_g=is_g, native_probs=sub_nat)
                    m_s000 = _slice_eval_dict(arm_raw_om["S000"][sl], sub_eps, arm_raw_probs["S000"][sl], sub_qx, sub_y, is_g=is_g, native_probs=sub_nat)
                    m_s110 = _slice_eval_dict(arm_raw_om["S110"][sl], sub_eps, arm_raw_probs["S110"][sl], sub_qx, sub_y, is_g=is_g, native_probs=sub_nat)
                    m_sh = _slice_eval_dict(sham0_om[sl], sub_eps, sham0_probs[sl], sub_qx, sub_y, is_g=is_g, native_probs=sub_nat)
                    m_a2 = _slice_eval_dict(snap_A2["omega_probs"].numpy()[sl], sub_eps, snap_A2["native_qry_probs"].numpy()[sl], sub_qx, sub_y, is_g=is_g, native_probs=sub_nat)
                    m_zp = _slice_eval_dict(snap_zp["omega_probs"].numpy()[sl], sub_eps, snap_zp["native_qry_probs"].numpy()[sl], sub_qx, sub_y, is_g=is_g, native_probs=sub_nat)
                    for xd in (m_s111, m_s001, m_s100, m_s000, m_s110, m_sh, m_a2, m_zp):
                        xd.pop("_joint_exact_mask", None)

                    nat_acc = m_s111["R_Soft_metrics"]["acc"]
                    pon_acc = m_s001["R_Soft_metrics"]["acc"]
                    emp_acc = m_s000["R_Soft_metrics"]["acc"]
                    nat_cll = m_s111["R_Soft_metrics"]["cll"]
                    pon_cll = m_s001["R_Soft_metrics"]["cll"]
                    emp_cll = m_s000["R_Soft_metrics"]["cll"]

                    # Retained fraction computed ONLY if Native gain over Empty is positive!
                    nat_gain_acc = nat_acc - emp_acc
                    nat_gain_cll = emp_cll - nat_cll
                    ret_frac_acc = round((pon_acc - emp_acc) / nat_gain_acc, 6) if nat_gain_acc > 0.01 else None
                    ret_frac_cll = round((emp_cll - pon_cll) / nat_gain_cll, 6) if nat_gain_cll > 0.01 else None

                    # Prospective screens (Gate 16)
                    passes_utility_screen = (
                        (pon_acc - emp_acc) >= 0.05
                        and (emp_cll - pon_cll) >= 0.02
                        and (pon_acc - m_sh["R_Soft_metrics"]["acc"]) >= 0.05
                    )
                    passes_near_native = (
                        (nat_acc - pon_acc) <= 0.05
                        and (pon_cll - nat_cll) <= 0.05
                    )

                    return {
                        "tag": tag,
                        "n_episodes": len(sub_eps),
                        "n_queries": int(sub_y.size),
                        "arms": {
                            "S111_Native": m_s111,
                            "S001_P_only": m_s001,
                            "S100_h_only": m_s100,
                            "S000_Empty": m_s000,
                            "S110_hM_noP": m_s110,
                            "Sham_P_Orth": m_sh,
                            "A2_Withheld": m_a2,
                            "ZeroP_Throughout": m_zp,
                        },
                        "contrasts": {
                            "P_only_minus_Empty_acc": _paired_cluster_bootstrap(e_a_p, e_a_0, sub_eps, cluster_key=ckey),
                            "P_only_minus_Empty_cll": _paired_cluster_bootstrap(e_c_0, e_c_p, sub_eps, cluster_key=ckey),
                            "Native_minus_P_only_acc": _paired_cluster_bootstrap(e_a_nat, e_a_p, sub_eps, cluster_key=ckey),
                            "Native_minus_P_only_cll": _paired_cluster_bootstrap(e_c_p, e_c_nat, sub_eps, cluster_key=ckey),
                            "P_only_minus_Sham_acc": _paired_cluster_bootstrap(e_a_p, e_a_sh, sub_eps, cluster_key=ckey),
                            "P_only_minus_Sham_cll": _paired_cluster_bootstrap(e_c_sh, e_c_p, sub_eps, cluster_key=ckey),
                            "P_only_minus_h_only_acc": _paired_cluster_bootstrap(e_a_p, e_a_h, sub_eps, cluster_key=ckey),
                            "P_only_minus_h_only_cll": _paired_cluster_bootstrap(e_c_h, e_c_p, sub_eps, cluster_key=ckey),
                            "h_only_minus_Empty_acc": _paired_cluster_bootstrap(e_a_h, e_a_0, sub_eps, cluster_key=ckey),
                            "h_only_minus_Empty_cll": _paired_cluster_bootstrap(e_c_0, e_c_h, sub_eps, cluster_key=ckey),
                            "Interaction_hP_acc": _interaction_cluster_bootstrap(e_a_nat, e_a_h, e_a_p, e_a_0, sub_eps, cluster_key=ckey),
                            "Interaction_hP_cll": _interaction_cluster_bootstrap(e_c_nat, e_c_h, e_c_p, e_c_0, sub_eps, cluster_key=ckey),
                        },
                        "retained_fraction_of_native_utility": {"acc_frac": ret_frac_acc, "cll_frac": ret_frac_cll},
                        "raw_summary": {
                            "Native_acc": nat_acc, "P_only_acc": pon_acc, "h_only_acc": m_s100["R_Soft_metrics"]["acc"], "Empty_acc": emp_acc, "Sham_acc": m_sh["R_Soft_metrics"]["acc"],
                            "Native_cll": nat_cll, "P_only_cll": pon_cll, "h_only_cll": m_s100["R_Soft_metrics"]["cll"], "Empty_cll": emp_cll, "Sham_cll": m_sh["R_Soft_metrics"]["cll"],
                            "P_only_minus_Empty_acc_raw": round(pon_acc - emp_acc, 6),
                            "Empty_minus_P_only_cll_gain_raw": round(emp_cll - pon_cll, 6),
                            "Native_minus_P_only_acc_gap_raw": round(nat_acc - pon_acc, 6),
                            "P_only_minus_Native_cll_gap_raw": round(pon_cll - nat_cll, 6),
                            "passes_P_only_utility_screen": passes_utility_screen,
                            "passes_near_native_screen": passes_near_native,
                        },
                    }

                full_summary = _compute_contrasts_for_slice(list(range(N)), eps, pop_tag)
                if is_g:
                    g_trn_summary = _compute_contrasts_for_slice(train_idx_G, [pop_G[i] for i in train_idx_G], "Pop_G_Train_61")
                    g_nov_summary = _compute_contrasts_for_slice(novel_idx_G, [pop_G[i] for i in novel_idx_G], "Pop_G_Novel_18")
                    seed_res["Pop_G_79"] = {"all_8_factorial": arm_outputs, "sham_and_controls": {"Sham_P_Orth_primary": sham0_summary, "h_plus_Sham_P": h_sham_summary, "A2_Withheld": A2_summary, "ZeroP_Throughout": zp_summary}, "analysis": full_summary}
                    seed_res["Pop_G_Train_61"] = g_trn_summary
                    seed_res["Pop_G_Novel_18"] = g_nov_summary
                else:
                    seed_res["Pop_K_108"] = {"all_8_factorial": arm_outputs, "sham_and_controls": {"Sham_P_Orth_primary": sham0_summary, "h_plus_Sham_P": h_sham_summary, "A2_Withheld": A2_summary, "ZeroP_Throughout": zp_summary}, "analysis": full_summary}

                seed_reattach[pop_tag] = {
                    "s111_vs_s101_max_prob_diff": s111_vs_s101_diff,
                    "s010_vs_s000_max_prob_diff": s010_vs_s000_diff,
                    "s111_vs_native_max_prob_diff": s111_vs_native_diff,
                    "clean_ponly_replay_max_diff": clean_replay_diff,
                    "clean_ponly_vs_s001_max_diff": clean_vs_s001_diff,
                    "native_removeP_vs_s110_max_diff": remove_vs_s110_diff,
                    "native_reattachP_vs_s111_max_diff": reattach_native_diff,
                    "clean_removeP_vs_s000_max_diff": clean_rem_vs_s000_diff,
                    "clean_reattachP_vs_s001_max_diff": clean_reattach_diff,
                    "sham_spectrum_max_diff": round(sham_spectrum_max_diff, 8),
                    "sham_frob_max_diff": round(sham_frob_max_diff, 8),
                    "sham_5seed_accs": sham_5_accs,
                    "sham_5seed_mean_acc": round(float(np.mean(sham_5_accs)), 6),
                    "sham_5seed_mean_cll": round(float(np.mean(sham_5_clls)), 6),
                    "sep_factorial_eval_cpu_s": t_sep_cpu,
                }

                # ----------------------------------------------------------
                # Gate 09: Conditional Native-Success Subset
                # ----------------------------------------------------------
                def _cond_stats(mask: np.ndarray, sl_name: str, sl_eps: List[Dict[str, Any]], sl_y: np.ndarray, sl_qx: torch.Tensor, sl_idx: List[int]) -> Dict[str, Any]:
                    hit_pos = [sl_idx[i] for i, ok in enumerate(mask) if ok]
                    hit_ep_ids = [sl_eps[i]["ep_id"] for i, ok in enumerate(mask) if ok]
                    if not hit_pos:
                        return {"subset": sl_name, "n_native_exact": 0, "n_total": len(sl_eps)}
                    sub_eps_h = [eps[p] for p in hit_pos]
                    sub_y_h = y_arr[hit_pos]
                    sub_qx_h = qx_int[hit_pos]
                    sub_nat_h = native_probs[hit_pos]
                    s111_h = _slice_eval_dict(arm_raw_om["S111"][hit_pos], sub_eps_h, arm_raw_probs["S111"][hit_pos], sub_qx_h, sub_y_h, is_g=is_g, native_probs=sub_nat_h)
                    s001_h = _slice_eval_dict(arm_raw_om["S001"][hit_pos], sub_eps_h, arm_raw_probs["S001"][hit_pos], sub_qx_h, sub_y_h, is_g=is_g, native_probs=sub_nat_h)
                    s100_h = _slice_eval_dict(arm_raw_om["S100"][hit_pos], sub_eps_h, arm_raw_probs["S100"][hit_pos], sub_qx_h, sub_y_h, is_g=is_g, native_probs=sub_nat_h)
                    s000_h = _slice_eval_dict(arm_raw_om["S000"][hit_pos], sub_eps_h, arm_raw_probs["S000"][hit_pos], sub_qx_h, sub_y_h, is_g=is_g, native_probs=sub_nat_h)
                    sh_h = _slice_eval_dict(sham0_om[hit_pos], sub_eps_h, sham0_probs[hit_pos], sub_qx_h, sub_y_h, is_g=is_g, native_probs=sub_nat_h)
                    for xd in (s111_h, s001_h, s100_h, s000_h, sh_h):
                        xd.pop("_joint_exact_mask", None)
                    return {
                        "subset": sl_name,
                        "n_native_exact": len(hit_pos),
                        "n_total": len(sl_eps),
                        "hit_ep_ids": hit_ep_ids,
                        "hit_pos_indices": hit_pos,
                        "S111_Native": s111_h,
                        "S001_P_only": s001_h,
                        "S100_h_only": s100_h,
                        "S000_Empty": s000_h,
                        "Sham_P_Orth": sh_h,
                        "Native_acc_vs_P_only_acc": [s111_h["R_Soft_metrics"]["acc"], s001_h["R_Soft_metrics"]["acc"]],
                        "P_only_joint_exact_preserved": f"{s001_h['joint_omega_u_count']}/{len(hit_pos)}",
                    }

                if is_g:
                    seed_cond["Pop_G_79"] = _cond_stats(nat_joint_mask, "Pop_G_79", pop_G, y_G, qx_G, list(range(len(pop_G))))
                    nov_nat_mask = nat_joint_mask[novel_idx_G]
                    seed_cond["Pop_G_Novel_18"] = _cond_stats(nov_nat_mask, "Pop_G_Novel_18", pop_Gn, y_Gn, qx_Gn, novel_idx_G)
                else:
                    seed_cond["Pop_K_108"] = _cond_stats(nat_joint_mask, "Pop_K_108", pop_K, y_K, qx_K, list(range(len(pop_K))))

            e_chk = wd.stop_phase(p_start_phase)
            phase_cpu = round(e_chk["cum_cpu_s"] - s_chk["cum_cpu_s"], 4)
            ledger_entries.append({"phase": p_start_phase, "cpu_s": phase_cpu, **e_chk, "status": "PASS"})
            results_by_seed[fit_id] = seed_res
            reattach_sham_receipts[fit_id] = seed_reattach
            conditional_subset_out[fit_id] = seed_cond

            gn = seed_res["Pop_G_Novel_18"]["raw_summary"]
            pk = seed_res["Pop_K_108"]["analysis"]["raw_summary"]
            print(
                f"  [{fit_id}] cpu={phase_cpu:.2f}s avail={e_chk['avail_ram_mib']:.1f}MiB\n"
                f"    Pop_K(108)  : Nat={pk['Native_acc']:.4f} P-only={pk['P_only_acc']:.4f} h-only={pk['h_only_acc']:.4f} Empty={pk['Empty_acc']:.4f} Sham={pk['Sham_acc']:.4f}\n"
                f"    G-Novel(18) : Nat={gn['Native_acc']:.4f} P-only={gn['P_only_acc']:.4f} h-only={gn['h_only_acc']:.4f} Empty={gn['Empty_acc']:.4f} Sham={gn['Sham_acc']:.4f}"
            )

        # Cross-seed episode overlap on G-Novel exact native recovery (Gate 09)
        s0_ids = set(conditional_subset_out["K_M11_s20261204"]["Pop_G_Novel_18"]["hit_ep_ids"])
        s1_ids = set(conditional_subset_out["K_M11_s20261205"]["Pop_G_Novel_18"]["hit_ep_ids"])
        cross_seed_novel_overlap = {
            "s20261204_count": len(s0_ids),
            "s20261205_count": len(s1_ids),
            "intersection_count": len(s0_ids & s1_ids),
            "union_count": len(s0_ids | s1_ids),
            "jaccard": round(len(s0_ids & s1_ids) / max(1, len(s0_ids | s1_ids)), 4),
            "shared_ep_ids": sorted(s0_ids & s1_ids),
            "s20261204_only_ep_ids": sorted(s0_ids - s1_ids),
            "s20261205_only_ep_ids": sorted(s1_ids - s0_ids),
        }

        k0_ids = set(conditional_subset_out["K_M11_s20261204"]["Pop_K_108"]["hit_ep_ids"])
        k1_ids = set(conditional_subset_out["K_M11_s20261205"]["Pop_K_108"]["hit_ep_ids"])
        cross_seed_K_overlap = {
            "s20261204_count": len(k0_ids),
            "s20261205_count": len(k1_ids),
            "intersection_count": len(k0_ids & k1_ids),
            "union_count": len(k0_ids | k1_ids),
            "jaccard": round(len(k0_ids & k1_ids) / max(1, len(k0_ids | k1_ids)), 4),
        }

        # Micro-benchmark Gate 11 stage breakdown on Pop_G_79 (seed 20261204)
        wd.start_phase("Gate11_Stage_Microbench")
        m0 = CompositionalPlasticCTM("M11", seed=20261204)
        m0.load_state_dict(torch.load(bundle["principal_ckpts"]["K_M11_s20261204_u300"]["path"], map_location="cpu", weights_only=True))
        m0.eval()
        with torch.no_grad():
            t_a = process_cpu_seconds()
            from run_0b2biis_gate00_02 import run_native_with_boundary_snapshot
            sn_t = run_native_with_boundary_snapshot(m0, b_G)
            t_acq_snap = round(process_cpu_seconds() - t_a, 6)

            t_b = process_cpu_seconds()
            rt_t = CleanSeparationRuntime(len(pop_G))
            rt_t.install_states(P_ctx0=sn_t["P_end"][:, 0])
            t_sep_inst = round(process_cpu_seconds() - t_b, 6)

            t_c = process_cpu_seconds()
            s_cur = torch.cat([rt_t.h, rt_t.P_blocks[:, 0].reshape(len(pop_G), 256)], dim=-1)
            om_t = torch.softmax(m0.C_omega(s_cur).view(len(pop_G), 5, 3), dim=-1)
            t_extract = round(process_cpu_seconds() - t_c, 6)

            t_d = process_cpu_seconds()
            _ = compose_modular_probs(om_t, qx_G)
            t_soft_q = round(process_cpu_seconds() - t_d, 6)

            pred_oh = torch.zeros_like(om_t)
            pred_argmax = torch.argmax(om_t, dim=-1)
            for c_i in range(5):
                pred_oh[np.arange(len(pop_G)), c_i, pred_argmax[:, c_i]] = 1.0
            t_e = process_cpu_seconds()
            _ = compose_modular_probs(pred_oh, qx_G)
            t_hard_q = round(process_cpu_seconds() - t_e, 6)

        e_mb = wd.stop_phase("Gate11_Stage_Microbench")
        stage_timings = {
            "Pop_G_79_n_episodes": len(pop_G),
            "Pop_G_79_n_queries": int(y_G.size),
            "exact_gf3_raw_cpu_s": gf3_cpu,
            "g1_frame_prepare_cpu_s": g1_frame_cpu,
            "support_acq_and_snapshot_cpu_s": t_acq_snap,
            "clean_P_only_install_cpu_s": t_sep_inst,
            "C_omega_extraction_cpu_s": t_extract,
            "R_Soft_query_exec_cpu_s": t_soft_q,
            "R_Hard_query_exec_cpu_s": t_hard_q,
            "ordinary_GF3_G0_acc": _metrics_from_probs(orig_g_79_probs, orig_g_y)["acc"],
            "ordinary_GF3_G0_cll": _metrics_from_probs(orig_g_79_probs, orig_g_y)["cll"],
        }
        ledger_entries.append({"phase": "Gate11_Stage_Microbench", "cpu_s": round(t_acq_snap + t_sep_inst + t_extract + t_soft_q + t_hard_q, 6), **e_mb, "status": "PASS"})

    except SeparationResourceAbort as exc:
        print(f"[RESOURCE HARD-STOP] {exc}")
        ledger_entries.append({"phase": "HARD_STOP_ABORT", "error": str(exc), "status": "ABORTED_SAFE"})

    final_wd = wd.summary()
    ledger_entries.append({
        "phase": "EXPEDITION_0B2BIIS_TOTAL",
        "priority": prio,
        **final_wd,
        "all_phases_resource_compliant": final_wd["compliant"],
    })

    (EXP_SEP_DIR / "STATE-SEPARATION-FACTORIAL-RESULTS.json").write_text(
        json.dumps({
            "campaign": "fpi-00-functional-separation-0b2biis-v01",
            "run_id": "FPI-00-0B2BII-SEPARATION-V01",
            "models": results_by_seed,
            "conditional_native_exact_subset": {
                "by_seed": conditional_subset_out,
                "cross_seed_Pop_G_Novel_overlap": cross_seed_novel_overlap,
                "cross_seed_Pop_K_overlap": cross_seed_K_overlap,
            },
            "stage_timings_Pop_G_79": stage_timings,
        }, indent=2),
        encoding="utf-8",
    )
    (EXP_SEP_DIR / "SELF-REATTACHMENT-AND-SHAM-RECEIPTS.json").write_text(
        json.dumps({"receipts_by_seed": reattach_sham_receipts, "sham_seeds": SHAM_SEEDS}, indent=2),
        encoding="utf-8",
    )
    (EXP_SEP_DIR / "RESOURCE-LEDGER.jsonl").write_text(
        "\n".join(json.dumps(e) for e in ledger_entries) + "\n",
        encoding="utf-8",
    )

    print(
        f"[Gates 03-11 COMPLETE] cpu={final_wd['max_cum_cpu_s']}s / {final_wd['cpu_cap_s']}s "
        f"min_avail={final_wd['min_avail_ram_mib']}MiB max_inc_rss={final_wd['max_inc_rss_mib']}MiB "
        f"samples={final_wd['periodic_plus_boundary_samples']} compliant={final_wd['compliant']}\n"
        f"  G-Novel 7/18 overlap: {cross_seed_novel_overlap}"
    )


if __name__ == "__main__":
    main()
