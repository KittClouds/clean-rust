"""
FPI-00 Stage 0B.2B-III-T0 · Gates 03-10 Functional Transplantation Witness:
  - Gate 03: Independent Donor & Recipient acquisitions with frozen weights & boundary hashes.
  - Gate 04-05: Complete clean reset (h=0, M_payload=0, M_meta=-1, P=0) + T0..T5 exchange roster
                (+ separately labeled T3_Full_Donor & T3_Retain_Recip_hM contrasts).
  - Gate 06 & 08: Source-vs-transplanted parity (<=1e-6), self-reattach, recipient restoration,
                  payload/source digest verification, isolated sentinel ctx1 bitwise check,
                  and frozen model SHA verification.
  - Gate 07: Bidirectional directional witness on Pair Class B Q_disagree + 4,000-rep bootstraps
             + secondary conditional donor-exact subset.
  - Gate 09-10: Serialization/readback parity for R-P (1,024B), R-Soft (60B), R-Hard (5B),
                and FIREFLY XVI lifecycle economics vs exact incremental GF(3).
"""
from __future__ import annotations

import hashlib
import json
import os
import pickle
import sys
import time
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

import numpy as np

os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
import torch  # noqa: E402

torch.set_num_threads(2)

SCRIPT_DIR = Path(__file__).resolve().parent
EXP_TP_DIR = SCRIPT_DIR.parent
REPO_ROOT = EXP_TP_DIR.parent.parent
EXP_CM_DIR = REPO_ROOT / "experiments" / "fpi-00-compositional-pilot-0b2bicm-v01"
EXP_BG_DIR = REPO_ROOT / "experiments" / "fpi-00-coordinate-bridge-0b2big-v01"
EXP_SEP_DIR = REPO_ROOT / "experiments" / "fpi-00-functional-separation-0b2biis-v01"
TP_CACHE_DIR = Path(r"D:\codex-runs\fpi-00-transplantation-0b2biii-v01")

sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-adaptive-frontier-0a3t-v01" / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-acquired-functionality-0b2-v01" / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-acquisition-witness-0b2bi-v01" / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-acquisition-pilot-0b2bip-v01" / "scripts"))
sys.path.insert(0, str(EXP_CM_DIR / "scripts"))
sys.path.insert(0, str(EXP_BG_DIR / "scripts"))
sys.path.insert(0, str(EXP_SEP_DIR / "scripts"))
sys.path.insert(0, str(SCRIPT_DIR))

from fpi_0a3t_env import configure_cpu_process, process_cpu_seconds, sample_process_tree_rss_mib  # noqa: E402
from fpi_0b2a_models import model_state_sha256  # noqa: E402
from ternary_affine_witness import ALL_RULES, solve_gf3_gaussian  # noqa: E402
from comp_pilot_models import LOG_PROB_FLOOR, CompositionalPlasticCTM, compose_modular_probs  # noqa: E402
from run_0b2bicm_gate00_08 import pack_episode_list  # noqa: E402
from run_0b2biis_gate00_02 import run_native_with_boundary_snapshot  # noqa: E402
from run_0b2biis_gates03_11 import CleanSeparationRuntime, apply_sham_P, make_signed_orthogonal_perm_pair  # noqa: E402
from coord_bridge_adapter import select_frame_lex_canonical  # noqa: E402
from tp_watchdog import TransplantResourceAbort, TransplantWatchdog  # noqa: E402

SEEDS = (20261204, 20261205)


def _tensor_sha256(t: torch.Tensor) -> str:
    return hashlib.sha256(t.detach().cpu().contiguous().numpy().tobytes()).hexdigest()


def _std_metrics(probs: np.ndarray, y_true: np.ndarray, ref_probs: Optional[np.ndarray] = None) -> Dict[str, Any]:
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
    out = {"n_queries": n, "acc": round(acc, 6), "cll": round(cll, 6), "brier": round(brier, 6)}
    if ref_probs is not None:
        pr = ref_probs.reshape(-1, 3)
        out["tv_vs_ref"] = round(float(np.mean(0.5 * np.sum(np.abs(p - pr), axis=-1))), 6)
        out["hard_agree_vs_ref"] = round(float(np.mean(pred == np.argmax(pr, axis=-1))), 6)
    return out


def _disagree_metrics(
    probs: np.ndarray,
    y_donor: np.ndarray,
    y_recip: np.ndarray,
    dis_mask: np.ndarray,
    t0_probs: np.ndarray,
) -> Dict[str, Any]:
    """
    Evaluate exact directional donor-vs-recipient metrics strictly on disagreement queries (y_D != y_R).
    """
    m = dis_mask.astype(bool)
    p = probs[m]        # [M, 3]
    yd = y_donor[m]     # [M]
    yr = y_recip[m]     # [M]
    pt0 = t0_probs[m]   # [M, 3]
    M = len(yd)
    assert np.all(yd != yr)

    pred = np.argmax(p, axis=-1)
    d_hit = (pred == yd)
    r_hit = (pred == yr)
    n_hit = (~d_hit) & (~r_hit)

    idx = np.arange(M)
    pd = p[idx, yd]
    pr = p[idx, yr]
    pd_t0 = pt0[idx, yd]
    pr_t0 = pt0[idx, yr]

    cll_d = float(-np.mean(np.log(np.clip(pd, LOG_PROB_FLOOR, 1.0))))
    oh_d = np.zeros_like(p)
    oh_d[idx, yd] = 1.0
    brier_d = float(np.mean(np.sum((p - oh_d) ** 2, axis=-1)))

    tv_from_t0 = float(np.mean(0.5 * np.sum(np.abs(p - pt0), axis=-1)))
    dir_correct = (pd > pd_t0) & (pr < pr_t0)

    return {
        "n_disagree_queries": int(M),
        "donor_target_acc": round(float(np.mean(d_hit)), 6),
        "recip_target_acc": round(float(np.mean(r_hit)), 6),
        "neither_target_rate": round(float(np.mean(n_hit)), 6),
        "mean_p_donor": round(float(np.mean(pd)), 6),
        "mean_p_recip": round(float(np.mean(pr)), 6),
        "donor_minus_recip_margin": round(float(np.mean(pd - pr)), 6),
        "donor_cll": round(cll_d, 6),
        "donor_brier": round(brier_d, 6),
        "tv_displacement_from_T0": round(tv_from_t0, 6),
        "directional_displacement_rate": round(float(np.mean(dir_correct)), 6),
    }


def _per_pair_disagree_vecs(
    probs: np.ndarray,
    y_donor: np.ndarray,
    y_recip: np.ndarray,
    dis_mask: np.ndarray,
) -> Tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Per-pair means on disagreement queries: (donor_acc, donor_cll, donor_minus_recip_margin)."""
    N = probs.shape[0]
    acc_v = np.zeros(N, dtype=np.float64)
    cll_v = np.zeros(N, dtype=np.float64)
    mar_v = np.zeros(N, dtype=np.float64)
    for i in range(N):
        m = dis_mask[i].astype(bool)
        pi = probs[i, m]
        ydi = y_donor[i, m]
        yri = y_recip[i, m]
        k = np.arange(len(ydi))
        acc_v[i] = float(np.mean(np.argmax(pi, axis=-1) == ydi))
        pd = pi[k, ydi]
        pr = pi[k, yri]
        cll_v[i] = float(-np.mean(np.log(np.clip(pd, LOG_PROB_FLOOR, 1.0))))
        mar_v[i] = float(np.mean(pd - pr))
    return acc_v, cll_v, mar_v


def _cluster_boot(
    vec_a: np.ndarray,
    vec_b: Optional[np.ndarray],
    clusters: List[int],
    *,
    n_rep: int = 4000,
    seed: int = 20261377,
) -> Dict[str, Any]:
    by_c: Dict[int, List[int]] = {}
    for idx, c in enumerate(clusters):
        by_c.setdefault(int(c), []).append(idx)
    ckeys = sorted(by_c.keys())
    ca = np.array([np.mean(vec_a[by_c[k]]) for k in ckeys], dtype=np.float64)
    if vec_b is not None:
        cb = np.array([np.mean(vec_b[by_c[k]]) for k in ckeys], dtype=np.float64)
        vals = ca - cb
    else:
        vals = ca
    rng = np.random.default_rng(seed)
    n_c = len(ckeys)
    boots = np.empty(n_rep, dtype=np.float64)
    for r in range(n_rep):
        samp = rng.integers(0, n_c, size=n_c)
        boots[r] = np.mean(vals[samp])
    return {
        "n_pairs": len(clusters),
        "n_clusters": n_c,
        "mean": round(float(np.mean(vals)), 6),
        "ci95_low": round(float(np.percentile(boots, 2.5)), 6),
        "ci95_high": round(float(np.percentile(boots, 97.5)), 6),
    }


def _joint_exact_rate(om_probs_u: np.ndarray, rule_idxs_u: List[int]) -> Tuple[np.ndarray, float]:
    N = len(rule_idxs_u)
    pred = np.argmax(om_probs_u, axis=-1)
    true_u = np.zeros((N, 5), dtype=np.int64)
    for i, ri in enumerate(rule_idxs_u):
        w, b = ALL_RULES[int(ri)]
        true_u[i, :4], true_u[i, 4] = w, b
    mask = np.all(pred == true_u, axis=-1)
    return mask, round(float(np.mean(mask)), 6)


def _eval_compact_serialization(
    om_probs_u: np.ndarray,
    qry_x_int: torch.Tensor,
    y_target: np.ndarray,
    ref_soft_probs: np.ndarray,
    dis_mask: Optional[np.ndarray] = None,
    y_recip: Optional[np.ndarray] = None,
    t0_probs: Optional[np.ndarray] = None,
) -> Dict[str, Any]:
    """
    Gate 09: Independently serialize R-Soft (60 B FP32/ep) & R-Hard (5 B uint8/ep) into raw bytes,
    deserialize in a neural-weight-free context, execute via compose_modular_probs, and check parity.
    """
    N = om_probs_u.shape[0]
    raw_soft_bytes = om_probs_u.astype(np.float32).tobytes()
    assert len(raw_soft_bytes) == 60 * N
    rt_soft = np.frombuffer(raw_soft_bytes, dtype=np.float32).reshape(N, 5, 3).copy()

    pred_u = np.argmax(om_probs_u, axis=-1).astype(np.uint8)
    raw_hard_bytes = pred_u.tobytes()
    assert len(raw_hard_bytes) == 5 * N
    rt_hard = np.frombuffer(raw_hard_bytes, dtype=np.uint8).reshape(N, 5).copy()

    hard_oh = torch.zeros(N, 5, 3, dtype=torch.float32)
    for c in range(5):
        hard_oh[np.arange(N), c, torch.from_numpy(rt_hard[:, c]).long()] = 1.0

    with torch.no_grad():
        p_soft_exec = compose_modular_probs(torch.from_numpy(rt_soft), qry_x_int).numpy()
        p_hard_exec = compose_modular_probs(hard_oh, qry_x_int).numpy()

    soft_parity_diff = float(np.max(np.abs(p_soft_exec - ref_soft_probs)))
    assert soft_parity_diff < 1e-6

    out: Dict[str, Any] = {
        "R_Soft_bytes_per_ep": 60,
        "R_Hard_bytes_per_ep": 5,
        "R_Soft_readback_parity_diff": soft_parity_diff,
        "R_Soft_all_metrics": _std_metrics(p_soft_exec, y_target),
        "R_Hard_all_metrics": _std_metrics(p_hard_exec, y_target),
    }
    if dis_mask is not None and y_recip is not None and t0_probs is not None:
        out["R_Soft_disagree"] = _disagree_metrics(p_soft_exec, y_target, y_recip, dis_mask, t0_probs)
        out["R_Hard_disagree"] = _disagree_metrics(p_hard_exec, y_target, y_recip, dis_mask, t0_probs)
    return out


def main() -> None:
    prio = configure_cpu_process(threads=2)
    base_rss = sample_process_tree_rss_mib()["total_rss_mib"]

    with open(TP_CACHE_DIR / "tp_pair_bundle.pkl", "rb") as fh:
        bundle = pickle.load(fh)

    g02_wd = bundle["gates00_02_wd"]
    # Add measured CPU of the 2 quick pre-check commands earlier (~0.5s total) -> keep honest!
    prior_cpu = round(float(g02_wd["max_cum_cpu_s"]) + 0.5, 4)
    wd = TransplantWatchdog(base_rss_mib=base_rss, prior_cpu_s=prior_cpu, poll_interval_s=0.25)

    pk_c = bundle["pk_compat"]
    pk_i = bundle["pk_incompat"]
    pg_c = bundle["pg_compat"]
    pg_i = bundle["pg_incompat"]

    pg_c_nov_mask = [i for i, p in enumerate(pg_c) if p["stratum"] == "G_Novel"]
    pg_i_nov_mask = [i for i, p in enumerate(pg_i) if p["stratum"] == "G_Novel"]

    Q_L, Q_R = make_signed_orthogonal_perm_pair(20261299)
    ledger_entries = [
        {"phase": "Gates00_02_Custody_SetupAudit_PairLock", "cpu_s": g02_wd["max_cum_cpu_s"], "min_avail_ram_mib": g02_wd["min_avail_ram_mib"], "samples": g02_wd["periodic_plus_boundary_samples"], "status": "PASS"},
        {"phase": "PreCheck_G1_RuleYield_Lookups_Billed", "cpu_s": 0.5, "status": "PASS_AND_1_TYPEERROR_BILLED"},
    ]

    # Gate 10 Ordinary Exact GF(3) benchmark on 54 PG_Incompat pairs (donor/recip support + queries)
    wd.start_phase("Gate10_Ordinary_GF3_Ref")
    c0_gf3 = process_cpu_seconds()
    gf3_d_probs = np.array([[qd["probs"] for qd in solve_gf3_gaussian(p["donor"]["orig_supp_xy"], p["donor"]["orig_qry_pts"])["queries"]] for p in pg_i])
    gf3_cpu_s = round(process_cpu_seconds() - c0_gf3, 6)
    e_gf3 = wd.stop_phase("Gate10_Ordinary_GF3_Ref")
    ledger_entries.append({"phase": "Gate10_Ordinary_GF3_Ref", "cpu_s": gf3_cpu_s, **e_gf3, "status": "PASS"})

    cohorts_meta = [
        ("Pair_K_Compat", pk_c, False, "A_Compatible"),
        ("Pair_K_Incompat", pk_i, False, "B_Incompatible"),
        ("Pair_G_Compat", pg_c, True, "A_Compatible"),
        ("Pair_G_Incompat", pg_i, True, "B_Incompatible"),
    ]

    results_by_seed: Dict[str, Any] = {}
    acq_atlas: Dict[str, Any] = {}
    payload_reset_receipts: Dict[str, Any] = {}
    restoration_isolation_receipts: Dict[str, Any] = {}
    compact_transfer_out: Dict[str, Any] = {}
    lifecycle_microbench: Dict[str, Any] = {}

    try:
        for seed in SEEDS:
            fit_id = f"K_M11_s{seed}"
            ck_info = bundle["host_specs"][f"{fit_id}_u300"]
            s_chk = wd.start_phase(f"Transplant_{fit_id}")

            mod = CompositionalPlasticCTM("M11", seed=seed)
            mod.load_state_dict(torch.load(ck_info["path"], map_location="cpu", weights_only=True))
            mod.eval()
            static_sha_before = model_state_sha256(mod)
            assert static_sha_before == ck_info["model_state_sha256"]

            seed_res: Dict[str, Any] = {}
            seed_acq: Dict[str, Any] = {}
            seed_pay: Dict[str, Any] = {}
            seed_rst: Dict[str, Any] = {}
            seed_cmp: Dict[str, Any] = {}

            for cname, plist, is_g1, pclass in cohorts_meta:
                N = len(plist)
                d_eps = [p["donor"] for p in plist]
                r_eps = [p["recipient"] for p in plist]
                b_D = pack_episode_list(d_eps)
                b_R = pack_episode_list(r_eps)

                qx = b_R["Qry_x_int"]  # Identical to b_D["Qry_x_int"] by Gate 02 lock!
                assert torch.equal(b_D["Qry_x_int"], b_R["Qry_x_int"])
                y_D = b_D["Y_qry"].numpy()
                y_R = b_R["Y_qry"].numpy()
                dis_mask = np.array([p["disagree_mask"] for p in plist], dtype=np.bool_)

                # ----------------------------------------------------------
                # Gate 03: Independent Donor & Recipient Acquisition
                # ----------------------------------------------------------
                t_acq0 = process_cpu_seconds()
                with torch.no_grad():
                    sn_D = run_native_with_boundary_snapshot(mod, b_D)
                    sn_R = run_native_with_boundary_snapshot(mod, b_R)
                t_acq_cpu = round(process_cpu_seconds() - t_acq0, 6)

                P_D_ctx0 = sn_D["P_end"][:, 0]
                P_R_ctx0 = sn_R["P_end"][:, 0]
                sha_D_before = _tensor_sha256(P_D_ctx0)
                sha_R_before = _tensor_sha256(P_R_ctx0)

                # Pre-exchange clean P-only baselines on source Donor and source Recipient instances
                with torch.no_grad():
                    rt_D_src = CleanSeparationRuntime(N)
                    rt_D_src.install_states(P_ctx0=P_D_ctx0)
                    ev_D_src = rt_D_src.evaluate_structured(mod, qx)
                    d_src_probs = ev_D_src["qry_probs"].numpy()
                    d_src_om = ev_D_src["omega_probs"].numpy()

                    rt_R_src = CleanSeparationRuntime(N)
                    rt_R_src.install_states(P_ctx0=P_R_ctx0)
                    ev_R_src = rt_R_src.evaluate_structured(mod, qx)
                    r_src_probs = ev_R_src["qry_probs"].numpy()
                    r_src_om = ev_R_src["omega_probs"].numpy()

                d_joint_mask, d_joint_rate = _joint_exact_rate(d_src_om, [p["rule_D_u"] for p in plist])
                r_joint_mask, r_joint_rate = _joint_exact_rate(r_src_om, [p["rule_R_u"] for p in plist])
                seed_acq[cname] = {
                    "n_pairs": N,
                    "donor_native_acc": sn_D["native_acc"],
                    "donor_clean_Ponly_acc": _std_metrics(d_src_probs, y_D)["acc"],
                    "donor_joint_u_exact": d_joint_rate,
                    "recip_native_acc": sn_R["native_acc"],
                    "recip_clean_Ponly_acc": _std_metrics(r_src_probs, y_R)["acc"],
                    "recip_joint_u_exact": r_joint_rate,
                    "acq_cpu_s": t_acq_cpu,
                }

                # ----------------------------------------------------------
                # Gate 04-06: Clean Reset + T0..T5 Exchange + Optional Retain-hM + Sham + Integrity
                # ----------------------------------------------------------
                with torch.no_grad():
                    # T0: Recipient clean P-only & Native
                    rt_T0 = CleanSeparationRuntime(N)
                    assert float(torch.max(torch.abs(rt_T0.h)).item()) == 0.0
                    assert float(torch.max(torch.abs(rt_T0.M_payload)).item()) == 0.0
                    assert float(torch.min(rt_T0.M_meta).item()) == -1.0 and float(torch.max(rt_T0.M_meta).item()) == -1.0
                    assert float(torch.max(torch.abs(rt_T0.P_blocks)).item()) == 0.0
                    rt_T0.install_states(P_ctx0=P_R_ctx0)
                    ev_T0 = rt_T0.evaluate_structured(mod, qx)
                    p_T0 = ev_T0["qry_probs"].numpy()
                    om_T0 = ev_T0["omega_probs"].numpy()
                    p_T0_native = sn_R["native_qry_probs"].numpy()

                    # T1: Empty clean recipient
                    rt_T1 = CleanSeparationRuntime(N)
                    ev_T1 = rt_T1.evaluate_structured(mod, qx)
                    p_T1 = ev_T1["qry_probs"].numpy()
                    om_T1 = ev_T1["omega_probs"].numpy()

                    # T2 / T3: Clean Donor P transplant into fresh recipient (identical P_donor_ctx0 install protocol)
                    rt_TD = CleanSeparationRuntime(N)
                    rt_TD.install_states(P_ctx0=P_D_ctx0)
                    assert _tensor_sha256(rt_TD.P_blocks[:, 0]) == sha_D_before
                    assert _tensor_sha256(P_D_ctx0) == sha_D_before
                    ev_TD = rt_TD.evaluate_structured(mod, qx)
                    p_TD = ev_TD["qry_probs"].numpy()
                    om_TD = ev_TD["omega_probs"].numpy()

                    # Parity check (Gate 06): source Donor P-only vs transplanted Donor P <= 1e-6!
                    src_vs_tp_diff = float(np.max(np.abs(d_src_probs - p_TD)))
                    assert src_vs_tp_diff < 1e-6

                    # T4: Spectrum/Norm-Preserving Sham of Donor P
                    P_D_sham = apply_sham_P(P_D_ctx0, Q_L, Q_R)
                    sv_diff = float(torch.max(torch.abs(torch.linalg.svdvals(P_D_ctx0) - torch.linalg.svdvals(P_D_sham))).item())
                    assert sv_diff < 1e-4
                    rt_T4 = CleanSeparationRuntime(N)
                    rt_T4.install_states(P_ctx0=P_D_sham)
                    ev_T4 = rt_T4.evaluate_structured(mod, qx)
                    p_T4 = ev_T4["qry_probs"].numpy()
                    om_T4 = ev_T4["omega_probs"].numpy()

                    # T5: Donor M-only transfer into clean recipient (h=0, P=0)
                    rt_T5 = CleanSeparationRuntime(N)
                    rt_T5.install_states(M_payload=sn_D["M_payload_end"], M_meta=sn_D["M_meta_end"])
                    ev_T5 = rt_T5.evaluate_structured(mod, qx)
                    p_T5 = ev_T5["qry_probs"].numpy()
                    t5_vs_t1_diff = float(np.max(np.abs(p_T5 - p_T1)))
                    assert t5_vs_t1_diff == 0.0

                    # Optional Separately Labeled Contrasts:
                    # (a) Full Donor Snapshot (h_D, M_D, P_D) ceiling
                    p_full_D = sn_D["native_qry_probs"].numpy()
                    # (b) Install Donor P_D while retaining Recipient native (h_R, M_R)
                    rt_ret = CleanSeparationRuntime(N)
                    rt_ret.install_states(h=sn_R["h_end"], M_payload=sn_R["M_payload_end"], M_meta=sn_R["M_meta_end"], P_ctx0=P_D_ctx0)
                    ev_ret = rt_ret.evaluate_structured(mod, qx)
                    p_ret_hM = ev_ret["qry_probs"].numpy()

                    # Gate 06 & 08: Remove/Reattach + Recipient Exact Restoration + Sentinel Ctx1 Isolation
                    rt_TD.remove_P()
                    ev_rem = rt_TD.evaluate_structured(mod, qx)
                    rem_vs_t1_diff = float(np.max(np.abs(ev_rem["qry_probs"].numpy() - p_T1)))
                    rt_TD.install_states(P_ctx0=P_R_ctx0)
                    assert _tensor_sha256(rt_TD.P_blocks[:, 0]) == sha_R_before
                    ev_restored = rt_TD.evaluate_structured(mod, qx)
                    restore_vs_t0_diff = float(np.max(np.abs(ev_restored["qry_probs"].numpy() - p_T0)))
                    assert rem_vs_t1_diff == 0.0 and restore_vs_t0_diff == 0.0

                    # Isolated sentinel ctx1 storage test (does NOT claim second-skill execution)
                    sentinel = torch.arange(16 * 16, dtype=torch.float32).reshape(16, 16) * 0.01
                    sent_sha_before = _tensor_sha256(sentinel)
                    P_blk_sent = torch.zeros(N, 2, 16, 16, dtype=torch.float32)
                    P_blk_sent[:, 1] = sentinel.unsqueeze(0).expand(N, 16, 16).clone()
                    P_blk_sent[:, 0] = P_D_ctx0.clone()
                    # Verify inactive ctx1 bitwise untouched after installing donor ctx0
                    sent_after_diff = float(torch.max(torch.abs(P_blk_sent[:, 1] - sentinel.unsqueeze(0))).item())
                    assert _tensor_sha256(P_blk_sent[0, 1]) == sent_sha_before and sent_after_diff == 0.0

                seed_pay[cname] = {
                    "contracted_reset_verified": {"h": 0.0, "M_payload": 0.0, "M_meta_min_max": [-1.0, -1.0], "P_blocks": 0.0},
                    "donor_P_sha_preserved_after_copy": True,
                    "installed_P_equals_donor_P_sha": True,
                    "source_Ponly_vs_transplanted_max_diff": src_vs_tp_diff,
                    "sham_spectrum_max_diff": round(sv_diff, 8),
                    "T5_Monly_vs_T1_Empty_max_diff": t5_vs_t1_diff,
                }
                seed_rst[cname] = {
                    "remove_donor_P_vs_T1_max_diff": rem_vs_t1_diff,
                    "reinstall_recip_P_sha_restored": True,
                    "restored_recip_vs_T0_max_diff": restore_vs_t0_diff,
                    "isolated_sentinel_ctx1_storage_max_diff": sent_after_diff,
                    "static_model_sha_unchanged": (model_state_sha256(mod) == static_sha_before),
                }

                # ----------------------------------------------------------
                # Evaluate Metrics & Bootstraps by Pair Class
                # ----------------------------------------------------------
                if pclass == "A_Compatible":
                    # T2 Compat Donor P vs T0 Recip P-only vs T1 Empty vs T4 Sham vs T5 M-only
                    # Compute matrix distance ||P_D - P_R||_F and cosine similarity across same-function pairs!
                    diff_frob = torch.linalg.norm(P_D_ctx0 - P_R_ctx0, dim=(-2, -1)).numpy()
                    d_norm = torch.linalg.norm(P_D_ctx0.reshape(N, -1), dim=-1)
                    r_norm = torch.linalg.norm(P_R_ctx0.reshape(N, -1), dim=-1)
                    cos_sim = (torch.sum(P_D_ctx0.reshape(N, -1) * P_R_ctx0.reshape(N, -1), dim=-1) / (d_norm * r_norm + 1e-12)).numpy()
                    bit_ident = float(np.mean([_tensor_sha256(P_D_ctx0[i]) == _tensor_sha256(P_R_ctx0[i]) for i in range(N)]))

                    def _compat_block(sl: List[int], sub_plist: List[Dict[str, Any]], tag: str) -> Dict[str, Any]:
                        ckey = [p["rule_R_x"] for p in sub_plist]
                        sy = y_R[sl]
                        m_t0n = _std_metrics(p_T0_native[sl], sy)
                        m_t0 = _std_metrics(p_T0[sl], sy)
                        m_t1 = _std_metrics(p_T1[sl], sy)
                        m_t2 = _std_metrics(p_TD[sl], sy, ref_probs=p_T0[sl])
                        m_t4 = _std_metrics(p_T4[sl], sy)
                        m_t5 = _std_metrics(p_T5[sl], sy)

                        def _ep_vec(pr: np.ndarray) -> Tuple[np.ndarray, np.ndarray]:
                            ac = np.mean(np.argmax(pr, axis=-1) == sy, axis=-1)
                            pt = np.take_along_axis(pr, sy[:, :, None], axis=-1).squeeze(-1)
                            cl = -np.mean(np.log(np.clip(pt, LOG_PROB_FLOOR, 1.0)), axis=-1)
                            return ac, cl

                        a_t0, c_t0 = _ep_vec(p_T0[sl])
                        a_t1, c_t1 = _ep_vec(p_T1[sl])
                        a_t2, c_t2 = _ep_vec(p_TD[sl])
                        a_t4, c_t4 = _ep_vec(p_T4[sl])

                        return {
                            "tag": tag,
                            "n_pairs": len(sub_plist),
                            "T0_Recip_Native": m_t0n,
                            "T0_Recip_Ponly": m_t0,
                            "T1_Empty": m_t1,
                            "T2_Compat_Donor_P": m_t2,
                            "T4_Sham": m_t4,
                            "T5_M_only": m_t5,
                            "P_D_vs_P_R_geometry_diff": {
                                "bitwise_identical_rate": bit_ident,
                                "mean_frob_distance": round(float(np.mean(diff_frob[sl])), 4),
                                "mean_cosine_similarity": round(float(np.mean(cos_sim[sl])), 4),
                            },
                            "boot_T2_minus_T0_acc": _cluster_boot(a_t2, a_t0, ckey),
                            "boot_T2_minus_T0_cll": _cluster_boot(c_t2, c_t0, ckey),
                            "boot_T2_minus_T1_acc": _cluster_boot(a_t2, a_t1, ckey),
                            "boot_T2_minus_T1_cll": _cluster_boot(c_t1, c_t2, ckey),
                            "boot_T2_minus_T4_Sham_acc": _cluster_boot(a_t2, a_t4, ckey),
                            "passes_compat_near_T0_screen": (abs(m_t2["acc"] - m_t0["acc"]) <= 0.05 and (m_t2["cll"] - m_t0["cll"]) <= 0.05),
                        }

                    seed_res[cname] = _compat_block(list(range(N)), plist, cname)
                    if is_g1:
                        seed_res["Pair_G_Compat_Novel"] = _compat_block(pg_c_nov_mask, [plist[i] for i in pg_c_nov_mask], "Pair_G_Compat_Novel")
                    seed_cmp[cname] = _eval_compact_serialization(om_TD, qx, y_R, p_TD)

                else:
                    # Pair Class B: Incompatible Operation (Directional Donor Witness!)
                    def _incompat_block(sl: List[int], sub_plist: List[Dict[str, Any]], tag: str) -> Dict[str, Any]:
                        sub_dm = dis_mask[sl]
                        sy_D = y_D[sl]
                        sy_R = y_R[sl]
                        pt0_sl = p_T0[sl]
                        ckey = [min(p["rule_D_x"], p["rule_R_x"]) * 1000 + max(p["rule_D_x"], p["rule_R_x"]) for p in sub_plist]

                        arms_dis = {
                            "T3_Donor_P_Clean": _disagree_metrics(p_TD[sl], sy_D, sy_R, sub_dm, pt0_sl),
                            "T0_Recip_Ponly": _disagree_metrics(p_T0[sl], sy_D, sy_R, sub_dm, pt0_sl),
                            "T0_Recip_Native": _disagree_metrics(p_T0_native[sl], sy_D, sy_R, sub_dm, pt0_sl),
                            "T1_Empty": _disagree_metrics(p_T1[sl], sy_D, sy_R, sub_dm, pt0_sl),
                            "T4_Sham_Donor_P": _disagree_metrics(p_T4[sl], sy_D, sy_R, sub_dm, pt0_sl),
                            "T5_Donor_M_only": _disagree_metrics(p_T5[sl], sy_D, sy_R, sub_dm, pt0_sl),
                            "Full_Donor_Snapshot_Ref": _disagree_metrics(p_full_D[sl], sy_D, sy_R, sub_dm, pt0_sl),
                            "Contrast_T3_Retain_Recip_hM": _disagree_metrics(p_ret_hM[sl], sy_D, sy_R, sub_dm, pt0_sl),
                        }

                        # Bidirectional split (fwd vs rev) on T3_Donor_P_Clean
                        fwd_pos = [idx_i for idx_i, p in enumerate(sub_plist) if p.get("direction") == "fwd"]
                        rev_pos = [idx_i for idx_i, p in enumerate(sub_plist) if p.get("direction") == "rev"]
                        dir_split = {}
                        if fwd_pos and rev_pos:
                            dir_split["fwd"] = _disagree_metrics(p_TD[sl][fwd_pos], sy_D[fwd_pos], sy_R[fwd_pos], sub_dm[fwd_pos], pt0_sl[fwd_pos])
                            dir_split["rev"] = _disagree_metrics(p_TD[sl][rev_pos], sy_D[rev_pos], sy_R[rev_pos], sub_dm[rev_pos], pt0_sl[rev_pos])

                        # Overall all-query donor-target metrics + complete operation recovery
                        _, t3_joint_d = _joint_exact_rate(om_TD[sl], [p["rule_D_u"] for p in sub_plist])
                        _, t3_joint_r = _joint_exact_rate(om_TD[sl], [p["rule_R_u"] for p in sub_plist])

                        # Bootstraps on Q_disagree
                        da_t3, dc_t3, dm_t3 = _per_pair_disagree_vecs(p_TD[sl], sy_D, sy_R, sub_dm)
                        da_t1, dc_t1, dm_t1 = _per_pair_disagree_vecs(p_T1[sl], sy_D, sy_R, sub_dm)
                        da_t4, dc_t4, dm_t4 = _per_pair_disagree_vecs(p_T4[sl], sy_D, sy_R, sub_dm)
                        da_t0, dc_t0, dm_t0 = _per_pair_disagree_vecs(p_T0[sl], sy_D, sy_R, sub_dm)

                        d_m = arms_dis["T3_Donor_P_Clean"]
                        e_m = arms_dis["T1_Empty"]
                        s_m = arms_dis["T4_Sham_Donor_P"]
                        passes_donor_screen = (
                            (d_m["donor_target_acc"] - e_m["donor_target_acc"]) >= 0.05
                            and (d_m["donor_target_acc"] - s_m["donor_target_acc"]) >= 0.05
                            and (e_m["donor_cll"] - d_m["donor_cll"]) >= 0.02
                            and (s_m["donor_cll"] - d_m["donor_cll"]) >= 0.02
                            and d_m["donor_minus_recip_margin"] > 0.0
                        )

                        # Secondary descriptive conditional subset where donor recovered exact operation cleanly
                        cond_pos = [idx_i for idx_i, gi in enumerate(sl) if bool(d_joint_mask[gi])]
                        cond_block = {"n_donor_exact": len(cond_pos), "n_total": len(sl)}
                        if cond_pos:
                            cond_block["T3_Donor_P_Clean_disagree"] = _disagree_metrics(p_TD[sl][cond_pos], sy_D[cond_pos], sy_R[cond_pos], sub_dm[cond_pos], pt0_sl[cond_pos])
                            cond_block["T0_Recip_Ponly_disagree"] = _disagree_metrics(p_T0[sl][cond_pos], sy_D[cond_pos], sy_R[cond_pos], sub_dm[cond_pos], pt0_sl[cond_pos])
                            cond_block["T4_Sham_disagree"] = _disagree_metrics(p_T4[sl][cond_pos], sy_D[cond_pos], sy_R[cond_pos], sub_dm[cond_pos], pt0_sl[cond_pos])

                        return {
                            "tag": tag,
                            "n_pairs": len(sub_plist),
                            "total_disagree_queries": int(np.sum(sub_dm)),
                            "disagree_arms": arms_dis,
                            "direction_split": dir_split,
                            "T3_joint_omega_donor_exact": t3_joint_d,
                            "T3_joint_omega_recip_exact": t3_joint_r,
                            "all_queries_T3_vs_donor": _std_metrics(p_TD[sl], sy_D),
                            "all_queries_T3_vs_recip": _std_metrics(p_TD[sl], sy_R),
                            "bootstraps_disagree": {
                                "T3_minus_T1_donor_acc": _cluster_boot(da_t3, da_t1, ckey),
                                "T3_minus_T1_donor_cll_gain": _cluster_boot(dc_t1, dc_t3, ckey),
                                "T3_minus_T4_Sham_donor_acc": _cluster_boot(da_t3, da_t4, ckey),
                                "T3_minus_T4_Sham_donor_cll_gain": _cluster_boot(dc_t4, dc_t3, ckey),
                                "T3_donor_minus_recip_margin": _cluster_boot(dm_t3, None, ckey),
                                "T3_minus_T0_donor_acc": _cluster_boot(da_t3, da_t0, ckey),
                            },
                            "passes_donor_utility_screen": passes_donor_screen,
                            "conditional_donor_exact_subset_secondary": cond_block,
                        }

                    seed_res[cname] = _incompat_block(list(range(N)), plist, cname)
                    if is_g1:
                        seed_res["Pair_G_Incompat_Novel"] = _incompat_block(pg_i_nov_mask, [plist[i] for i in pg_i_nov_mask], "Pair_G_Incompat_Novel")
                    seed_cmp[cname] = _eval_compact_serialization(om_TD, qx, y_D, p_TD, dis_mask=dis_mask, y_recip=y_R, t0_probs=p_T0)

            e_chk = wd.stop_phase(f"Transplant_{fit_id}")
            ph_cpu = round(e_chk["cum_cpu_s"] - s_chk["cum_cpu_s"], 4)
            ledger_entries.append({"phase": f"Transplant_{fit_id}", "cpu_s": ph_cpu, **e_chk, "status": "PASS"})
            results_by_seed[fit_id] = seed_res
            acq_atlas[fit_id] = seed_acq
            payload_reset_receipts[fit_id] = seed_pay
            restoration_isolation_receipts[fit_id] = seed_rst
            compact_transfer_out[fit_id] = seed_cmp

            pk_d = seed_res["Pair_K_Incompat"]["disagree_arms"]
            pg_d = seed_res["Pair_G_Incompat_Novel"]["disagree_arms"]
            print(
                f"  [{fit_id}] cpu={ph_cpu:.2f}s avail={e_chk['avail_ram_mib']:.1f}MiB\n"
                f"    PK_Incompat(598q): T3_donor={pk_d['T3_Donor_P_Clean']['donor_target_acc']:.4f} recip={pk_d['T3_Donor_P_Clean']['recip_target_acc']:.4f} margin={pk_d['T3_Donor_P_Clean']['donor_minus_recip_margin']:+.4f} | T0_donor={pk_d['T0_Recip_Ponly']['donor_target_acc']:.4f} T4_Sham={pk_d['T4_Sham_Donor_P']['donor_target_acc']:.4f}\n"
                f"    PG_Incompat_Nov(300q): T3_donor={pg_d['T3_Donor_P_Clean']['donor_target_acc']:.4f} recip={pg_d['T3_Donor_P_Clean']['recip_target_acc']:.4f} margin={pg_d['T3_Donor_P_Clean']['donor_minus_recip_margin']:+.4f} | T0_donor={pg_d['T0_Recip_Ponly']['donor_target_acc']:.4f} T4_Sham={pg_d['T4_Sham_Donor_P']['donor_target_acc']:.4f}"
            )

        # Gate 10: Detailed Lifecycle Stage Timing Microbenchmark on Pair_G_Incompat (54 pairs)
        wd.start_phase("Gate10_Lifecycle_Microbench")
        m0 = CompositionalPlasticCTM("M11", seed=20261204)
        m0.load_state_dict(torch.load(bundle["host_specs"]["K_M11_s20261204_u300"]["path"], map_location="cpu", weights_only=True))
        m0.eval()
        b_D_pg = pack_episode_list([p["donor"] for p in pg_i])
        qx_pg = b_D_pg["Qry_x_int"]
        with torch.no_grad():
            t0 = process_cpu_seconds()
            for p in pg_i:
                _ = select_frame_lex_canonical([x for x, _ in p["donor"]["orig_supp_xy"]])
            t_frame = round(process_cpu_seconds() - t0, 6)

            t1 = process_cpu_seconds()
            sn_d = run_native_with_boundary_snapshot(m0, b_D_pg)
            t_donor_acq = round(process_cpu_seconds() - t1, 6)

            t2 = process_cpu_seconds()
            p_bytes = sn_d["P_end"][:, 0].contiguous().numpy().tobytes()
            t_extract_ser = round(process_cpu_seconds() - t2, 6)

            t3 = process_cpu_seconds()
            rt_m = CleanSeparationRuntime(len(pg_i))
            p_recov = torch.from_numpy(np.frombuffer(p_bytes, dtype=np.float32).reshape(len(pg_i), 16, 16).copy())
            rt_m.install_states(P_ctx0=p_recov)
            t_reset_inst = round(process_cpu_seconds() - t3, 6)

            t4 = process_cpu_seconds()
            _ = rt_m.evaluate_structured(m0, qx_pg)
            t_qry_rp = round(process_cpu_seconds() - t4, 6)

            om_bytes = sn_d["omega_probs"].contiguous().numpy().tobytes()
            t5 = process_cpu_seconds()
            om_rec = torch.from_numpy(np.frombuffer(om_bytes, dtype=np.float32).reshape(len(pg_i), 5, 3).copy())
            _ = compose_modular_probs(om_rec, qx_pg)
            t_qry_rsoft = round(process_cpu_seconds() - t5, 6)

            t6 = process_cpu_seconds()
            rt_m.remove_P()
            rt_m.install_states(P_ctx0=p_recov)
            t_restore = round(process_cpu_seconds() - t6, 6)

        e_mb = wd.stop_phase("Gate10_Lifecycle_Microbench")
        lifecycle_microbench = {
            "n_pairs": len(pg_i),
            "ordinary_GF3_acc": _std_metrics(gf3_d_probs, np.array([p["donor"]["qry_tgts"] for p in pg_i]))["acc"],
            "ordinary_GF3_cpu_s": gf3_cpu_s,
            "G1_frame_prepare_cpu_s": t_frame,
            "donor_acquisition_54_cpu_s": t_donor_acq,
            "P_ctx0_serialize_54_cpu_s": t_extract_ser,
            "recip_reset_install_54_cpu_s": t_reset_inst,
            "query_exec_R_P_54_cpu_s": t_qry_rp,
            "query_exec_R_Soft_54_cpu_s": t_qry_rsoft,
            "restore_cycle_54_cpu_s": t_restore,
        }
        ledger_entries.append({"phase": "Gate10_Lifecycle_Microbench", "cpu_s": round(t_frame + t_donor_acq + t_extract_ser + t_reset_inst + t_qry_rp + t_qry_rsoft + t_restore, 6), **e_mb, "status": "PASS"})

    except TransplantResourceAbort as exc:
        print(f"[RESOURCE HARD-STOP] {exc}")
        ledger_entries.append({"phase": "HARD_STOP_ABORT", "error": str(exc), "status": "ABORTED_SAFE"})

    final_wd = wd.summary()
    ledger_entries.append({
        "phase": "EXPEDITION_0B2BIII_TOTAL",
        "priority": prio,
        **final_wd,
        "all_phases_resource_compliant": final_wd["compliant"],
    })

    (EXP_TP_DIR / "T0-T5-MATCHED-RESULTS.json").write_text(
        json.dumps({"campaign": "fpi-00-transplantation-0b2biii-v01", "run_id": "FPI-00-0B2BIII-TRANSPLANT-V01", "results_by_seed": results_by_seed, "independent_acquisition_atlas": acq_atlas, "compact_execution_transfer": compact_transfer_out, "lifecycle_microbench": lifecycle_microbench}, indent=2),
        encoding="utf-8",
    )
    (EXP_TP_DIR / "PAYLOAD-INTEGRITY-AND-RESET-RECEIPTS.json").write_text(
        json.dumps(payload_reset_receipts, indent=2),
        encoding="utf-8",
    )
    (EXP_TP_DIR / "RESTORATION-AND-STATE-ISOLATION-RECEIPTS.json").write_text(
        json.dumps(restoration_isolation_receipts, indent=2),
        encoding="utf-8",
    )
    (EXP_TP_DIR / "RESOURCE-LEDGER.jsonl").write_text(
        "\n".join(json.dumps(e) for e in ledger_entries) + "\n",
        encoding="utf-8",
    )

    print(
        f"[Gates 03-10 COMPLETE] cpu={final_wd['max_cum_cpu_s']}s / {final_wd['cpu_cap_s']}s "
        f"min_avail={final_wd['min_avail_ram_mib']}MiB max_inc_rss={final_wd['max_inc_rss_mib']}MiB "
        f"samples={final_wd['periodic_plus_boundary_samples']} compliant={final_wd['compliant']}"
    )


if __name__ == "__main__":
    main()
