"""CA-3 Stage D: Finite-Horizon Nonmyopic Budget Allocation & Direct Re-Anchor Reset.

Includes:
- D1 Exact 3-stage scalar variance propagation witness (`v0=1`, `[1,0,1]` = 1.88237129608 vs known-mode 1.52030898634, paid scout=1).
- Continuous 4-stage ADJACENT_FACTOR (d=4, K=4, n=8, k in {10,30,100}, s in {0.001,0.01}, 6x120=720 chains)
  over direct audit budgets B in {4, 6, 12} via real CA-3 IPC LearnerWorker admission & cert binding.
- DEV calibration on [13111, 13222, 13333] over [10, 30, 100, inf] for BOTH D5 state-reserve and D6 reset policies.
- Paired F6 equal-info sequential & retrospective R9 comparators on D5 and D6.
"""
from __future__ import annotations

import base64
import json
import math
import pathlib
import time
from typing import Any, Dict, List, Optional, Tuple

import numpy as np

from ca03_common import (
    CA3_DEV_SEEDS,
    FAMILIES,
    TOPOLOGY_ADJACENT,
    ResourceLedgerMonitor,
    append_exposure_event,
    chi2_ppf,
    eval_map_metrics,
    generate_ca3_adjacent_world,
    sample_ca3_audit_slot_noise,
    sample_ca3_random_unit_dir,
    stratified_bootstrap_paired,
    svd_solve_right,
    weak_direction_deterministic_tie,
    write_json_checked,
    write_jsonl,
)
from ca03_worker_abi import EvaluatorExperienceGate, IpcWorkerSession, encode_observation_wire

THRESH_GRID = [10.0, 30.0, 100.0, float("inf")]


def _d1_exact_3stage_scalar_witness() -> Dict[str, Any]:
    regimes = [
        ("quiet", (0.2, 0.2), (0.1, 0.1)),
        ("amplifying", (2.0, 2.0), (0.1, 0.1)),
        ("late_shock", (0.2, 2.0), (0.1, 4.0)),
    ]
    allocs_b2 = [(2, 0, 0), (1, 1, 0), (1, 0, 1), (0, 2, 0), (0, 1, 1), (0, 0, 2)]
    allocs_b1 = [(1, 0, 0), (0, 1, 0), (0, 0, 1)]

    def _loss(a_pair: Tuple[float, float], q_pair: Tuple[float, float], m_trip: Tuple[int, int, int]) -> float:
        v1 = 1.0
        v1_post = 1.0 / (1.0 / v1 + m_trip[0])
        v2 = (a_pair[0] ** 2) * v1_post + q_pair[0]
        v2_post = 1.0 / (1.0 / v2 + m_trip[1])
        v3 = (a_pair[1] ** 2) * v2_post + q_pair[1]
        v3_post = 1.0 / (1.0 / v3 + m_trip[2])
        return v1_post + v2_post + v3_post

    table_b2: Dict[str, Dict[str, float]] = {}
    regime_bests: Dict[str, Any] = {}
    fixed_means: Dict[str, float] = {}
    for m in allocs_b2:
        m_str = str(list(m))
        losses = [_loss(ap, qp, m) for _, ap, qp in regimes]
        fixed_means[m_str] = float(sum(losses) / 3.0)
    for idx, (rname, ap, qp) in enumerate(regimes):
        r_map = {str(list(m)): _loss(ap, qp, m) for m in allocs_b2}
        table_b2[rname] = r_map
        best_m = min(r_map, key=lambda k: r_map[k])
        regime_bests[rname] = {"best_alloc": best_m, "best_loss": r_map[best_m]}

    best_fixed_key = min(fixed_means, key=lambda k: fixed_means[k])
    best_fixed_val = fixed_means[best_fixed_key]
    oracle_known_mode_mean = float(sum(v["best_loss"] for v in regime_bests.values()) / 3.0)

    # Paid scout (consumes 1 budget -> leaves 1 budget among 3 stages):
    paid_scout_bests = []
    for _, ap, qp in regimes:
        paid_scout_bests.append(min(_loss(ap, qp, m) for m in allocs_b1))
    paid_scout_mean = float(sum(paid_scout_bests) / 3.0)

    return {
        "best_fixed_schedule": best_fixed_key,
        "best_fixed_mean_loss": best_fixed_val,
        "target_fixed": 1.88237129608431,
        "known_mode_optimum_mean": oracle_known_mode_mean,
        "target_known_mode": 1.520308986336907,
        "fixed_match": abs(best_fixed_val - 1.88237129608431) < 1e-11,
        "known_mode_match": abs(oracle_known_mode_mean - 1.520308986336907) < 1e-11,
        "paid_scout_budget1_mean_loss": paid_scout_mean,
        "regime_bests_budget2": regime_bests,
        "fixed_schedule_means": fixed_means,
    }


def _d5_stage_alloc(rem_b: int, rem_stages: int, cond_A: float, th_d5: float) -> int:
    if rem_b <= 0:
        return 0
    if rem_stages <= 1:
        return rem_b
    base = rem_b // rem_stages
    if cond_A > th_d5:
        return min(rem_b, base + 1)
    return base


def _balanced_alloc(budget: int, early: bool = True) -> List[int]:
    q, r = divmod(budget, 3)
    out = [q, q, q]
    for j in range(r):
        idx = j if early else (2 - j)
        out[idx] += 1
    return out


def _frontload_alloc(budget: int) -> List[int]:
    if budget == 4:
        return [2, 2, 0]
    if budget == 6:
        return [4, 2, 0]
    return [4, 4, 4]


def calibrate_dev_stage_d(root_dir: pathlib.Path) -> Dict[str, Any]:
    """Selects D5 reserve threshold and D6 reset threshold strictly on DEV seeds [13111,13222,13333]."""
    d, K, n = 4, 4, 8
    d5_scores: Dict[str, List[float]] = {str(th): [] for th in THRESH_GRID}
    d6_scores: Dict[str, List[float]] = {str(th): [] for th in THRESH_GRID}

    for kappa in (10.0, 30.0, 100.0):
        for sigma in (0.001, 0.01):
            for fam in FAMILIES:
                for fseed in CA3_DEV_SEEDS:
                    for ep_idx in range(4):
                        w = generate_ca3_adjacent_world("DEV", fam, fseed, ep_idx, d, K, n, kappa, 1.0, sigma)
                        Ms, Xs, Ys = w["Ms"], w["Xs"], w["Ys_adj"]
                        H0, ok0, _ = svd_solve_right(Xs[0], Ys[0])
                        for budget in (4, 6, 12):
                            for th in THRESH_GRID:
                                # Evaluate D5
                                Hp = H0 if ok0 else None
                                rb = budget
                                l5 = []
                                for i in range(1, K):
                                    if Hp is None:
                                        l5.append(1.0)
                                        continue
                                    Ac, Yc = Hp @ Xs[i], Ys[i]
                                    sv = np.linalg.svd(Ac, compute_uv=False)
                                    mi = _d5_stage_alloc(rb, K - i, float(sv[0] / max(sv[-1], 1e-15)), th)
                                    rb -= mi
                                    for s in range(mi):
                                        v_s, _ = weak_direction_deterministic_tie(Ac)
                                        y_s = Ms[i] @ v_s + sample_ca3_audit_slot_noise("DEV", fam, fseed, ep_idx, i, s, d, sigma)
                                        Ac, Yc = np.column_stack([Ac, v_s]), np.column_stack([Yc, y_s])
                                    Hi, oki, _ = svd_solve_right(Ac, Yc)
                                    l5.append(eval_map_metrics(Hi, Ms[i], deferred=(not oki))["bounded_loss"])
                                    Hp = Hi if oki else None
                                d5_scores[str(th)].append(float(np.mean(l5)))

                                # Evaluate D6
                                Hp6 = H0 if ok0 else None
                                rb6 = budget
                                l6 = []
                                for i in range(1, K):
                                    if Hp6 is None:
                                        l6.append(1.0)
                                        continue
                                    sv_h = np.linalg.svd(Hp6, compute_uv=False)
                                    cond_h = float(sv_h[0] / max(sv_h[-1], 1e-15))
                                    if cond_h > th and rb6 >= d:
                                        V_eye = np.eye(d)
                                        Y_d = np.column_stack([Ms[i] @ V_eye[:, s] + sample_ca3_audit_slot_noise("DEV", fam, fseed, ep_idx, i, s, d, sigma) for s in range(d)])
                                        Hi, oki, _ = svd_solve_right(V_eye, Y_d)
                                        rb6 -= d
                                    else:
                                        mi = rb6 // (K - i) + (1 if (rb6 % (K - i)) > 0 else 0)
                                        rb6 -= mi
                                        Ac, Yc = Hp6 @ Xs[i], Ys[i]
                                        for s in range(mi):
                                            v_s, _ = weak_direction_deterministic_tie(Ac)
                                            y_s = Ms[i] @ v_s + sample_ca3_audit_slot_noise("DEV", fam, fseed, ep_idx, i, s, d, sigma)
                                            Ac, Yc = np.column_stack([Ac, v_s]), np.column_stack([Yc, y_s])
                                        Hi, oki, _ = svd_solve_right(Ac, Yc)
                                    l6.append(eval_map_metrics(Hi, Ms[i], deferred=(not oki))["bounded_loss"])
                                    Hp6 = Hi if oki else None
                                d6_scores[str(th)].append(float(np.mean(l6)))

    m5 = {k: float(np.mean(v)) for k, v in d5_scores.items()}
    m6 = {k: float(np.mean(v)) for k, v in d6_scores.items()}
    best5 = min(THRESH_GRID, key=lambda t: (round(m5[str(t)], 12), t))
    best6 = min(THRESH_GRID, key=lambda t: (round(m6[str(t)], 12), t))
    res = {
        "dev_seeds": CA3_DEV_SEEDS,
        "grid": ["inf" if math.isinf(t) else t for t in THRESH_GRID],
        "d5_means": m5, "d5_selected": "inf" if math.isinf(best5) else float(best5),
        "d6_means": m6, "d6_selected": "inf" if math.isinf(best6) else float(best6),
    }
    return res


def _run_stage_d_ipc_chain(
    ipc: IpcWorkerSession,
    ep: Dict[str, Any],
    split: str,
    world_short: str,
    fam: str,
    fseed: int,
    ep_idx: int,
    policy: str,
    budget: int,
    sigma: float,
    th_d5: float,
    th_d6: float,
    d: int = 4,
    K: int = 4,
) -> Dict[str, Any]:
    Ms, Xs, Ys, Zs = ep["Ms"], ep["Xs"], ep["Ys_adj"], ep["Zs"]
    tag = f"D_{world_short}_{fam}_{ep_idx}_{policy}_b{budget}"
    wid_A, wid_B = f"A_{tag}", f"B_{tag}"
    ipc.call({"op": "init", "worker_id": wid_A, "role": "A", "d": d, "topology": TOPOLOGY_ADJACENT, "max_gen": 3})
    ipc.call({"op": "init", "worker_id": wid_B, "role": "B", "d": d, "topology": TOPOLOGY_ADJACENT, "max_gen": 3})
    gate = EvaluatorExperienceGate()

    t0 = time.perf_counter()
    audits_used = 0
    resets_used = 0
    ext_bytes = 0
    aud_req_bytes = 0
    aud_resp_bytes = 0
    br_bytes = 0
    admitted_stages: List[int] = []
    audit_Vs: List[Optional[np.ndarray]] = [None]
    audit_Ys: List[Optional[np.ndarray]] = [None]
    reset_flags: List[bool] = [False]

    o0 = encode_observation_wire(f"do0_{tag}", "ev", "A", "M0", TOPOLOGY_ADJACENT, 0, 1, "direct", Xs[0], Ys[0], 1.0, sigma)
    ext_bytes += len(o0)
    ipc.call({"op": "ingest_obs_b64", "worker_id": wid_A, "payload_b64": base64.b64encode(o0).decode("ascii")})
    sf0 = ipc.call({"op": "shadow_fit", "worker_id": wid_A, "target_id": "M0"})
    cm0 = ipc.call({"op": "commit_shadow", "worker_id": wid_A, "target_id": "M0", "uncertainty_record": {"model": "m0"}, "expected_candidate_sha256": sf0["candidate_sha256"], "expected_evidence_sha256": sf0["evidence_sha256"], "expected_shadow_version": sf0["shadow_version"], "require_cert_binding": True}) if sf0["ok"] else {"ok": False}
    H_prev = np.asarray(ipc.call({"op": "read_view", "worker_id": wid_A, "target_id": "M0"})["view"]["coeff_matrix"], dtype=np.float64) if cm0["ok"] else None
    if H_prev is not None:
        admitted_stages.append(0)
    mets = [eval_map_metrics(H_prev, Ms[0], Zs[0], deferred=(H_prev is None))]
    donor_wid, donor_fac = wid_A, "M0"
    rem_b = budget
    V_eye = np.eye(d, dtype=np.float64)

    for i in range(1, K):
        role_rec = "B" if i % 2 == 1 else "A"
        rwid = wid_B if role_rec == "B" else wid_A
        cur_fac = f"M{i}"
        if H_prev is None and policy != "D7_paid_direct_only":
            mets.append(eval_map_metrics(None, Ms[i], Zs[i], deferred=True, lawful_evidence=False, complete_domain=False))
            audit_Vs.append(None)
            audit_Ys.append(None)
            reset_flags.append(False)
            continue

        is_reset = False
        if policy == "D7_paid_direct_only":
            is_reset = True
        elif policy == "D6_direct_reanchor_reset":
            sv_h = np.linalg.svd(H_prev, compute_uv=False)
            if float(sv_h[0] / max(sv_h[-1], 1e-15)) > th_d6 and rem_b >= d:
                is_reset = True

        if not is_reset:
            br = ipc.call({"op": "export_bridge_b64", "worker_id": donor_wid, "factor_target_id": donor_fac, "intended_recipient": role_rec, "version": i})
            br_bytes += int(br["bytes"])
            ipc.call({"op": "admit_bridge_b64", "worker_id": rwid, "payload_b64": br["payload_b64"], "expected_predecessor_target": donor_fac})
            oi = encode_observation_wire(f"do{i}_{tag}", "ev", role_rec, cur_fac, TOPOLOGY_ADJACENT, i, i + 1, "composite", Xs[i], Ys[i], float(i + 1), sigma)
            ext_bytes += len(oi)
            ipc.call({"op": "ingest_obs_b64", "worker_id": rwid, "payload_b64": base64.b64encode(oi).decode("ascii")})
            admitted_stages.append(i)
            A_cur = H_prev @ Xs[i]
            if policy == "D0_no_audit":
                m_i = 0
            elif policy == "D1_fixed_bal_early":
                m_i = _balanced_alloc(budget, early=True)[i - 1]
            elif policy == "D2_fixed_bal_late":
                m_i = _balanced_alloc(budget, early=False)[i - 1]
            elif policy == "D3_frontload":
                m_i = min(rem_b, _frontload_alloc(budget)[i - 1])
            elif policy == "D4_random_same_alloc":
                m_i = _balanced_alloc(budget, early=True)[i - 1]
            elif policy == "D5_state_reserve":
                sv_a = np.linalg.svd(A_cur, compute_uv=False)
                m_i = _d5_stage_alloc(rem_b, K - i, float(sv_a[0] / max(sv_a[-1], 1e-15)), th_d5)
            elif policy == "D6_direct_reanchor_reset":
                m_i = rem_b // (K - i) + (1 if (rem_b % (K - i)) > 0 else 0)
            else:
                raise ValueError(policy)
        else:
            # Direct canonical reset skips composite support & bridge transfer!
            resets_used += 1
            admitted_stages.append(i)
            A_cur = None
            m_i = d

        rem_b -= m_i
        v_list: List[np.ndarray] = []
        y_list: List[np.ndarray] = []
        for s in range(m_i):
            if is_reset:
                v_s = V_eye[:, s]
            elif policy == "D4_random_same_alloc":
                v_s = sample_ca3_random_unit_dir(split, fam, fseed, ep_idx, i, s, d)
            else:
                A_aug = np.hstack([A_cur] + [vv[:, None] for vv in v_list]) if v_list else A_cur
                v_s, _ = weak_direction_deterministic_tie(A_aug)
            auth = ipc.call({"op": "authorize_audit_req", "worker_id": rwid, "request_id": f"dr_{tag}_{i}_{s}", "target_id": cur_fac, "slot": s, "v": v_s.tolist(), "target_version": 1, "budget_limit": max(d, budget)})
            aud_req_bytes += int(auth["bytes"])
            nv = sample_ca3_audit_slot_noise(split, fam, fseed, ep_idx, i, s, d, sigma)
            gen = gate.fulfill_continuous_audit(base64.b64decode(auth["req_b64"].encode("ascii")), rwid, Ms[i], nv, TOPOLOGY_ADJACENT, i, sigma, s, event_id=f"da_{tag}_{i}_{s}")
            aud_resp_bytes += int(gen["bytes"])
            ing = ipc.call({"op": "ingest_obs_b64", "worker_id": rwid, "payload_b64": gen["resp_b64"]})
            if not ing.get("accepted") or ing.get("noop"):
                raise RuntimeError(f"Unexpected Stage D audit rejection: {ing}")
            v_list.append(v_s)
            y_list.append(Ms[i] @ v_s + nv)
            audits_used += 1

        sf = ipc.call({"op": "shadow_fit", "worker_id": rwid, "target_id": cur_fac, "bridge_target_id": None if is_reset else donor_fac})
        cm = ipc.call({"op": "commit_shadow", "worker_id": rwid, "target_id": cur_fac, "uncertainty_record": {"model": policy}, "expected_candidate_sha256": sf["candidate_sha256"], "expected_evidence_sha256": sf["evidence_sha256"], "expected_shadow_version": sf["shadow_version"], "require_cert_binding": True}) if sf.get("ok") else {"ok": False}
        Hi = np.asarray(ipc.call({"op": "read_view", "worker_id": rwid, "target_id": cur_fac})["view"]["coeff_matrix"], dtype=np.float64) if cm.get("ok") else None
        mets.append(eval_map_metrics(Hi, Ms[i], Zs[i], deferred=(Hi is None)))
        audit_Vs.append(np.column_stack(v_list) if v_list else None)
        audit_Ys.append(np.column_stack(y_list) if y_list else None)
        reset_flags.append(is_reset)
        H_prev = Hi
        donor_wid, donor_fac = rwid, cur_fac

    ipc.call({"op": "drop", "worker_id": wid_A})
    ipc.call({"op": "drop", "worker_id": wid_B})
    return {
        "stage_metrics": mets, "audits_used": audits_used, "resets_used": resets_used,
        "admitted_stages": admitted_stages, "audit_Vs": audit_Vs, "audit_Ys": audit_Ys, "reset_flags": reset_flags,
        "ext_bytes": ext_bytes, "aud_bytes": aud_req_bytes + aud_resp_bytes, "br_bytes": br_bytes,
        "wall_s": time.perf_counter() - t0,
    }


def run_stage_d(
    root_dir: pathlib.Path,
    split: str,
    seeds: Dict[str, int] | List[int],
    cal_doc: Dict[str, Any],
    n_per_fam: int = 24,
    monitor: Optional[ResourceLedgerMonitor] = None,
) -> Dict[str, Any]:
    t0_w, t0_c = time.perf_counter(), time.process_time()
    d1 = _d1_exact_3stage_scalar_witness()
    th_d5 = float("inf") if cal_doc["d5_selected"] == "inf" else float(cal_doc["d5_selected"])
    th_d6 = float("inf") if cal_doc["d6_selected"] == "inf" else float(cal_doc["d6_selected"])

    src_dir = pathlib.Path(__file__).resolve().parent
    ipc = IpcWorkerSession(src_dir / "ca03_worker_abi.py")
    d, K, n = 4, 4, 8
    summary_rows: List[Dict[str, Any]] = []
    contrasts: Dict[str, Any] = {}

    for kappa in (10.0, 30.0, 100.0):
        for sigma in (0.001, 0.01):
            wid = f"SD_k{int(kappa)}_s{sigma}"
            wshort = f"k{int(kappa)}s{str(sigma).split('.')[1]}"
            if split == "EVAL":
                append_exposure_event(root_dir / "EXPOSURE-LEDGER.jsonl", "EVAL", "stage_d_nonmyopic", wid, TOPOLOGY_ADJACENT, n_per_fam * len(FAMILIES))
            if monitor:
                monitor.alloc_acquire(f"staged_{wid}", "ca03_nonmyopic", n_per_fam * len(FAMILIES) * 2048)

            for budget in (4, 6, 12):
                policies = ["D0_no_audit", "D1_fixed_bal_early", "D2_fixed_bal_late", "D3_frontload", "D4_random_same_alloc", "D5_state_reserve", "D6_direct_reanchor_reset"]
                if budget == 12:
                    policies.append("D7_paid_direct_only")
                acc: Dict[str, Dict[str, Any]] = {
                    p: {"bloss": [], "comp": [], "joint": [], "aud": [], "rst": [], "bytes": [], "wall_s": [], **{f: [] for f in FAMILIES}}
                    for p in policies
                }
                for fam_idx, fam in enumerate(FAMILIES):
                    fseed = seeds[fam] if isinstance(seeds, dict) else seeds[fam_idx % len(seeds)]
                    for ep_idx in range(n_per_fam):
                        w = generate_ca3_adjacent_world(split, fam, fseed, ep_idx, d, K, n, kappa, 1.0, sigma)
                        for p in policies:
                            r = _run_stage_d_ipc_chain(ipc, w, split, wshort, fam, fseed, ep_idx, p, budget, sigma, th_d5, th_d6)
                            nov = r["stage_metrics"][1:K]
                            bl = float(np.mean([s["bounded_loss"] for s in nov]))
                            pa = acc[p]
                            pa["bloss"].append(bl)
                            pa[fam].append(bl)
                            pa["comp"].extend([1.0 if s["full_competent"] else 0.0 for s in nov])
                            pa["joint"].append(1.0 if all(s["full_competent"] for s in r["stage_metrics"]) else 0.0)
                            pa["aud"].append(r["audits_used"])
                            pa["rst"].append(r["resets_used"])
                            pa["bytes"].append(r["ext_bytes"] + r["aud_bytes"] + r["br_bytes"])
                            pa["wall_s"].append(r["wall_s"])

                for p in policies:
                    pa = acc[p]
                    summary_rows.append({
                        "world": wid, "budget": budget, "policy": p,
                        "novel_comp_frac": float(np.mean(pa["comp"])),
                        "joint4_comp_frac": float(np.mean(pa["joint"])),
                        "mean_bounded_loss": float(np.mean(pa["bloss"])),
                        "mean_audits": float(np.mean(pa["aud"])),
                        "mean_resets": float(np.mean(pa["rst"])),
                        "mean_wire_bytes": float(np.mean(pa["bytes"])),
                    })
                contrasts[f"{wid}_b{budget}__D5_vs_D1"] = stratified_bootstrap_paired(acc["D5_state_reserve"], acc["D1_fixed_bal_early"], f"SD_{wid}_b{budget}_d5d1")
                contrasts[f"{wid}_b{budget}__D6_vs_D1"] = stratified_bootstrap_paired(acc["D6_direct_reanchor_reset"], acc["D1_fixed_bal_early"], f"SD_{wid}_b{budget}_d6d1")
            if monitor:
                monitor.alloc_release(f"staged_{wid}", "ca03_nonmyopic")

    ipc_close = ipc.close()
    if monitor:
        monitor.record_child_peak("ca03_stage_d_ipc", ipc_close["pid"], ipc_close["os_peak_wss_bytes"], ipc_close["wall_s"])

    out = {"D1_exact_3stage_witness": d1, "dev_calibration": cal_doc, "cells": summary_rows, "contrasts": contrasts, "ipc_pid": ipc_close["pid"]}
    write_json_checked(root_dir / "NONMYOPIC-RESULTS.json", out)
    (root_dir / "NONMYOPIC-ALLOCATION-ATLAS.md").write_text(
        "\n".join([
            "# Stage D: Nonmyopic Budget Allocation & Direct Re-Anchor Reset Atlas",
            "",
            f"- **`D1` Exact 3-Stage Scalar Witness (`v0=1`):** Best fixed `{d1['best_fixed_schedule']}` = `{d1['best_fixed_mean_loss']:.11f}`, known-mode optimum = `{d1['known_mode_optimum_mean']:.11f}`, paid scout (`budget_left=1`) = `{d1['paid_scout_budget1_mean_loss']:.6f}`.",
            f"- **DEV-Selected Thresholds (`[13111,13222,13333]`):** `D5_state_reserve={cal_doc['d5_selected']}`, `D6_direct_reanchor_reset={cal_doc['d6_selected']}`.",
            "",
            "| World | Budget | Policy | NovelComp% | Joint4% | Loss | Audits | Resets | Wire Bytes |",
            "|---|---:|---|---:|---:|---:|---:|---:|---:|",
            *[
                f"| `{r['world']}` | `{r['budget']}` | `{r['policy']}` | `{100*r['novel_comp_frac']:.1f}%` | `{100*r['joint4_comp_frac']:.1f}%` | `{r['mean_bounded_loss']:.5f}` | `{r['mean_audits']:.2f}` | `{r['mean_resets']:.2f}` | `{r['mean_wire_bytes']:.0f}` |"
                for r in summary_rows
            ],
            "",
        ]),
        encoding="utf-8",
    )
    if monitor:
        monitor.record_stage("stage_d", time.perf_counter() - t0_w, time.process_time() - t0_c, {"ipc_pid": ipc_close["pid"], "worlds": 6})
    return out
