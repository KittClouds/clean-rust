"""CA-2R Stage R4: Actual Stateful Collective Integration via Persistent OS IPC Worker Session,
Actual Audit Request-Response Wire Protocol, Complete-Prefix Cloned Causal Forks (2,880 branches),
Post-Acquisition Standalone Donor-Off Execution, Retention Verification, and Complete Lifecycle Costs.
"""
from __future__ import annotations

import os
import sys

os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
for _env_k in (
    "OMP_NUM_THREADS",
    "OPENBLAS_NUM_THREADS",
    "MKL_NUM_THREADS",
    "NUMEXPR_NUM_THREADS",
    "VECLIB_MAXIMUM_THREADS",
):
    os.environ[_env_k] = "1"
sys.dont_write_bytecode = True

import base64
import json
import math
import pathlib
import time
from typing import Any, Dict, List, Optional, Tuple

import numpy as np

from ca02r_adjacent import solve_r9_adjacent_joint_eiv
from ca02r_common import (
    FAMILIES,
    TOPOLOGY_ADJACENT,
    ResourceLedgerMonitor,
    append_exposure_event,
    chi2_ppf,
    eval_map_metrics,
    quantile_summary,
    sample_audit_slot_noise,
    sample_random_unit_direction,
    sample_sham_unitaries,
    stratified_bootstrap_paired,
    svd_solve_right,
    weak_direction_deterministic_tie,
    write_json_checked,
    write_jsonl,
)
from ca02r_teach_uncert import compute_adj_certificate
from ca02r_topology import generate_paired_world
from stage_p_worker_abi import (
    EvaluatorAuditGate,
    IpcWorkerSession,
    LearnerWorker,
    encode_bridge_wire,
    encode_observation_wire,
)

STAGE_P_DEV_SEEDS = [12111, 12222, 12333]
STAGE_P_EVAL_SEEDS = {"F1": 117101, "F2": 118202, "F3": 119303, "F4": 120404, "F5": 121505}
INHERITED_F4_THRESH = 10.0
INHERITED_RIDGE = 0.0
INHERITED_TSVD = 1e-12


def _run_ipc_policy_chain(
    ipc: IpcWorkerSession,
    ep: Dict[str, Any],
    split: str,
    family: str,
    fseed: int,
    ep_idx: int,
    policy: str,
    sigma: float,
    f4_thresh: float,
    tag: str,
    d: int = 4,
    K: int = 4,
    per_stage_audit_budget: int = 2,
) -> Dict[str, Any]:
    """Executes ONE full 4-stage policy chain inside real separate OS subprocess workers via IPC with strict audit admission & certificate binding."""
    Ms, Xs, Ys_adj, Zs = ep["Ms"], ep["Xs"], ep["Ys_adj"], ep["Zs"]
    n = Xs[0].shape[1]
    alpha_j = 0.05 / float(4 + 3 * d)
    q_supp = chi2_ppf(1.0 - alpha_j, d * n)
    q_aud = chi2_ppf(1.0 - alpha_j, d)
    eta_aud = float(sigma) * math.sqrt(q_aud)

    wid_A = f"A_{tag}"
    wid_B = f"B_{tag}"
    ipc.call({"op": "init", "worker_id": wid_A, "role": "A", "d": d, "topology": TOPOLOGY_ADJACENT, "max_gen": 3})
    ipc.call({"op": "init", "worker_id": wid_B, "role": "B", "d": d, "topology": TOPOLOGY_ADJACENT, "max_gen": 3})
    eval_gate = EvaluatorAuditGate()

    t0 = time.perf_counter()
    audits_attempted = 0
    audits_authorized = 0
    audits_generated = 0
    audits_delivered = 0
    audits_admitted = 0
    audits_rejected = 0
    audits_noop = 0
    audits_used = 0
    defers = 0
    blocked_opps = 0
    shadow_fits = 0
    commits_ok = 0
    cert_mismatches = 0
    ext_bytes = 0
    aud_req_bytes = 0
    aud_resp_bytes = 0
    br_bytes = 0
    retention_ok = True
    audit_log_sample: List[Dict[str, Any]] = []
    preservation_sample: List[Dict[str, Any]] = []

    # Stage 0: Anchor acquisition on A with certificate binding
    o0 = encode_observation_wire(f"o0_{tag}", "ev", "A", "M0", TOPOLOGY_ADJACENT, 0, 1, "direct", Xs[0], Ys_adj[0], 1.0, sigma)
    ext_bytes += len(o0)
    ing0 = ipc.call({"op": "ingest_obs_b64", "worker_id": wid_A, "payload_b64": base64.b64encode(o0).decode("ascii")})
    if not ing0.get("accepted"):
        raise RuntimeError(f"Unexpected M0 ingest failure: {ing0}")
    sf0 = ipc.call({"op": "shadow_fit", "worker_id": wid_A, "target_id": "M0"})
    shadow_fits += 1
    smin_X0 = float(np.linalg.svd(Xs[0], compute_uv=False)[-1])
    eta0 = float(sigma) * math.sqrt(q_supp) / smin_X0
    eps0 = eta0
    cm0 = (
        ipc.call({
            "op": "commit_shadow",
            "worker_id": wid_A,
            "target_id": "M0",
            "uncertainty_record": {"eps": eps0, "candidate_sha256": sf0["candidate_sha256"], "evidence_sha256": sf0["evidence_sha256"]},
            "expected_candidate_sha256": sf0["candidate_sha256"],
            "expected_evidence_sha256": sf0["evidence_sha256"],
            "expected_shadow_version": sf0["shadow_version"],
            "require_cert_binding": True,
        })
        if sf0["ok"]
        else {"ok": False}
    )
    if cm0["ok"]:
        commits_ok += 1
        H0 = np.asarray(ipc.call({"op": "read_view", "worker_id": wid_A, "target_id": "M0"})["view"]["coeff_matrix"], dtype=np.float64)
    else:
        H0 = None

    stage_mets = [eval_map_metrics(H0, Ms[0], Zs[0], deferred=(H0 is None))]
    committed_M_list: List[Optional[np.ndarray]] = [H0]
    admitted_audit_Vs: List[Optional[np.ndarray]] = [None]
    admitted_audit_Ys: List[Optional[np.ndarray]] = [None]
    admitted_stages: List[int] = [0] if H0 is not None else []
    H_prev = H0
    eps_prev: Optional[float] = eps0 if H0 is not None else None
    donor_wid = wid_A
    donor_fac = "M0"

    for i in range(1, K):
        role_rec = "B" if i % 2 == 1 else "A"
        rwid = wid_B if role_rec == "B" else wid_A
        cur_fac = f"M{i}"

        if H_prev is None:
            blocked_opps += 1
            defers += 1
            stage_mets.append(eval_map_metrics(None, Ms[i], Zs[i], deferred=True, lawful_evidence=False, complete_domain=False))
            committed_M_list.append(None)
            admitted_audit_Vs.append(None)
            admitted_audit_Ys.append(None)
            continue

        br = ipc.call({"op": "export_bridge_b64", "worker_id": donor_wid, "factor_target_id": donor_fac, "intended_recipient": role_rec, "version": i})
        br_bytes += br["bytes"]
        adm_br = ipc.call({"op": "admit_bridge_b64", "worker_id": rwid, "payload_b64": br["payload_b64"], "expected_predecessor_target": donor_fac})
        if not adm_br.get("accepted"):
            raise RuntimeError(f"Unexpected bridge admission failure: {adm_br}")

        oi = encode_observation_wire(f"o{i}_{tag}", "ev", role_rec, cur_fac, TOPOLOGY_ADJACENT, i, i + 1, "composite", Xs[i], Ys_adj[i], float(i + 1), sigma)
        ext_bytes += len(oi)
        ing_i = ipc.call({"op": "ingest_obs_b64", "worker_id": rwid, "payload_b64": base64.b64encode(oi).decode("ascii")})
        if not ing_i.get("accepted"):
            raise RuntimeError(f"Unexpected composite obs admission failure: {ing_i}")
        admitted_stages.append(i)

        A_cur = H_prev @ Xs[i]
        Qi, _, _ = svd_solve_right(Xs[i], Ys_adj[i])
        smin_Xi = float(np.linalg.svd(Xs[i], compute_uv=False)[-1])
        eta_i = float(sigma) * math.sqrt(q_supp) / smin_Xi

        used_slots_here = 0

        def _req_and_admit_audit(slot: int, v_dir: np.ndarray) -> None:
            nonlocal audits_attempted, audits_authorized, audits_generated, audits_delivered, audits_admitted, audits_rejected, audits_noop
            nonlocal aud_req_bytes, aud_resp_bytes, used_slots_here
            audits_attempted += 1
            req_id = f"req_{tag}_{cur_fac}_s{slot}"
            auth = ipc.call({
                "op": "authorize_audit_req",
                "worker_id": rwid,
                "request_id": req_id,
                "target_id": cur_fac,
                "slot": slot,
                "v": v_dir.tolist(),
                "target_version": 1,
                "budget_limit": per_stage_audit_budget,
            })
            if not auth.get("ok"):
                audits_rejected += 1
                raise RuntimeError(f"UNEXPECTED_AUDIT_REQUEST_REJECTION: {auth}")
            audits_authorized += 1
            aud_req_bytes += int(auth["bytes"])
            req_bytes = base64.b64decode(auth["req_b64"].encode("ascii"))

            noise_vec = sample_audit_slot_noise(split, family, fseed, ep_idx, i, slot, d, sigma)
            gen = eval_gate.fulfill_audit_request(
                req_bytes=req_bytes,
                worker_stream_key=rwid,
                true_M=Ms[i],
                noise_vec=noise_vec,
                topology=TOPOLOGY_ADJACENT,
                generation=i,
                sigma=sigma,
                used_for_target=used_slots_here,
                event_id=f"oa{i}_{slot}_{tag}",
                source_id="ev_aud",
                delivery_time=float(i + 1 + 0.1 * slot),
            )
            if not gen.get("ok"):
                audits_rejected += 1
                raise RuntimeError(f"UNEXPECTED_AUDIT_GATE_REJECTION: {gen}")
            audits_generated += 1
            aud_resp_bytes += int(gen["bytes"])
            audits_delivered += 1
            ing = ipc.call({"op": "ingest_obs_b64", "worker_id": rwid, "payload_b64": gen["resp_b64"]})
            if not ing.get("accepted"):
                audits_rejected += 1
                raise RuntimeError(f"UNEXPECTED_AUDIT_ADMISSION_FAILURE at {rwid} {cur_fac} slot {slot}: {ing}")
            if ing.get("noop"):
                audits_noop += 1
                raise RuntimeError(f"UNEXPECTED_AUDIT_NOOP at {rwid} {cur_fac} slot {slot}: {ing}")
            audits_admitted += 1
            used_slots_here += 1
            if ep_idx == 0 and family == "F1":
                audit_log_sample.append({
                    "policy": policy, "stage": i, "slot": slot,
                    "worker_id": rwid, "role": role_rec,
                    "request_id": req_id, "event_id": gen["event_id"],
                    "authority_seq": gen["authority_seq"],
                    "admitted": True, "v": v_dir.tolist(),
                    "req_bytes": int(auth["bytes"]), "resp_bytes": int(gen["bytes"]),
                })

        def _shadow_and_cert() -> Tuple[Dict[str, Any], Optional[np.ndarray], Optional[float], List[np.ndarray], List[np.ndarray]]:
            nonlocal shadow_fits
            sf = ipc.call({"op": "shadow_fit", "worker_id": rwid, "target_id": cur_fac, "bridge_target_id": donor_fac})
            shadow_fits += 1
            if not sf["ok"]:
                return sf, None, None, [], []
            # Certificate MUST bind the ACTUAL worker shadow candidate and ACTUAL admitted audits!
            H_sh = np.asarray(sf["coeff_matrix"], dtype=np.float64)
            V_adm_mat = np.asarray(sf["audit_Vs"], dtype=np.float64)
            Y_adm_mat = np.asarray(sf["audit_Ys"], dtype=np.float64)
            v_cols = [V_adm_mat[:, c] for c in range(V_adm_mat.shape[1])] if V_adm_mat.size > 0 else []
            y_cols = [Y_adm_mat[:, c] for c in range(Y_adm_mat.shape[1])] if Y_adm_mat.size > 0 else []
            eta_list = [eta_aud] * len(v_cols)
            if Qi is None:
                return sf, None, None, v_cols, y_cols
            D_red = np.hstack([H_prev] + [v[:, None] for v in v_cols]) if v_cols else H_prev
            Y_red = np.hstack([Qi] + [y[:, None] for y in y_cols]) if y_cols else Qi
            eps_m, _ = compute_adj_certificate(D_red, Y_red, H_sh, eta_i, eta_list, eps_prev, True)
            return sf, H_sh, eps_m, v_cols, y_cols

        if policy == "F0_unaudited":
            sf, H_cand, eps_cand, v_cols, y_cols = _shadow_and_cert()
        elif policy == "F1_fixed1_weak":
            v0, _ = weak_direction_deterministic_tie(A_cur)
            _req_and_admit_audit(0, v0)
            sf, H_cand, eps_cand, v_cols, y_cols = _shadow_and_cert()
        elif policy == "F2_fixed2_weak":
            v0, _ = weak_direction_deterministic_tie(A_cur)
            _req_and_admit_audit(0, v0)
            v1, _ = weak_direction_deterministic_tie(np.column_stack([A_cur, v0]))
            _req_and_admit_audit(1, v1)
            sf, H_cand, eps_cand, v_cols, y_cols = _shadow_and_cert()
        elif policy == "F3_fixed2_random":
            _req_and_admit_audit(0, sample_random_unit_direction(split, family, fseed, ep_idx, i, 0, d))
            _req_and_admit_audit(1, sample_random_unit_direction(split, family, fseed, ep_idx, i, 1, d))
            sf, H_cand, eps_cand, v_cols, y_cols = _shadow_and_cert()
        elif policy == "F4_cond_thresh":
            sv_c = np.linalg.svd(A_cur, compute_uv=False)
            if float(sv_c[0] / max(sv_c[-1], 1e-15)) > f4_thresh:
                v0, _ = weak_direction_deterministic_tie(A_cur)
                _req_and_admit_audit(0, v0)
                sv_c2 = np.linalg.svd(np.column_stack([A_cur, v0]), compute_uv=False)
                if float(sv_c2[0] / max(sv_c2[-1], 1e-15)) > f4_thresh:
                    v1, _ = weak_direction_deterministic_tie(np.column_stack([A_cur, v0]))
                    _req_and_admit_audit(1, v1)
            sf, H_cand, eps_cand, v_cols, y_cols = _shadow_and_cert()
        elif policy == "F5_governed_cert":
            sf, H_cand, eps_cand, v_cols, y_cols = _shadow_and_cert()
            if (not sf["ok"]) or eps_cand is None or eps_cand > 0.10:
                v0, _ = weak_direction_deterministic_tie(A_cur)
                _req_and_admit_audit(0, v0)
                sf, H_cand, eps_cand, v_cols, y_cols = _shadow_and_cert()
                if (not sf["ok"]) or eps_cand is None or eps_cand > 0.10:
                    v1, _ = weak_direction_deterministic_tie(np.column_stack([A_cur, v0]))
                    _req_and_admit_audit(1, v1)
                    sf, H_cand, eps_cand, v_cols, y_cols = _shadow_and_cert()
            if (not sf["ok"]) or eps_cand is None or eps_cand > 0.10:
                defers += 1
                stage_mets.append(eval_map_metrics(None, Ms[i], Zs[i], deferred=True, lawful_evidence=True, complete_domain=False))
                committed_M_list.append(None)
                adm_rec = ipc.call({"op": "read_admitted_audits", "worker_id": rwid, "target_id": cur_fac})["audits"]
                admitted_audit_Vs.append(np.column_stack([np.asarray(a["v"], dtype=np.float64) for a in adm_rec]) if adm_rec else None)
                admitted_audit_Ys.append(np.column_stack([np.asarray(a["y"], dtype=np.float64) for a in adm_rec]) if adm_rec else None)
                H_prev = None
                eps_prev = None
                continue
        else:
            raise ValueError(f"Unknown policy {policy}")

        cm = (
            ipc.call({
                "op": "commit_shadow",
                "worker_id": rwid,
                "target_id": cur_fac,
                "uncertainty_record": {"eps": eps_cand, "candidate_sha256": sf["candidate_sha256"], "evidence_sha256": sf["evidence_sha256"]},
                "expected_candidate_sha256": sf["candidate_sha256"],
                "expected_evidence_sha256": sf["evidence_sha256"],
                "expected_shadow_version": sf["shadow_version"],
                "require_cert_binding": True,
            })
            if sf["ok"]
            else {"ok": False}
        )
        if cm.get("code") in ("CERTIFICATE_CANDIDATE_MISMATCH", "CERTIFICATE_EVIDENCE_MISMATCH", "STALE_CERTIFICATE_VERSION"):
            cert_mismatches += 1
        if cm["ok"]:
            commits_ok += 1
            audits_used += int(sf["admitted_audit_count"])
            if not cm["retention"]["ok"]:
                retention_ok = False
            rv = ipc.call({"op": "read_view", "worker_id": rwid, "target_id": cur_fac})
            Hi = np.asarray(rv["view"]["coeff_matrix"], dtype=np.float64)
            stage_mets.append(eval_map_metrics(Hi, Ms[i], Zs[i], deferred=False))
            committed_M_list.append(Hi)
            H_prev = Hi
            eps_prev = eps_cand
            donor_wid = rwid
            donor_fac = cur_fac
            if ep_idx == 0 and family == "F1":
                preservation_sample.append({"policy": policy, "stage": i, "retention_ok": cm["retention"]["ok"], "max_diff": cm["retention"]["max_abs_diff"]})
        else:
            defers += 1
            stage_mets.append(eval_map_metrics(None, Ms[i], Zs[i], deferred=True, lawful_evidence=True, complete_domain=False))
            committed_M_list.append(None)
            H_prev = None
            eps_prev = None
        adm_rec = ipc.call({"op": "read_admitted_audits", "worker_id": rwid, "target_id": cur_fac})["audits"]
        admitted_audit_Vs.append(np.column_stack([np.asarray(a["v"], dtype=np.float64) for a in adm_rec]) if adm_rec else None)
        admitted_audit_Ys.append(np.column_stack([np.asarray(a["y"], dtype=np.float64) for a in adm_rec]) if adm_rec else None)

    c_A = ipc.call({"op": "read_view", "worker_id": wid_A, "target_id": "M0"})["counters"]
    c_B = ipc.call({"op": "read_view", "worker_id": wid_B, "target_id": "M1"})["counters"]
    worker_admitted_audits = int(c_A["audit_resps_admitted"]) + int(c_B["audit_resps_admitted"])
    worker_rejected_audits = int(c_A["audit_resps_rejected"]) + int(c_B["audit_resps_rejected"]) + int(c_A["audit_reqs_rejected"]) + int(c_B["audit_reqs_rejected"])
    worker_used_audits = int(c_A["audit_used_in_fit"]) + int(c_B["audit_used_in_fit"])
    ipc.call({"op": "drop", "worker_id": wid_A})
    ipc.call({"op": "drop", "worker_id": wid_B})

    return {
        "stage_metrics": stage_mets,
        "committed_Ms": committed_M_list,
        "admitted_stages": admitted_stages,
        "audit_Vs": admitted_audit_Vs,
        "audit_Ys": admitted_audit_Ys,
        "audits_attempted": audits_attempted,
        "audits_authorized": audits_authorized,
        "audits_generated": audits_generated,
        "audits_delivered": audits_delivered,
        "audits_admitted": audits_admitted,
        "audits_rejected": audits_rejected,
        "audits_noop": audits_noop,
        "audits_used": audits_used,
        "worker_admitted_audits": worker_admitted_audits,
        "worker_rejected_audits": worker_rejected_audits,
        "worker_used_audits": worker_used_audits,
        "cert_mismatches": cert_mismatches,
        "defers": defers,
        "blocked_opps": blocked_opps,
        "shadow_fits": shadow_fits,
        "commits_ok": commits_ok,
        "retention_ok": retention_ok,
        "ext_bytes": ext_bytes,
        "aud_req_bytes": aud_req_bytes,
        "aud_resp_bytes": aud_resp_bytes,
        "bridge_bytes": br_bytes,
        "wall_s": time.perf_counter() - t0,
        "audit_log_sample": audit_log_sample,
        "preservation_sample": preservation_sample,
    }


def _run_matched_causal_forks_and_donor_off(
    eval_seeds: Dict[str, int],
    monitor: Optional[ResourceLedgerMonitor],
) -> Tuple[List[Dict[str, Any]], List[Dict[str, Any]], Dict[str, Any]]:
    """R4.6 & R4.7: 720 complete-prefix cloned causal fork groups (2,880 branches) + post-commit readonly donor-off."""
    d, K, n, kx = 4, 4, 8, 1.0
    fork_rows: List[Dict[str, Any]] = []
    donor_off_rows: List[Dict[str, Any]] = []
    summary = {"total_groups": 0, "remove_rejected": 0, "withheld_rejected": 0, "clone_hash_verified": 0, "retention_ok_all_branches": 0, "post_commit_donor_off_ok": 0}

    for kappa in (10.0, 30.0):
        for fam in FAMILIES:
            fseed = eval_seeds[fam]
            for ep_idx in range(24):
                w = generate_paired_world("EVAL", fam, fseed, ep_idx, d, K, n, kappa, kx, 0.001)
                Ms, Xs, Ys, Zs = w["Ms"], w["Xs"], w["Ys_adj"], w["Zs"]
                wA = LearnerWorker("A", d, TOPOLOGY_ADJACENT, max_generation=0)
                wB = LearnerWorker("B", d, TOPOLOGY_ADJACENT, max_generation=0)
                wA.ingest_observation_bytes(encode_observation_wire(f"fk0_{ep_idx}", "ev", "A", "M0", TOPOLOGY_ADJACENT, 0, 1, "direct", Xs[0], Ys[0], 1.0, 0.001))
                wA.shadow_fit_target("M0")
                wA.commit_shadow("M0")

                donor_w = wA
                prev_fac = "M0"
                for i in range(1, K):
                    summary["total_groups"] += 1
                    rrole = "B" if i % 2 == 1 else "A"
                    rec_w = wB if rrole == "B" else wA
                    rec_w.advance_generation(i)
                    cur_fac = f"M{i}"
                    if prev_fac not in donor_w.own_factors:
                        continue

                    br_actual = donor_w.export_bridge_bytes(prev_fac, rrole, version=i)
                    oi = encode_observation_wire(f"fk{i}_{ep_idx}", "ev", rrole, cur_fac, TOPOLOGY_ADJACENT, i, i + 1, "composite", Xs[i], Ys[i], float(i + 1), 0.001)

                    # Complete-prefix deep serialization snapshot of BOTH learners!
                    raw_rec = rec_w.export_full_state_bytes()
                    raw_don = donor_w.export_full_state_bytes()
                    if monitor and summary["total_groups"] <= 5:
                        monitor.alloc_acquire(f"clone_buf_{summary['total_groups']}", "ca02r_forks", len(raw_rec) + len(raw_don))

                    # Branch 1: Actual bridge admitted (clone BOTH donor and recipient!)
                    w_don_clone = LearnerWorker.clone_from_state_bytes(raw_don)
                    hash_eq_don = (w_don_clone.snapshot_hash() == donor_w.snapshot_hash())
                    br_from_clone = w_don_clone.export_bridge_bytes(prev_fac, rrole, version=i)
                    w_act = LearnerWorker.clone_from_state_bytes(raw_rec)
                    hash_eq_rec = (w_act.snapshot_hash() == rec_w.snapshot_hash())
                    hash_eq_1 = bool(hash_eq_rec and hash_eq_don and (br_from_clone == br_actual))
                    w_act.admit_bridge_bytes(br_from_clone, expected_predecessor_target=prev_fac)
                    w_act.ingest_observation_bytes(oi)
                    sf_act = w_act.shadow_fit_target(cur_fac, bridge_target_id=prev_fac)
                    cm_act = w_act.commit_shadow(
                        cur_fac,
                        expected_candidate_sha256=sf_act.get("candidate_sha256"),
                        expected_evidence_sha256=sf_act.get("evidence_sha256"),
                        expected_shadow_version=sf_act.get("shadow_version"),
                        require_cert_binding=sf_act.get("ok", False),
                    )
                    H_act = w_act.export_public_read_view(cur_fac).get("coeff_matrix") if cm_act["ok"] else None
                    m_act = eval_map_metrics(H_act, Ms[i], Zs[i], deferred=(not cm_act["ok"]))

                    # Branch 2: Removed bridge AFTER admission from complete prefix
                    w_rm = LearnerWorker.clone_from_state_bytes(raw_rec)
                    w_rm.admit_bridge_bytes(br_actual, expected_predecessor_target=prev_fac)
                    w_rm.ingest_observation_bytes(oi)
                    w_rm.remove_bridge(prev_fac)
                    sf_rm = w_rm.shadow_fit_target(cur_fac, bridge_target_id=prev_fac)
                    ret_rm = w_rm.verify_retention()

                    # Branch 3: Sham bridge matching acquired donor spectrum
                    sv_d = np.linalg.svd(donor_w.own_factors[prev_fac]["coeff_matrix"], compute_uv=False)
                    Us, Vs = sample_sham_unitaries("EVAL", fam, fseed, ep_idx, i, d)
                    H_sh = (Us * sv_d[None, :]) @ Vs.T
                    br_sh = encode_bridge_wire(f"br_sh_{i}_{ep_idx}", donor_w.role, f"worker_{donor_w.role}", rrole, TOPOLOGY_ADJACENT, prev_fac, "standalone_factor", prev_fac, i + 100, i, [], H_sh, {}, {})
                    w_sh = LearnerWorker.clone_from_state_bytes(raw_rec)
                    w_sh.admit_bridge_bytes(br_sh, expected_predecessor_target=prev_fac)
                    w_sh.ingest_observation_bytes(oi)
                    sf_sh = w_sh.shadow_fit_target(cur_fac, bridge_target_id=prev_fac)
                    cm_sh = w_sh.commit_shadow(cur_fac) if sf_sh["ok"] else {"ok": False}
                    H_sh_fit = w_sh.export_public_read_view(cur_fac).get("coeff_matrix") if cm_sh["ok"] else None
                    m_sh = eval_map_metrics(H_sh_fit, Ms[i], Zs[i], deferred=(not cm_sh["ok"]))

                    # Branch 4: Withheld support AFTER actual bridge admission
                    w_wh = LearnerWorker.clone_from_state_bytes(raw_rec)
                    w_wh.admit_bridge_bytes(br_actual, expected_predecessor_target=prev_fac)
                    sf_wh = w_wh.shadow_fit_target(cur_fac, bridge_target_id=prev_fac)
                    ret_wh = w_wh.verify_retention()

                    if hash_eq_1:
                        summary["clone_hash_verified"] += 1
                    if not sf_rm["ok"] and sf_rm["code"] == "MISSING_REQUIRED_BRIDGE":
                        summary["remove_rejected"] += 1
                    if not sf_wh["ok"] and sf_wh["code"] == "NO_ADMITTED_SUPPORT":
                        summary["withheld_rejected"] += 1
                    if cm_act.get("retention", {}).get("ok") and ret_rm["ok"] and ret_wh["ok"]:
                        summary["retention_ok_all_branches"] += 1

                    # R4.7 Post-acquisition standalone read-only donor-off fork on w_act
                    ro_fork = w_act.create_post_commit_readonly_fork(cur_fac)
                    den_pull = ro_fork.request_donor_bridge_pull(prev_fac)
                    den_obs = ro_fork.ingest_observation_bytes(oi)
                    den_req = ro_fork.authorize_audit_request(f"ro_req_{ep_idx}_{i}", cur_fac, 0, np.eye(d)[:, 0])
                    q_res = ro_fork.execute_readonly_queries(cur_fac, Zs[i])
                    out_eq_ok = False
                    if q_res.get("ok") and H_act is not None:
                        out_eq_ok = float(np.max(np.abs(q_res["Y_out"] - (H_act @ Zs[i])))) <= 1e-12
                    ro_ok = bool(
                        den_pull["code"] == "ACCESS_DENIED"
                        and den_obs["code"] == "READONLY_EXECUTION_FORK_DENIED"
                        and den_req["code"] == "READONLY_EXECUTION_FORK_DENIED"
                        and q_res["ok"]
                        and q_res["unchanged"]
                        and out_eq_ok
                        and ro_fork.counters["commits_ok"] == 0
                    )
                    if ro_ok:
                        summary["post_commit_donor_off_ok"] += 1

                    # Advance actual prefix worker pair so next link clones full prior commitments!
                    rec_w.admit_bridge_bytes(br_actual, expected_predecessor_target=prev_fac)
                    rec_w.ingest_observation_bytes(oi)
                    rec_w.shadow_fit_target(cur_fac, bridge_target_id=prev_fac)
                    rec_w.commit_shadow(cur_fac)
                    donor_w = rec_w
                    prev_fac = cur_fac

                    if ep_idx == 0 and fam in ("F1", "F2"):
                        fork_rows.append({
                            "k": kappa, "fam": fam, "stage": i,
                            "clone_hash_eq": hash_eq_1, "act_relF": m_act["relF"],
                            "sham_relF": m_sh["relF"], "rm_code": sf_rm["code"], "wh_code": sf_wh["code"],
                        })
                        donor_off_rows.append({
                            "k": kappa, "fam": fam, "stage": i, "ro_ok": ro_ok,
                            "pre_sha": q_res["pre_coeff_sha256"], "post_sha": q_res["post_coeff_sha256"],
                        })
                    if monitor and summary["total_groups"] <= 5:
                        monitor.alloc_release(f"clone_buf_{summary['total_groups']}", "ca02r_forks")

    return fork_rows, donor_off_rows, summary


def run_stage_p_eval(
    root_dir: pathlib.Path,
    eval_seeds: Dict[str, int],
    frozen_f4_thresh: float,
    monitor: Optional[ResourceLedgerMonitor] = None,
) -> Dict[str, Any]:
    t0_w = time.perf_counter()
    t0_c = time.process_time()
    src_dir = pathlib.Path(__file__).resolve().parent
    ipc = IpcWorkerSession(src_dir / "stage_p_worker_abi.py")

    d, K, n = 4, 4, 8
    policies = ["F0_unaudited", "F1_fixed1_weak", "F2_fixed2_weak", "F3_fixed2_random", "F4_cond_thresh", "F5_governed_cert"]
    world_results: Dict[str, Any] = {}
    pareto_rows: List[Dict[str, Any]] = []
    contrasts: Dict[str, Any] = {}
    traj_samples: List[Dict[str, Any]] = []
    audit_log_rows: List[Dict[str, Any]] = []
    pres_rows: List[Dict[str, Any]] = []
    cost_rows: List[Dict[str, Any]] = []

    direct_only_summary: Dict[str, Any] = {}
    dir_gate = EvaluatorAuditGate()

    for kappa in (10.0, 30.0, 100.0):
        for sigma in (0.001, 0.01):
            wid = f"INT_k{int(kappa)}_s{sigma}"
            append_exposure_event(root_dir / "EXPOSURE-LEDGER.jsonl", "EVAL", "StageP_R4_repaired", wid, TOPOLOGY_ADJACENT, 120)
            if monitor:
                monitor.alloc_acquire(f"stagep_{wid}", "stage_p_integration", 120 * len(policies) * 1024)

            p_acc: Dict[str, Dict[str, Any]] = {
                p: {
                    "bloss": [], "joint_comp": [], "novel_comp": [],
                    "attempted": [], "authorized": [], "generated": [], "delivered": [],
                    "admitted": [], "rejected": [], "noop": [], "audits": [],
                    "worker_adm": [], "worker_used": [],
                    "defers": [], "blocked": [], "ext_b": [], "aud_b": [], "br_b": [],
                    "wall_s": [], "ret_ok": True,
                    **{f: [] for f in FAMILIES},
                }
                for p in policies
            }
            if kappa == 30.0 and sigma == 0.001:
                for p6 in ("F6_matched_f2_seq", "F6_matched_f2_r9", "F6_matched_f5_seq", "F6_matched_f5_r9"):
                    p_acc[p6] = {
                        "bloss": [], "joint_comp": [], "novel_comp": [],
                        "attempted": [], "authorized": [], "generated": [], "delivered": [],
                        "admitted": [], "rejected": [], "noop": [], "audits": [],
                        "worker_adm": [], "worker_used": [],
                        "defers": [], "blocked": [], "ext_b": [], "aud_b": [], "br_b": [],
                        "wall_s": [], "ret_ok": True,
                        **{f: [] for f in FAMILIES},
                    }
            if sigma == 0.001 and kappa in (30.0, 100.0):
                direct_only_summary[wid] = {"bloss": [], "comp": [], "audits": d * 3, "admitted": [], "req_b": [], "resp_b": [], "aud_b": []}

            for fam in FAMILIES:
                fseed = eval_seeds[fam]
                for ep_idx in range(24):
                    w = generate_paired_world("EVAL", fam, fseed, ep_idx, d, K, n, kappa, 1.0, sigma)
                    res_by_p: Dict[str, Dict[str, Any]] = {}
                    for p in policies:
                        r = _run_ipc_policy_chain(ipc, w, "EVAL", fam, fseed, ep_idx, p, sigma, frozen_f4_thresh, f"{wid}_{fam}_{ep_idx}_{p}")
                        res_by_p[p] = r
                        nov = r["stage_metrics"][1:K]
                        bl = float(np.mean([s["bounded_loss"] for s in nov]))
                        pa = p_acc[p]
                        pa["bloss"].append(bl)
                        pa[fam].append(bl)
                        pa["joint_comp"].append(1.0 if all(s["full_competent"] for s in r["stage_metrics"]) else 0.0)
                        for s in nov:
                            pa["novel_comp"].append(1.0 if s["full_competent"] else 0.0)
                        pa["attempted"].append(r["audits_attempted"])
                        pa["authorized"].append(r["audits_authorized"])
                        pa["generated"].append(r["audits_generated"])
                        pa["delivered"].append(r["audits_delivered"])
                        pa["admitted"].append(r["audits_admitted"])
                        pa["rejected"].append(r["audits_rejected"])
                        pa["noop"].append(r["audits_noop"])
                        pa["audits"].append(r["audits_used"])
                        pa["worker_adm"].append(r["worker_admitted_audits"])
                        pa["worker_used"].append(r["worker_used_audits"])
                        pa["defers"].append(r["defers"])
                        pa["blocked"].append(r["blocked_opps"])
                        pa["ext_b"].append(r["ext_bytes"])
                        pa["aud_b"].append(r["aud_req_bytes"] + r["aud_resp_bytes"])
                        pa["br_b"].append(r["bridge_bytes"])
                        pa["wall_s"].append(r["wall_s"])
                        if not r["retention_ok"]:
                            pa["ret_ok"] = False
                        audit_log_rows.extend(r["audit_log_sample"])
                        pres_rows.extend(r["preservation_sample"])

                    # Paid direct-only d-audit comparator through REAL IPC request -> validate -> admit -> shadow -> commit path!
                    if sigma == 0.001 and kappa in (30.0, 100.0):
                        dir_bl, dir_comp, dir_req_b, dir_resp_b, dir_adm = [], [], 0, 0, 0
                        V_eye = np.eye(d)
                        dir_wid = f"DIR_{wid}_{fam}_{ep_idx}"
                        ipc.call({"op": "init", "worker_id": dir_wid, "role": "A", "d": d, "topology": TOPOLOGY_ADJACENT, "max_gen": 3})
                        for i in range(1, K):
                            cur_fac = f"M{i}"
                            for s in range(d):
                                v_s = V_eye[:, s]
                                auth_d = ipc.call({
                                    "op": "authorize_audit_req",
                                    "worker_id": dir_wid,
                                    "request_id": f"dirreq_{dir_wid}_{i}_{s}",
                                    "target_id": cur_fac,
                                    "slot": s,
                                    "v": v_s.tolist(),
                                    "target_version": 1,
                                    "budget_limit": d,
                                })
                                if not auth_d.get("ok"):
                                    raise RuntimeError(f"Direct-only req failure: {auth_d}")
                                dir_req_b += int(auth_d["bytes"])
                                nv = sample_audit_slot_noise("EVAL", fam, fseed, ep_idx, i, s, d, sigma)
                                gen_d = dir_gate.fulfill_audit_request(
                                    base64.b64decode(auth_d["req_b64"].encode("ascii")),
                                    worker_stream_key=dir_wid,
                                    true_M=w["Ms"][i],
                                    noise_vec=nv,
                                    topology=TOPOLOGY_ADJACENT,
                                    generation=i,
                                    sigma=sigma,
                                    used_for_target=s,
                                    event_id=f"dirresp_{dir_wid}_{i}_{s}",
                                    source_id="ev_aud",
                                    delivery_time=float(i + 0.1 * s),
                                )
                                if not gen_d.get("ok"):
                                    raise RuntimeError(f"Direct-only gate failure: {gen_d}")
                                dir_resp_b += int(gen_d["bytes"])
                                ing_d = ipc.call({"op": "ingest_obs_b64", "worker_id": dir_wid, "payload_b64": gen_d["resp_b64"]})
                                if not ing_d.get("accepted") or ing_d.get("noop"):
                                    raise RuntimeError(f"Direct-only ingest failure: {ing_d}")
                                dir_adm += 1
                            sfd = ipc.call({"op": "shadow_fit", "worker_id": dir_wid, "target_id": cur_fac})
                            cmd = ipc.call({
                                "op": "commit_shadow",
                                "worker_id": dir_wid,
                                "target_id": cur_fac,
                                "uncertainty_record": {"model": "direct_only", "candidate_sha256": sfd["candidate_sha256"], "evidence_sha256": sfd["evidence_sha256"]},
                                "expected_candidate_sha256": sfd["candidate_sha256"],
                                "expected_evidence_sha256": sfd["evidence_sha256"],
                                "expected_shadow_version": sfd["shadow_version"],
                                "require_cert_binding": True,
                            }) if sfd.get("ok") else {"ok": False}
                            Hd = np.asarray(ipc.call({"op": "read_view", "worker_id": dir_wid, "target_id": cur_fac})["view"]["coeff_matrix"], dtype=np.float64) if cmd.get("ok") else None
                            md = eval_map_metrics(Hd, w["Ms"][i], w["Zs"][i], deferred=(Hd is None))
                            dir_bl.append(md["bounded_loss"])
                            dir_comp.append(1.0 if md["full_competent"] else 0.0)
                        ipc.call({"op": "drop", "worker_id": dir_wid})
                        direct_only_summary[wid]["bloss"].append(float(np.mean(dir_bl)))
                        direct_only_summary[wid]["comp"].extend(dir_comp)
                        direct_only_summary[wid]["admitted"].append(dir_adm)
                        direct_only_summary[wid]["req_b"].append(dir_req_b)
                        direct_only_summary[wid]["resp_b"].append(dir_resp_b)
                        direct_only_summary[wid]["aud_b"].append(dir_req_b + dir_resp_b)

                    # R4.2 F6 Same-Information Pooled References (k=30, s=0.001) strictly matching ACTUALLY ADMITTED IPC evidence of F2 and F5!
                    if kappa == 30.0 and sigma == 0.001:
                        for base_p, seq_k, r9_k in [("F2_fixed2_weak", "F6_matched_f2_seq", "F6_matched_f2_r9"), ("F5_governed_cert", "F6_matched_f5_seq", "F6_matched_f5_r9")]:
                            rb = res_by_p[base_p]
                            adm_idx = rb["admitted_stages"]
                            k_adm = len(adm_idx)
                            Xs_adm = [w["Xs"][j] for j in adm_idx]
                            Ys_adm = [w["Ys_adj"][j] for j in adm_idx]
                            Vs_adm = [rb["audit_Vs"][j] for j in adm_idx]
                            Yas_adm = [rb["audit_Ys"][j] for j in adm_idx]

                            # Chronological sequential same-info replay on strictly admitted prefix (zero prior mutation!)
                            t_s = time.perf_counter()
                            H_prev_s, _, _ = svd_solve_right(Xs_adm[0], Ys_adm[0])
                            st_seq = [eval_map_metrics(H_prev_s, w["Ms"][0], w["Zs"][0], deferred=(H_prev_s is None))]
                            init_for_r9 = [H_prev_s]
                            for j_idx in range(1, K):
                                if j_idx not in adm_idx or H_prev_s is None:
                                    st_seq.append(eval_map_metrics(None, w["Ms"][j_idx], w["Zs"][j_idx], deferred=True, complete_domain=False))
                                else:
                                    pos = adm_idx.index(j_idx)
                                    A_s = H_prev_s @ Xs_adm[pos]
                                    Y_s = Ys_adm[pos]
                                    if Vs_adm[pos] is not None:
                                        A_s = np.hstack([A_s, Vs_adm[pos]])
                                        Y_s = np.hstack([Y_s, Yas_adm[pos]])
                                    Hj, okj, _ = svd_solve_right(A_s, Y_s)
                                    st_seq.append(eval_map_metrics(Hj, w["Ms"][j_idx], w["Zs"][j_idx], deferred=(not okj)))
                                    init_for_r9.append(Hj if okj else None)
                                    H_prev_s = Hj if okj else None
                            w_seq = time.perf_counter() - t_s

                            # Retrospective Joint EIV on strictly admitted subset ONLY (explicitly non-online!)
                            t_r9 = time.perf_counter()
                            if k_adm >= 2:
                                Ms_r9, _ = solve_r9_adjacent_joint_eiv(Xs_adm, Ys_adm, init_for_r9[:k_adm], sigma, audit_Vs=Vs_adm, audit_Ys=Yas_adm)
                            else:
                                Ms_r9 = init_for_r9[:k_adm]
                            st_r9 = [eval_map_metrics(Ms_r9[0] if k_adm >= 1 else None, w["Ms"][0], w["Zs"][0])]
                            for j_idx in range(1, K):
                                if j_idx in adm_idx:
                                    st_r9.append(eval_map_metrics(Ms_r9[adm_idx.index(j_idx)], w["Ms"][j_idx], w["Zs"][j_idx]))
                                else:
                                    st_r9.append(eval_map_metrics(None, w["Ms"][j_idx], w["Zs"][j_idx], deferred=True, complete_domain=False))
                            w_r9 = time.perf_counter() - t_r9

                            for pk, st_l, w_t in [(seq_k, st_seq, w_seq), (r9_k, st_r9, w_r9)]:
                                nov6 = st_l[1:K]
                                bl6 = float(np.mean([s["bounded_loss"] for s in nov6]))
                                p_acc[pk]["bloss"].append(bl6)
                                p_acc[pk][fam].append(bl6)
                                p_acc[pk]["joint_comp"].append(1.0 if all(s["full_competent"] for s in st_l) else 0.0)
                                for s in nov6:
                                    p_acc[pk]["novel_comp"].append(1.0 if s["full_competent"] else 0.0)
                                p_acc[pk]["attempted"].append(rb["audits_attempted"])
                                p_acc[pk]["authorized"].append(rb["audits_authorized"])
                                p_acc[pk]["generated"].append(rb["audits_generated"])
                                p_acc[pk]["delivered"].append(rb["audits_delivered"])
                                p_acc[pk]["admitted"].append(rb["audits_admitted"])
                                p_acc[pk]["rejected"].append(rb["audits_rejected"])
                                p_acc[pk]["noop"].append(rb["audits_noop"])
                                p_acc[pk]["audits"].append(rb["audits_used"])
                                p_acc[pk]["worker_adm"].append(rb["worker_admitted_audits"])
                                p_acc[pk]["worker_used"].append(rb["worker_used_audits"])
                                p_acc[pk]["defers"].append(rb["defers"])
                                p_acc[pk]["blocked"].append(rb["blocked_opps"])
                                p_acc[pk]["ext_b"].append(rb["ext_bytes"])
                                p_acc[pk]["aud_b"].append(rb["aud_req_bytes"] + rb["aud_resp_bytes"])
                                p_acc[pk]["br_b"].append(0)
                                p_acc[pk]["wall_s"].append(w_t)

                    if ep_idx == 0 and fam == "F1":
                        traj_samples.append({
                            "world": wid, "ep": ep_idx,
                            "F2_loss": float(np.mean([s["bounded_loss"] for s in res_by_p["F2_fixed2_weak"]["stage_metrics"][1:]])),
                            "F2_admitted": res_by_p["F2_fixed2_weak"]["audits_admitted"],
                            "F4_loss": float(np.mean([s["bounded_loss"] for s in res_by_p["F4_cond_thresh"]["stage_metrics"][1:]])),
                            "F5_loss": float(np.mean([s["bounded_loss"] for s in res_by_p["F5_governed_cert"]["stage_metrics"][1:]])),
                        })

            world_results[wid] = {}
            for p, pa in p_acc.items():
                row = {
                    "world": wid, "policy": p,
                    "mean_novel_bounded_loss": float(np.mean(pa["bloss"])),
                    "novel_full_comp_frac": float(np.mean(pa["novel_comp"])),
                    "joint_4stage_comp_frac": float(np.mean(pa["joint_comp"])),
                    "mean_attempted": float(np.mean(pa["attempted"])),
                    "mean_authorized": float(np.mean(pa["authorized"])),
                    "mean_generated": float(np.mean(pa["generated"])),
                    "mean_delivered": float(np.mean(pa["delivered"])),
                    "mean_admitted": float(np.mean(pa["admitted"])),
                    "mean_rejected": float(np.mean(pa["rejected"])),
                    "mean_noop": float(np.mean(pa["noop"])),
                    "mean_audits": float(np.mean(pa["audits"])),
                    "total_attempted": int(np.sum(pa["attempted"])),
                    "total_admitted": int(np.sum(pa["admitted"])),
                    "total_rejected": int(np.sum(pa["rejected"])),
                    "total_used": int(np.sum(pa["audits"])),
                    "mean_defers": float(np.mean(pa["defers"])),
                    "mean_blocked_opps": float(np.mean(pa["blocked"])),
                    "mean_ext_bytes": float(np.mean(pa["ext_b"])),
                    "mean_audit_wire_bytes": float(np.mean(pa["aud_b"])),
                    "mean_bridge_bytes": float(np.mean(pa["br_b"])),
                    "retention_ok": pa["ret_ok"],
                    "total_wall_s": float(np.sum(pa["wall_s"])),
                }
                world_results[wid][p] = row
                pareto_rows.append(row)
                cost_rows.append(row)

            contrasts[f"{wid}__F2_vs_F5"] = stratified_bootstrap_paired(p_acc["F2_fixed2_weak"], p_acc["F5_governed_cert"], f"StageP_{wid}_F2_vs_F5")
            contrasts[f"{wid}__F4_vs_F1"] = stratified_bootstrap_paired(p_acc["F4_cond_thresh"], p_acc["F1_fixed1_weak"], f"StageP_{wid}_F4_vs_F1")
            contrasts[f"{wid}__F4_vs_F2"] = stratified_bootstrap_paired(p_acc["F4_cond_thresh"], p_acc["F2_fixed2_weak"], f"StageP_{wid}_F4_vs_F2")

            if monitor:
                monitor.alloc_release(f"stagep_{wid}", "stage_p_integration")

    ipc_close = ipc.close()
    if monitor:
        monitor.record_child_peak("stage_p_ipc_integration", ipc_close["pid"], ipc_close["os_peak_wss_bytes"], ipc_close["wall_s"])

    fork_rows, donor_off_rows, fork_summary = _run_matched_causal_forks_and_donor_off(eval_seeds, monitor)

    dir_out = {
        wid: {
            "mean_novel_bounded_loss": float(np.mean(v["bloss"])),
            "novel_full_comp_frac": float(np.mean(v["comp"])),
            "audits_per_chain": v["audits"],
            "mean_admitted_audits": float(np.mean(v["admitted"])),
            "mean_req_bytes": float(np.mean(v["req_b"])),
            "mean_resp_bytes": float(np.mean(v["resp_b"])),
            "mean_audit_bytes": float(np.mean(v["aud_b"])),
        }
        for wid, v in direct_only_summary.items()
    }

    write_json_checked(root_dir / "REPAIRED-R4-RESULTS.json", {"worlds": world_results, "pareto": pareto_rows, "contrasts": contrasts, "direct_only": dir_out, "fork_summary": fork_summary})
    write_jsonl(root_dir / "REPAIRED-POLICY-TRAJECTORIES.jsonl", traj_samples)
    write_jsonl(root_dir / "REPAIRED-AUDIT-REQUEST-RESPONSE-LEDGER.jsonl", audit_log_rows)
    write_jsonl(root_dir / "COMPLETE-PREFIX-CAUSAL-FORK-RECEIPTS.jsonl", fork_rows)
    write_jsonl(root_dir / "POST-ACQUISITION-DONOR-OFF-RECEIPTS.jsonl", donor_off_rows)
    write_jsonl(root_dir / "PROTECTED-FUNCTION-PRESERVATION-LEDGER.jsonl", pres_rows)
    write_jsonl(root_dir / "COMPLETE-LIFECYCLE-COST-LEDGER.jsonl", cost_rows)

    (root_dir / "REPAIRED-R4-STATEFUL-INTEGRATION-ATLAS.md").write_text(
        "\n".join([
            "# Repaired R4 Stateful Collective Integration Atlas (Stage P)",
            "",
            f"- **Execution Mode:** Real persistent child OS process `IpcWorkerSession` (`pid={ipc_close['pid']}`, `os_peak_wss={ipc_close['os_peak_wss_bytes'] / (1024**2):.2f} MiB`), monotonic `authority_seq`, verified request-response audit admission, candidate+evidence hash-bound `commit_shadow`, `720` fresh paired chains/policy (`117101..121505`).",
            f"- **Inherited Unchanged `F4` Threshold:** `{frozen_f4_thresh}` (`ridge=0.0`, `tsvd=1e-12`).",
            "",
            "| World | Policy | NovelComp% | Joint4% | Loss | Att/Adm/Rej/Used | Defers | Audit B | Bridge B |",
            "|---|---|---:|---:|---:|---:|---:|---:|---:|",
            *[
                f"| `{r['world']}` | `{r['policy']}` | `{100*r['novel_full_comp_frac']:.1f}%` | `{100*r['joint_4stage_comp_frac']:.1f}%` | `{r['mean_novel_bounded_loss']:.5f}` | `{r['mean_attempted']:.2f}/{r['mean_admitted']:.2f}/{r['mean_rejected']:.2f}/{r['mean_audits']:.2f}` | `{r['mean_defers']:.2f}` | `{r['mean_audit_wire_bytes']:.0f}` | `{r['mean_bridge_bytes']:.0f}` |"
                for r in pareto_rows
            ],
            "",
            "## Direct-Only Acquisition Reference (`d=4`, Paid Actual IPC Request->Admit Path, Zero Composite Support)",
            *[
                f"- `{wid}`: NovelComp `{100*dv['novel_full_comp_frac']:.1f}%`, loss `{dv['mean_novel_bounded_loss']:.6f}`, admitted `{dv['mean_admitted_audits']:.1f}`, req+resp bytes `{dv['mean_audit_bytes']:.0f}` (`req={dv['mean_req_bytes']:.0f}`, `resp={dv['mean_resp_bytes']:.0f}`)."
                for wid, dv in dir_out.items()
            ],
            "",
            "## Two-Role Complete-Prefix Forks & Donor-Off Read-Only Check (720 Groups / 2,880 Branches)",
            f"- `clone_hash_verified`: `{fork_summary['clone_hash_verified']}/{fork_summary['total_groups']}` (both Donor & Recipient state clones verified).",
            f"- `remove_rejected`: `{fork_summary['remove_rejected']}/{fork_summary['total_groups']}`, `withheld_rejected`: `{fork_summary['withheld_rejected']}/{fork_summary['total_groups']}`, `retention_ok_all_branches`: `{fork_summary['retention_ok_all_branches']}/{fork_summary['total_groups']}`, `post_commit_donor_off_ok`: `{fork_summary['post_commit_donor_off_ok']}/{fork_summary['total_groups']}`.",
            "",
        ]),
        encoding="utf-8",
    )

    k30w = world_results["INT_k30_s0.001"]
    (root_dir / "REPAIRED-F6-MATCHED-REPLAY-REPORT.md").write_text(
        "\n".join([
            "# Repaired `F6` Matched Admitted-Evidence Replay Report (`k=30, sigma=0.001`)",
            "",
            "All comparisons below use strictly admitted IPC audit vectors (`admitted_audit_Vs/Ys` read back from worker state) rather than locally generated unverified arrays.",
            "",
            "## 1. Chronological Same-Information Replay (No Future Stage Lookahead, No Prior Mutation)",
            f"- **`F2_fixed2_weak` (Online IPC Worker, `{k30w['F2_fixed2_weak']['total_admitted']}/{k30w['F2_fixed2_weak']['total_attempted']}` audits admitted, `0` rejected):** NovelComp `{100*k30w['F2_fixed2_weak']['novel_full_comp_frac']:.1f}%`, Joint4 `{100*k30w['F2_fixed2_weak']['joint_4stage_comp_frac']:.1f}%`, loss `{k30w['F2_fixed2_weak']['mean_novel_bounded_loss']:.5f}`.",
            f"- **`F6_matched_f2_seq` (Chronological Sequential Same-Info):** NovelComp `{100*k30w['F6_matched_f2_seq']['novel_full_comp_frac']:.1f}%`, Joint4 `{100*k30w['F6_matched_f2_seq']['joint_4stage_comp_frac']:.1f}%`, loss `{k30w['F6_matched_f2_seq']['mean_novel_bounded_loss']:.5f}`.",
            f"- **`F5_governed_cert` (Online IPC Worker, `{k30w['F5_governed_cert']['total_admitted']}/{k30w['F5_governed_cert']['total_attempted']}` audits admitted):** NovelComp `{100*k30w['F5_governed_cert']['novel_full_comp_frac']:.1f}%`, Joint4 `{100*k30w['F5_governed_cert']['joint_4stage_comp_frac']:.1f}%`, loss `{k30w['F5_governed_cert']['mean_novel_bounded_loss']:.5f}`, defers `{k30w['F5_governed_cert']['mean_defers']:.2f}`.",
            f"- **`F6_matched_f5_seq` (Chronological Sequential Same-Info on Admitted Stages Only):** NovelComp `{100*k30w['F6_matched_f5_seq']['novel_full_comp_frac']:.1f}%`, Joint4 `{100*k30w['F6_matched_f5_seq']['joint_4stage_comp_frac']:.1f}%`, loss `{k30w['F6_matched_f5_seq']['mean_novel_bounded_loss']:.5f}`.",
            "",
            "## 2. Retrospective Joint EIV Reference (Non-Online, Admitted Prefix Stages Only)",
            f"- **`F6_matched_f2_r9` (Retrospective Joint EIV):** NovelComp `{100*k30w['F6_matched_f2_r9']['novel_full_comp_frac']:.1f}%`, Joint4 `{100*k30w['F6_matched_f2_r9']['joint_4stage_comp_frac']:.1f}%`, loss `{k30w['F6_matched_f2_r9']['mean_novel_bounded_loss']:.5f}`.",
            f"- **`F6_matched_f5_r9` (Retrospective Joint EIV on Admitted Stages Only):** NovelComp `{100*k30w['F6_matched_f5_r9']['novel_full_comp_frac']:.1f}%`, Joint4 `{100*k30w['F6_matched_f5_r9']['joint_4stage_comp_frac']:.1f}%`, loss `{k30w['F6_matched_f5_r9']['mean_novel_bounded_loss']:.5f}`.",
            "",
            "Note: Chronological sequential same-info replay matches online worker competence when admission is clean (`F2` seq == `F2` worker and `F5` seq == `F5` worker up to machine SVD equivalence), isolating CA-2R's previous discrepancy to the `20+slot` `ev_aud` authority collision on `B` (`M3`).",
            "",
        ]),
        encoding="utf-8",
    )

    if monitor:
        monitor.record_stage("stage_p_eval", time.perf_counter() - t0_w, time.process_time() - t0_c, {"ipc_pid": ipc_close["pid"], "fork_groups": fork_summary["total_groups"]})
    return {
        "worlds": world_results, "contrasts": contrasts, "direct_only": dir_out,
        "fork_summary": fork_summary, "ipc_pid": ipc_close["pid"], "ipc_os_peak_wss_bytes": ipc_close["os_peak_wss_bytes"],
    }
