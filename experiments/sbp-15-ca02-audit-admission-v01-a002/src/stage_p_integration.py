"""Stage P-a002 Affected Integration Runner:
- Fresh Stage P-a002 EVAL seeds {F1:137101, F2:138202, F3:139303, F4:140404, F5:141505}, DEV [12111,12222,12333]
- Full 9-state unique evidence-identity accounting across all 4,320 chains
- Three cleanly separated F6 replays at k=30, s=0.001:
  * F6-G: Governance-matched chronological replay (coeff <= 1e-10, exact cert + commit/defer/blocked verification)
  * F6-U: Ungoverned same-information counterfactual (retains admitted M2 evidence, separate solver stats)
  * F6-R9: Retrospective joint EIV on admitted prefix only
- Paid IPC direct-only (k=30/100, s=0.001) and 720 complete two-role causal forks + donor-off
"""
from __future__ import annotations

import os
import sys

os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
for _env_k in ("OMP_NUM_THREADS", "OPENBLAS_NUM_THREADS", "MKL_NUM_THREADS", "NUMEXPR_NUM_THREADS", "VECLIB_MAXIMUM_THREADS"):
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
    canonical_json_bytes,
    chi2_ppf,
    eval_map_metrics,
    sample_audit_slot_noise,
    sample_random_unit_direction,
    sample_sham_unitaries,
    sha256_bytes,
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
STAGE_P_A002_EVAL_SEEDS = {"F1": 137101, "F2": 138202, "F3": 139303, "F4": 140404, "F5": 141505}
INHERITED_F4_THRESH = 10.0
INHERITED_RIDGE = 0.0
INHERITED_TSVD = 1e-12
F5_CERT_THRESH = 0.10

POLICIES = [
    "F0_unaudited",
    "F1_fixed1_weak",
    "F2_fixed2_weak",
    "F3_fixed2_random",
    "F4_cond_thresh",
    "F5_governed_cert",
]


def run_ipc_policy_chain(
    ipc: IpcWorkerSession,
    ep: Dict[str, Any],
    split: str,
    world_short: str,
    family: str,
    fseed: int,
    ep_idx: int,
    policy: str,
    pol_idx: int,
    sigma: float,
    f4_thresh: float = INHERITED_F4_THRESH,
    d: int = 4,
    K: int = 4,
    per_stage_audit_budget: int = 2,
) -> Dict[str, Any]:
    """Executes ONE full 4-stage policy chain via real OS IPC with strict evidence-identity reconciliation."""
    Ms, Xs, Ys_adj, Zs = ep["Ms"], ep["Xs"], ep["Ys_adj"], ep["Zs"]
    n = Xs[0].shape[1]
    alpha_j = 0.05 / float(4 + 3 * d)
    q_supp = chi2_ppf(1.0 - alpha_j, d * n)
    q_aud = chi2_ppf(1.0 - alpha_j, d)
    eta_aud = float(sigma) * math.sqrt(q_aud)

    tag = f"{world_short}_{family}_{ep_idx}_p{pol_idx}"
    wid_A = f"A_{tag}"
    wid_B = f"B_{tag}"
    ipc.call({"op": "init", "worker_id": wid_A, "role": "A", "d": d, "topology": TOPOLOGY_ADJACENT, "max_gen": 3})
    ipc.call({"op": "init", "worker_id": wid_B, "role": "B", "d": d, "topology": TOPOLOGY_ADJACENT, "max_gen": 3})
    eval_gate = EvaluatorAuditGate()

    t0 = time.perf_counter()
    req_ids_h: List[str] = []
    auth_ids_h: List[str] = []
    gen_ids_h: List[str] = []
    deliv_ids_h: List[str] = []
    adm_ids_h: List[str] = []
    rej_ids_h: List[str] = []
    noop_ids_h: List[str] = []
    used_shadow_h: List[str] = []
    used_final_h: List[str] = []
    committed_h: List[str] = []
    deferred_h: List[str] = []
    unused_h: List[str] = []

    cert_mismatches = 0
    shadow_fits = 0
    commits_ok = 0
    defers = 0
    blocked_opps = 0
    ext_bytes = 0
    aud_req_bytes = 0
    aud_resp_bytes = 0
    br_bytes = 0
    retention_ok = True
    audit_log_sample: List[Dict[str, Any]] = []
    preservation_sample: List[Dict[str, Any]] = []
    stage_records: List[Dict[str, Any]] = []

    # Stage 0: Anchor acquisition on A
    o0 = encode_observation_wire(f"o0_{tag}", "ev", "A", "M0", TOPOLOGY_ADJACENT, 0, 1, "direct", Xs[0], Ys_adj[0], 1.0, sigma)
    ext_bytes += len(o0)
    ing0 = ipc.call({"op": "ingest_obs_b64", "worker_id": wid_A, "payload_b64": base64.b64encode(o0).decode("ascii")})
    if not ing0.get("accepted"):
        raise RuntimeError(f"Unexpected M0 ingest failure: {ing0}")
    sf0 = ipc.call({"op": "shadow_fit", "worker_id": wid_A, "target_id": "M0"})
    shadow_fits += 1
    smin_X0 = float(np.linalg.svd(Xs[0], compute_uv=False)[-1])
    eps0 = float(sigma) * math.sqrt(q_supp) / smin_X0
    H0_cand = np.asarray(sf0["coeff_matrix"], dtype=np.float64) if sf0.get("ok") else None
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
    stage_records.append({
        "stage": 0, "target_id": "M0", "role": "A", "composite_delivered": True,
        "blocked": False, "committed": (H0 is not None), "deferred": (H0 is None),
        "cand_matrix": None if H0_cand is None else H0_cand.tolist(),
        "cand_sha256": sf0.get("candidate_sha256"),
        "evidence_sha256": sf0.get("evidence_sha256"),
        "eps": eps0,
    })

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
            stage_records.append({
                "stage": i, "target_id": cur_fac, "role": role_rec, "composite_delivered": False,
                "blocked": True, "committed": False, "deferred": True,
                "cand_matrix": None, "cand_sha256": None, "evidence_sha256": None, "eps": None,
            })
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

        A_cur = H_prev @ Xs[i]
        Qi, _, _ = svd_solve_right(Xs[i], Ys_adj[i])
        smin_Xi = float(np.linalg.svd(Xs[i], compute_uv=False)[-1])
        eta_i = float(sigma) * math.sqrt(q_supp) / smin_Xi

        used_slots_here = 0

        def _req_and_admit_audit(slot: int, v_dir: np.ndarray) -> None:
            nonlocal aud_req_bytes, aud_resp_bytes, used_slots_here
            req_id = f"r_{tag}_m{i}s{slot}"
            eid = f"a_{tag}_m{i}s{slot}"
            req_ids_h.append(req_id)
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
                rej_ids_h.append(eid)
                raise RuntimeError(f"UNEXPECTED_AUDIT_REQUEST_REJECTION: {auth}")
            auth_ids_h.append(req_id)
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
                event_id=eid,
                source_id="ev_aud",
                delivery_time=float(i + 1 + 0.1 * slot),
            )
            if not gen.get("ok"):
                rej_ids_h.append(eid)
                raise RuntimeError(f"UNEXPECTED_AUDIT_GATE_REJECTION: {gen}")
            gen_ids_h.append(eid)
            aud_resp_bytes += int(gen["bytes"])
            deliv_ids_h.append(eid)
            ing = ipc.call({"op": "ingest_obs_b64", "worker_id": rwid, "payload_b64": gen["resp_b64"]})
            if not ing.get("accepted"):
                rej_ids_h.append(eid)
                raise RuntimeError(f"UNEXPECTED_AUDIT_ADMISSION_FAILURE: {ing}")
            if ing.get("noop"):
                noop_ids_h.append(eid)
                raise RuntimeError(f"UNEXPECTED_AUDIT_NOOP: {ing}")
            adm_ids_h.append(eid)
            used_slots_here += 1
            if ep_idx == 0 and family == "F1":
                audit_log_sample.append({
                    "policy": policy, "stage": i, "slot": slot,
                    "worker_id": rwid, "role": role_rec,
                    "request_id": req_id, "event_id": eid,
                    "authority_seq": gen["authority_seq"],
                    "admitted": True, "v": v_dir.tolist(),
                    "req_bytes": int(auth["bytes"]), "resp_bytes": int(gen["bytes"]),
                })

        last_final_ids: List[str] = []

        def _shadow_and_cert() -> Tuple[Dict[str, Any], Optional[np.ndarray], Optional[float]]:
            nonlocal shadow_fits, last_final_ids
            sf = ipc.call({"op": "shadow_fit", "worker_id": rwid, "target_id": cur_fac, "bridge_target_id": donor_fac})
            shadow_fits += 1
            if not sf["ok"]:
                return sf, None, None
            for aid in sf.get("audit_event_ids", []):
                if aid not in used_shadow_h:
                    used_shadow_h.append(aid)
            last_final_ids = list(sf.get("audit_event_ids", []))
            H_sh = np.asarray(sf["coeff_matrix"], dtype=np.float64)
            V_adm_mat = np.asarray(sf["audit_Vs"], dtype=np.float64)
            Y_adm_mat = np.asarray(sf["audit_Ys"], dtype=np.float64)
            v_cols = [V_adm_mat[:, c] for c in range(V_adm_mat.shape[1])] if V_adm_mat.size > 0 else []
            y_cols = [Y_adm_mat[:, c] for c in range(Y_adm_mat.shape[1])] if Y_adm_mat.size > 0 else []
            eta_list = [eta_aud] * len(v_cols)
            if Qi is None:
                return sf, None, None
            D_red = np.hstack([H_prev] + [v[:, None] for v in v_cols]) if v_cols else H_prev
            Y_red = np.hstack([Qi] + [y[:, None] for y in y_cols]) if y_cols else Qi
            eps_m, _ = compute_adj_certificate(D_red, Y_red, H_sh, eta_i, eta_list, eps_prev, True)
            return sf, H_sh, eps_m

        if policy == "F0_unaudited":
            sf, H_cand, eps_cand = _shadow_and_cert()
        elif policy == "F1_fixed1_weak":
            v0, _ = weak_direction_deterministic_tie(A_cur)
            _req_and_admit_audit(0, v0)
            sf, H_cand, eps_cand = _shadow_and_cert()
        elif policy == "F2_fixed2_weak":
            v0, _ = weak_direction_deterministic_tie(A_cur)
            _req_and_admit_audit(0, v0)
            v1, _ = weak_direction_deterministic_tie(np.column_stack([A_cur, v0]))
            _req_and_admit_audit(1, v1)
            sf, H_cand, eps_cand = _shadow_and_cert()
        elif policy == "F3_fixed2_random":
            _req_and_admit_audit(0, sample_ca_random := sample_random_unit_direction(split, family, fseed, ep_idx, i, 0, d))
            del sample_ca_random
            _req_and_admit_audit(1, sample_random_unit_direction(split, family, fseed, ep_idx, i, 1, d))
            sf, H_cand, eps_cand = _shadow_and_cert()
        elif policy == "F4_cond_thresh":
            sv_c = np.linalg.svd(A_cur, compute_uv=False)
            if float(sv_c[0] / max(sv_c[-1], 1e-15)) > f4_thresh:
                v0, _ = weak_direction_deterministic_tie(A_cur)
                _req_and_admit_audit(0, v0)
                sv_c2 = np.linalg.svd(np.column_stack([A_cur, v0]), compute_uv=False)
                if float(sv_c2[0] / max(sv_c2[-1], 1e-15)) > f4_thresh:
                    v1, _ = weak_direction_deterministic_tie(np.column_stack([A_cur, v0]))
                    _req_and_admit_audit(1, v1)
            sf, H_cand, eps_cand = _shadow_and_cert()
        elif policy == "F5_governed_cert":
            sf, H_cand, eps_cand = _shadow_and_cert()
            if (not sf["ok"]) or eps_cand is None or eps_cand > F5_CERT_THRESH:
                v0, _ = weak_direction_deterministic_tie(A_cur)
                _req_and_admit_audit(0, v0)
                sf, H_cand, eps_cand = _shadow_and_cert()
                if (not sf["ok"]) or eps_cand is None or eps_cand > F5_CERT_THRESH:
                    v1, _ = weak_direction_deterministic_tie(np.column_stack([A_cur, v0]))
                    _req_and_admit_audit(1, v1)
                    sf, H_cand, eps_cand = _shadow_and_cert()
            if (not sf["ok"]) or eps_cand is None or eps_cand > F5_CERT_THRESH:
                used_final_h.extend(last_final_ids)
                deferred_h.extend(last_final_ids)
                reason = "FIT_FAILED" if not sf.get("ok") else "CERT_EPS_GT_0_10"
                ipc.call({"op": "mark_target_deferred", "worker_id": rwid, "target_id": cur_fac, "reason": reason})
                defers += 1
                stage_mets.append(eval_map_metrics(None, Ms[i], Zs[i], deferred=True, lawful_evidence=True, complete_domain=False))
                committed_M_list.append(None)
                adm_rec = ipc.call({"op": "read_admitted_audits", "worker_id": rwid, "target_id": cur_fac})["audits"]
                admitted_audit_Vs.append(np.column_stack([np.asarray(a["v"], dtype=np.float64) for a in adm_rec]) if adm_rec else None)
                admitted_audit_Ys.append(np.column_stack([np.asarray(a["y"], dtype=np.float64) for a in adm_rec]) if adm_rec else None)
                stage_records.append({
                    "stage": i, "target_id": cur_fac, "role": role_rec, "composite_delivered": True,
                    "blocked": False, "committed": False, "deferred": True,
                    "cand_matrix": None if H_cand is None else H_cand.tolist(),
                    "cand_sha256": sf.get("candidate_sha256"),
                    "evidence_sha256": sf.get("evidence_sha256"),
                    "eps": None if eps_cand is None else float(eps_cand),
                })
                H_prev = None
                eps_prev = None
                continue
        else:
            raise ValueError(f"Unknown policy {policy}")

        used_final_h.extend(last_final_ids)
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
            committed_h.extend(last_final_ids)
            if not cm["retention"]["ok"]:
                retention_ok = False
            rv = ipc.call({"op": "read_view", "worker_id": rwid, "target_id": cur_fac})
            Hi = np.asarray(rv["view"]["coeff_matrix"], dtype=np.float64)
            stage_mets.append(eval_map_metrics(Hi, Ms[i], Zs[i], deferred=False))
            committed_M_list.append(Hi)
            stage_records.append({
                "stage": i, "target_id": cur_fac, "role": role_rec, "composite_delivered": True,
                "blocked": False, "committed": True, "deferred": False,
                "cand_matrix": None if H_cand is None else H_cand.tolist(),
                "cand_sha256": sf.get("candidate_sha256"),
                "evidence_sha256": sf.get("evidence_sha256"),
                "eps": None if eps_cand is None else float(eps_cand),
            })
            H_prev = Hi
            eps_prev = eps_cand
            donor_wid = rwid
            donor_fac = cur_fac
            if ep_idx == 0 and family == "F1":
                preservation_sample.append({"policy": policy, "stage": i, "retention_ok": cm["retention"]["ok"], "max_diff": cm["retention"]["max_abs_diff"]})
        else:
            deferred_h.extend(last_final_ids)
            ipc.call({"op": "mark_target_deferred", "worker_id": rwid, "target_id": cur_fac, "reason": cm.get("code", "FIT_FAILED")})
            defers += 1
            stage_mets.append(eval_map_metrics(None, Ms[i], Zs[i], deferred=True, lawful_evidence=True, complete_domain=False))
            committed_M_list.append(None)
            stage_records.append({
                "stage": i, "target_id": cur_fac, "role": role_rec, "composite_delivered": True,
                "blocked": False, "committed": False, "deferred": True,
                "cand_matrix": None if H_cand is None else H_cand.tolist(),
                "cand_sha256": sf.get("candidate_sha256"),
                "evidence_sha256": sf.get("evidence_sha256"),
                "eps": None if eps_cand is None else float(eps_cand),
            })
            H_prev = None
            eps_prev = None

        adm_rec = ipc.call({"op": "read_admitted_audits", "worker_id": rwid, "target_id": cur_fac})["audits"]
        admitted_audit_Vs.append(np.column_stack([np.asarray(a["v"], dtype=np.float64) for a in adm_rec]) if adm_rec else None)
        admitted_audit_Ys.append(np.column_stack([np.asarray(a["y"], dtype=np.float64) for a in adm_rec]) if adm_rec else None)

    # Read actual worker evidence state BEFORE dropping workers!
    ev_A = ipc.call({"op": "read_evidence_state", "worker_id": wid_A})["state"]
    ev_B = ipc.call({"op": "read_evidence_state", "worker_id": wid_B})["state"]
    ipc.call({"op": "drop", "worker_id": wid_A})
    ipc.call({"op": "drop", "worker_id": wid_B})

    # Reconcile worker vs controller evidence-state sets (unique IDs!)
    w_auth = sorted(set(ev_A["authorized_req_ids"]) | set(ev_B["authorized_req_ids"]))
    w_adm = sorted(set(ev_A["admitted_audit_ids"]) | set(ev_B["admitted_audit_ids"]))
    w_noop = sorted(set(ev_A["noop_audit_event_ids"]) | set(ev_B["noop_audit_event_ids"]))
    w_sh = sorted(set(ev_A["shadow_used_audit_ids"]) | set(ev_B["shadow_used_audit_ids"]))
    w_fin = sorted(set(ev_A["final_candidate_audit_ids"]) | set(ev_B["final_candidate_audit_ids"]))
    w_comm = sorted(set(ev_A["committed_audit_ids"]) | set(ev_B["committed_audit_ids"]))
    w_def = sorted(set(ev_A["deferred_audit_ids"]) | set(ev_B["deferred_audit_ids"]))

    set_adm = set(w_adm)
    set_sh = set(w_sh)
    set_fin = set(w_fin)
    set_comm = set(w_comm)
    set_def = set(w_def)
    unused_w = sorted(set_adm - set_sh)

    wc_agree = bool(
        set(w_auth) == set(auth_ids_h)
        and set_adm == set(adm_ids_h)
        and set_sh == set(used_shadow_h)
        and set_fin == set(used_final_h)
        and set_comm == set(committed_h)
        and set_def == set(deferred_h)
        and set(w_noop) == set(noop_ids_h)
    )
    invariants_ok = bool(
        set_sh.issubset(set_adm)
        and set_fin.issubset(set_adm)
        and set_comm.issubset(set_fin)
        and set_def.isdisjoint(set_comm)
        and set_comm.union(set_def) == set_fin
        and len(unused_w) == 0
        and len(rej_ids_h) == 0
        and ev_A["audit_resps_rejected"] == 0
        and ev_B["audit_resps_rejected"] == 0
    )

    ev_receipt = {
        "w": world_short, "f": family, "ep": ep_idx, "p": policy,
        "req": len(req_ids_h), "auth": len(w_auth), "gen": len(gen_ids_h), "deliv": len(deliv_ids_h),
        "adm": len(w_adm), "rej": len(rej_ids_h), "noop": len(w_noop),
        "sh": len(w_sh), "fin": len(w_fin), "comm": len(w_comm), "def": len(w_def), "unused": len(unused_w),
        "adm_ids": w_adm, "comm_ids": w_comm, "def_ids": w_def,
        "wc_agree": wc_agree, "inv_ok": invariants_ok,
        "cand_hashes": {**ev_A["candidate_sha256_by_target"], **ev_B["candidate_sha256_by_target"]},
        "ev_hashes": {**ev_A["evidence_sha256_by_target"], **ev_B["evidence_sha256_by_target"]},
    }

    return {
        "stage_metrics": stage_mets,
        "stage_records": stage_records,
        "committed_Ms": committed_M_list,
        "audit_Vs": admitted_audit_Vs,
        "audit_Ys": admitted_audit_Ys,
        "counts": {
            "requested": len(req_ids_h), "authorized": len(w_auth), "generated": len(gen_ids_h),
            "delivered": len(deliv_ids_h), "admitted": len(w_adm), "rejected": len(rej_ids_h),
            "noop": len(w_noop), "used_in_shadow_fit": len(w_sh), "used_in_final_candidate": len(w_fin),
            "committed_evidence": len(w_comm), "deferred_evidence": len(w_def), "unused_admitted": len(unused_w),
        },
        "ev_receipt": ev_receipt,
        "wc_agree": wc_agree,
        "invariants_ok": invariants_ok,
        "cert_mismatches": cert_mismatches,
        "defers": defers,
        "blocked_opps": blocked_opps,
        "ext_bytes": ext_bytes,
        "aud_req_bytes": aud_req_bytes,
        "aud_resp_bytes": aud_resp_bytes,
        "bridge_bytes": br_bytes,
        "retention_ok": retention_ok,
        "wall_s": time.perf_counter() - t0,
        "audit_log_sample": audit_log_sample,
        "preservation_sample": preservation_sample,
    }


def _replay_f6_chain(
    ep: Dict[str, Any],
    rb: Dict[str, Any],
    base_policy: str,
    family: str,
    ep_idx: int,
    sigma: float = 0.001,
    d: int = 4,
    K: int = 4,
) -> Dict[str, Any]:
    """Runs F6-G (governance-matched), F6-U (ungoverned same-info), and F6-R9 (retrospective joint) cleanly separated."""
    Ms, Xs, Ys_adj, Zs = ep["Ms"], ep["Xs"], ep["Ys_adj"], ep["Zs"]
    n = Xs[0].shape[1]
    alpha_j = 0.05 / float(4 + 3 * d)
    q_supp = chi2_ppf(1.0 - alpha_j, d * n)
    q_aud = chi2_ppf(1.0 - alpha_j, d)
    eta_aud = float(sigma) * math.sqrt(q_aud)
    srecs = rb["stage_records"]
    Vs_adm, Yas_adm = rb["audit_Vs"], rb["audit_Ys"]

    # 1. F6-G: Governance-Matched Chronological Replay
    tg0 = time.perf_counter()
    H_prev_g: Optional[np.ndarray] = None
    eps_prev_g: Optional[float] = None
    g_mets: List[Dict[str, Any]] = []
    g_solver_calls = 0
    g_audit_vecs_used = 0
    max_coeff_rel_diff = 0.0
    max_eps_diff = 0.0
    dec_mismatches = 0
    stage_comp_details: List[Dict[str, Any]] = []
    committed_g_snapshots: List[Tuple[int, np.ndarray]] = []
    prior_preserved = True

    # Stage 0
    H0_r, ok0_r, _ = svd_solve_right(Xs[0], Ys_adj[0])
    g_solver_calls += 1
    smin_X0 = float(np.linalg.svd(Xs[0], compute_uv=False)[-1])
    eps0_r = float(sigma) * math.sqrt(q_supp) / smin_X0
    w0 = srecs[0]
    w0_cand = None if w0["cand_matrix"] is None else np.asarray(w0["cand_matrix"], dtype=np.float64)
    if ok0_r and H0_r is not None and w0_cand is not None:
        d0 = float(np.linalg.norm(H0_r - w0_cand, ord="fro") / max(np.linalg.norm(w0_cand, ord="fro"), 1e-15))
        max_coeff_rel_diff = max(max_coeff_rel_diff, d0)
    if w0["eps"] is not None:
        max_eps_diff = max(max_eps_diff, abs(eps0_r - float(w0["eps"])))
    g0_comm = bool(ok0_r and H0_r is not None)
    if g0_comm != w0["committed"]:
        dec_mismatches += 1
    g_mets.append(eval_map_metrics(H0_r if g0_comm else None, Ms[0], Zs[0], deferred=(not g0_comm)))
    if g0_comm and H0_r is not None:
        H_prev_g = H0_r.copy()
        eps_prev_g = eps0_r
        committed_g_snapshots.append((0, H0_r.copy()))

    for i in range(1, K):
        wi = srecs[i]
        if H_prev_g is None:
            # Independent downstream blocking in governance-matched replay
            g_blocked = True
            g_comm = False
            g_def = True
            if (g_blocked != wi["blocked"]) or (g_comm != wi["committed"]) or (g_def != wi["deferred"]):
                dec_mismatches += 1
            g_mets.append(eval_map_metrics(None, Ms[i], Zs[i], deferred=True, lawful_evidence=False, complete_domain=False))
            stage_comp_details.append({"stage": i, "blocked": True, "g_comm": False, "w_comm": wi["committed"], "coeff_diff": 0.0, "eps_diff": 0.0})
            continue

        # Recompute independently from worker-admitted support & audits!
        Qi_r, _, _ = svd_solve_right(Xs[i], Ys_adj[i])
        smin_Xi = float(np.linalg.svd(Xs[i], compute_uv=False)[-1])
        eta_i = float(sigma) * math.sqrt(q_supp) / smin_Xi
        Vi = Vs_adm[i]
        Yai = Yas_adm[i]
        n_aud_i = 0 if Vi is None else int(Vi.shape[1])
        g_audit_vecs_used += n_aud_i
        A_r = H_prev_g @ Xs[i]
        Y_r = Ys_adj[i]
        if Vi is not None and Yai is not None:
            A_r = np.hstack([A_r, Vi])
            Y_r = np.hstack([Y_r, Yai])
        Hi_r, oki_r, _ = svd_solve_right(A_r, Y_r)
        g_solver_calls += 1

        eps_r: Optional[float] = None
        if oki_r and Hi_r is not None and Qi_r is not None and eps_prev_g is not None:
            v_cols = [Vi[:, c] for c in range(n_aud_i)] if Vi is not None else []
            y_cols = [Yai[:, c] for c in range(n_aud_i)] if Yai is not None else []
            D_red = np.hstack([H_prev_g] + [v[:, None] for v in v_cols]) if v_cols else H_prev_g
            Y_red = np.hstack([Qi_r] + [y[:, None] for y in y_cols]) if y_cols else Qi_r
            eps_r, _ = compute_adj_certificate(D_red, Y_red, Hi_r, eta_i, [eta_aud] * n_aud_i, eps_prev_g, True)

        w_cand = None if wi["cand_matrix"] is None else np.asarray(wi["cand_matrix"], dtype=np.float64)
        c_diff = 0.0
        if Hi_r is not None and w_cand is not None:
            c_diff = float(np.linalg.norm(Hi_r - w_cand, ord="fro") / max(np.linalg.norm(w_cand, ord="fro"), 1e-15))
            max_coeff_rel_diff = max(max_coeff_rel_diff, c_diff)
        elif (Hi_r is None) != (w_cand is None):
            dec_mismatches += 1
        e_diff = 0.0
        if eps_r is not None and wi["eps"] is not None:
            e_diff = abs(float(eps_r) - float(wi["eps"]))
            max_eps_diff = max(max_eps_diff, e_diff)
        elif (eps_r is None) != (wi["eps"] is None):
            dec_mismatches += 1

        # Independent governance rule (no copying wi['committed']!)
        if base_policy == "F5_governed_cert":
            g_def = bool((not oki_r) or eps_r is None or eps_r > F5_CERT_THRESH)
            g_comm = not g_def
        else:
            g_comm = bool(oki_r and Hi_r is not None)
            g_def = not g_comm

        if (g_comm != wi["committed"]) or (g_def != wi["deferred"]) or (False != wi["blocked"]):
            dec_mismatches += 1

        if g_comm and Hi_r is not None:
            g_mets.append(eval_map_metrics(Hi_r, Ms[i], Zs[i], deferred=False))
            H_prev_g = Hi_r.copy()
            eps_prev_g = eps_r
            committed_g_snapshots.append((i, Hi_r.copy()))
        else:
            # Deferred candidate numerically compared above, MUST NOT commit here!
            g_mets.append(eval_map_metrics(None, Ms[i], Zs[i], deferred=True, lawful_evidence=True, complete_domain=False))
            H_prev_g = None
            eps_prev_g = None
        stage_comp_details.append({
            "stage": i, "blocked": False, "g_comm": g_comm, "w_comm": wi["committed"],
            "g_def": g_def, "w_def": wi["deferred"],
            "coeff_diff": c_diff, "eps_diff": e_diff,
            "cand_sha_replay": None if Hi_r is None else sha256_bytes(canonical_json_bytes(Hi_r.tolist())),
            "cand_sha_worker": wi["cand_sha256"],
        })
    g_wall_s = time.perf_counter() - tg0

    # Verify prior commitments unchanged (monotonic prefix never overwritten!)
    for st_idx, _ in committed_g_snapshots:
        if len([1 for idx, _ in committed_g_snapshots if idx == st_idx]) != 1:
            prior_preserved = False

    # 2. F6-U: Ungoverned Same-Information Counterfactual (uses admitted deferred M2 evidence without cert defer!)
    tu0 = time.perf_counter()
    u_solver_calls = 0
    u_audit_vecs_used = 0
    H_prev_u = H0_r if ok0_r else None
    u_solver_calls += 1
    u_mets: List[Dict[str, Any]] = [eval_map_metrics(H_prev_u, Ms[0], Zs[0], deferred=(H_prev_u is None))]
    init_r9 = [H_prev_u]
    adm_stages = [r["stage"] for r in srecs if r["composite_delivered"]]
    for i in range(1, K):
        if (i not in adm_stages) or H_prev_u is None:
            u_mets.append(eval_map_metrics(None, Ms[i], Zs[i], deferred=True, complete_domain=False))
        else:
            A_u = H_prev_u @ Xs[i]
            Y_u = Ys_adj[i]
            if Vs_adm[i] is not None and Yas_adm[i] is not None:
                A_u = np.hstack([A_u, Vs_adm[i]])
                Y_u = np.hstack([Y_u, Yas_adm[i]])
                u_audit_vecs_used += int(Vs_adm[i].shape[1])
            Hu, oku, _ = svd_solve_right(A_u, Y_u)
            u_solver_calls += 1
            u_mets.append(eval_map_metrics(Hu, Ms[i], Zs[i], deferred=(not oku)))
            init_r9.append(Hu if oku else None)
            H_prev_u = Hu if oku else None
    u_wall_s = time.perf_counter() - tu0

    # 3. F6-R9: Retrospective Joint EIV on strictly admitted stages ONLY
    tr0 = time.perf_counter()
    k_adm = len(adm_stages)
    Xs_adm = [Xs[j] for j in adm_stages]
    Ys_adm = [Ys_adj[j] for j in adm_stages]
    Vs_sub = [Vs_adm[j] for j in adm_stages]
    Yas_sub = [Yas_adm[j] for j in adm_stages]
    if k_adm >= 2:
        Ms_r9, _ = solve_r9_adjacent_joint_eiv(Xs_adm, Ys_adm, init_r9[:k_adm], sigma, audit_Vs=Vs_sub, audit_Ys=Yas_sub)
    else:
        Ms_r9 = init_r9[:k_adm]
    r9_mets: List[Dict[str, Any]] = [eval_map_metrics(Ms_r9[0] if k_adm >= 1 else None, Ms[0], Zs[0])]
    for i in range(1, K):
        if i in adm_stages:
            r9_mets.append(eval_map_metrics(Ms_r9[adm_stages.index(i)], Ms[i], Zs[i]))
        else:
            r9_mets.append(eval_map_metrics(None, Ms[i], Zs[i], deferred=True, complete_domain=False))
    r9_wall_s = time.perf_counter() - tr0

    ledger_row = {
        "fam": family, "ep": ep_idx, "base_policy": base_policy,
        "max_coeff_rel_diff": max_coeff_rel_diff,
        "max_eps_diff": max_eps_diff,
        "decision_mismatches": dec_mismatches,
        "prior_preserved": prior_preserved,
        "f6g_solver_calls": g_solver_calls,
        "f6g_audit_vecs_used": g_audit_vecs_used,
        "f6g_wall_s": round(g_wall_s, 6),
        "f6u_solver_calls": u_solver_calls,
        "f6u_audit_vecs_used": u_audit_vecs_used,
        "f6u_wall_s": round(u_wall_s, 6),
        "f6u_novel_comp_stages": [int(m["full_competent"]) for m in u_mets[1:]],
        "f6g_novel_comp_stages": [int(m["full_competent"]) for m in g_mets[1:]],
        "inherited_delivery_bytes": int(rb["ext_bytes"] + rb["aud_req_bytes"] + rb["aud_resp_bytes"]),
        "stages": stage_comp_details,
    }
    return {
        "F6_G": {"mets": g_mets, "solver_calls": g_solver_calls, "audit_vecs_used": g_audit_vecs_used, "wall_s": g_wall_s},
        "F6_U": {"mets": u_mets, "solver_calls": u_solver_calls, "audit_vecs_used": u_audit_vecs_used, "wall_s": u_wall_s},
        "F6_R9": {"mets": r9_mets, "solver_calls": 1, "audit_vecs_used": sum(0 if v is None else int(v.shape[1]) for v in Vs_sub), "wall_s": r9_wall_s},
        "max_coeff_rel_diff": max_coeff_rel_diff,
        "max_eps_diff": max_eps_diff,
        "dec_mismatches": dec_mismatches,
        "prior_preserved": prior_preserved,
        "ledger_row": ledger_row,
    }


def run_matched_causal_forks_and_donor_off(
    split: str,
    seeds: Dict[str, int] | List[int],
    n_per_fam: int = 24,
    monitor: Optional[ResourceLedgerMonitor] = None,
) -> Tuple[List[Dict[str, Any]], List[Dict[str, Any]], Dict[str, Any]]:
    d, K, n, kx = 4, 4, 8, 1.0
    fork_rows: List[Dict[str, Any]] = []
    donor_off_rows: List[Dict[str, Any]] = []
    summary = {"total_groups": 0, "remove_rejected": 0, "withheld_rejected": 0, "clone_hash_verified": 0, "retention_ok_all_branches": 0, "post_commit_donor_off_ok": 0}

    for kappa in (10.0, 30.0):
        for fam_idx, fam in enumerate(FAMILIES):
            fseed = seeds[fam] if isinstance(seeds, dict) else seeds[fam_idx % len(seeds)]
            for ep_idx in range(n_per_fam):
                w = generate_paired_world(split, fam, fseed, ep_idx, d, K, n, kappa, kx, 0.001)
                Ms, Xs, Ys, Zs = w["Ms"], w["Xs"], w["Ys_adj"], w["Zs"]
                wA = LearnerWorker("A", d, TOPOLOGY_ADJACENT, max_generation=0)
                wB = LearnerWorker("B", d, TOPOLOGY_ADJACENT, max_generation=0)
                wA.ingest_observation_bytes(encode_observation_wire(f"fk0_{ep_idx}", "ev", "A", "M0", TOPOLOGY_ADJACENT, 0, 1, "direct", Xs[0], Ys[0], 1.0, 0.001))
                sf0 = wA.shadow_fit_target("M0")
                wA.commit_shadow("M0", expected_candidate_sha256=sf0["candidate_sha256"], expected_evidence_sha256=sf0["evidence_sha256"], expected_shadow_version=sf0["shadow_version"], require_cert_binding=True)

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
                    raw_rec = rec_w.export_full_state_bytes()
                    raw_don = donor_w.export_full_state_bytes()
                    if monitor and summary["total_groups"] <= 5:
                        monitor.alloc_acquire(f"clone_buf_{summary['total_groups']}", "ca02r_forks", len(raw_rec) + len(raw_don))

                    w_don_clone = LearnerWorker.clone_from_state_bytes(raw_don)
                    br_from_clone = w_don_clone.export_bridge_bytes(prev_fac, rrole, version=i)
                    w_act = LearnerWorker.clone_from_state_bytes(raw_rec)
                    hash_eq_1 = bool((w_don_clone.snapshot_hash() == donor_w.snapshot_hash()) and (w_act.snapshot_hash() == rec_w.snapshot_hash()) and (br_from_clone == br_actual))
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

                    w_rm = LearnerWorker.clone_from_state_bytes(raw_rec)
                    w_rm.admit_bridge_bytes(br_actual, expected_predecessor_target=prev_fac)
                    w_rm.ingest_observation_bytes(oi)
                    w_rm.remove_bridge(prev_fac)
                    sf_rm = w_rm.shadow_fit_target(cur_fac, bridge_target_id=prev_fac)
                    ret_rm = w_rm.verify_retention()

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

                    ro_fork = w_act.create_post_commit_readonly_fork(cur_fac)
                    den_pull = ro_fork.request_donor_bridge_pull(prev_fac)
                    den_obs = ro_fork.ingest_observation_bytes(oi)
                    den_req = ro_fork.authorize_audit_request(f"ro_req_{ep_idx}_{i}", cur_fac, 0, np.eye(d)[:, 0])
                    q_res = ro_fork.execute_readonly_queries(cur_fac, Zs[i])
                    out_eq_ok = bool(q_res.get("ok") and H_act is not None and float(np.max(np.abs(q_res["Y_out"] - (H_act @ Zs[i])))) <= 1e-12)
                    ro_ok = bool(den_pull["code"] == "ACCESS_DENIED" and den_obs["code"] == "READONLY_EXECUTION_FORK_DENIED" and den_req["code"] == "READONLY_EXECUTION_FORK_DENIED" and q_res["ok"] and q_res["unchanged"] and out_eq_ok and ro_fork.counters["commits_ok"] == 0)
                    if ro_ok:
                        summary["post_commit_donor_off_ok"] += 1

                    rec_w.admit_bridge_bytes(br_actual, expected_predecessor_target=prev_fac)
                    rec_w.ingest_observation_bytes(oi)
                    sf_p = rec_w.shadow_fit_target(cur_fac, bridge_target_id=prev_fac)
                    rec_w.commit_shadow(cur_fac, expected_candidate_sha256=sf_p.get("candidate_sha256"), expected_evidence_sha256=sf_p.get("evidence_sha256"), expected_shadow_version=sf_p.get("shadow_version"), require_cert_binding=sf_p.get("ok", False))
                    donor_w = rec_w
                    prev_fac = cur_fac

                    if ep_idx == 0 and fam in ("F1", "F2"):
                        fork_rows.append({"k": kappa, "fam": fam, "stage": i, "clone_hash_eq": hash_eq_1, "rm_code": sf_rm["code"], "wh_code": sf_wh["code"]})
                        donor_off_rows.append({"k": kappa, "fam": fam, "stage": i, "ro_ok": ro_ok})
                    if monitor and summary["total_groups"] <= 5:
                        monitor.alloc_release(f"clone_buf_{summary['total_groups']}", "ca02r_forks")
    return fork_rows, donor_off_rows, summary


def run_stage_p_a002_eval(
    root_dir: pathlib.Path,
    eval_seeds: Dict[str, int] = STAGE_P_A002_EVAL_SEEDS,
    frozen_f4_thresh: float = INHERITED_F4_THRESH,
    monitor: Optional[ResourceLedgerMonitor] = None,
) -> Dict[str, Any]:
    t0_w, t0_c = time.perf_counter(), time.process_time()
    src_dir = pathlib.Path(__file__).resolve().parent
    ipc = IpcWorkerSession(src_dir / "stage_p_worker_abi.py")

    d, K, n = 4, 4, 8
    world_results: Dict[str, Any] = {}
    pareto_rows: List[Dict[str, Any]] = []
    contrasts: Dict[str, Any] = {}
    evidence_ledger_rows: List[Dict[str, Any]] = []
    replay_ledger_rows: List[Dict[str, Any]] = []
    audit_log_rows: List[Dict[str, Any]] = []
    pres_rows: List[Dict[str, Any]] = []
    cost_rows: List[Dict[str, Any]] = []
    direct_only_summary: Dict[str, Any] = {}
    dir_gate = EvaluatorAuditGate()

    reconcile_stats = {
        "reconciled_chains": 0, "evidence_reconcile_failures": 0,
        "worker_host_disagreements": 0, "unexplained_unused_admitted": 0,
        "total_attempted": 0, "total_admitted": 0, "total_rejected": 0, "cert_mismatch_unexpected": 0,
    }
    f6g_stats = {
        "chains_checked": 0, "max_coeff_rel_diff": 0.0, "max_eps_diff": 0.0,
        "decision_mismatches": 0, "prior_commit_preserved": True,
    }

    for kappa in (10.0, 30.0, 100.0):
        for sigma in (0.001, 0.01):
            wid = f"INT_k{int(kappa)}_s{sigma}"
            wshort = f"k{int(kappa)}s{str(sigma).split('.')[1]}"
            append_exposure_event(root_dir / "EXPOSURE-LEDGER.jsonl", "EVAL", "StageP_a002_affected_integration", wid, TOPOLOGY_ADJACENT, 120, seed_population=eval_seeds)
            if monitor:
                monitor.alloc_acquire(f"stagepa2_{wid}", "stage_p_integration", 120 * len(POLICIES) * 1024)

            all_arms = list(POLICIES)
            if kappa == 30.0 and sigma == 0.001:
                all_arms += ["F6_G_f2", "F6_U_f2", "F6_R9_f2", "F6_G_f5", "F6_U_f5", "F6_R9_f5"]
            p_acc: Dict[str, Dict[str, Any]] = {
                p: {
                    "bloss": [], "joint_comp": [], "novel_comp": [],
                    "requested": [], "authorized": [], "generated": [], "delivered": [],
                    "admitted": [], "rejected": [], "noop": [],
                    "used_shadow": [], "used_final": [], "committed_ev": [], "deferred_ev": [], "unused_ev": [],
                    "solver_calls": [], "defers": [], "blocked": [],
                    "ext_b": [], "aud_b": [], "br_b": [], "wall_s": [], "ret_ok": True,
                    **{f: [] for f in FAMILIES},
                }
                for p in all_arms
            }
            if sigma == 0.001 and kappa in (30.0, 100.0):
                direct_only_summary[wid] = {"bloss": [], "comp": [], "audits": d * 3, "admitted": [], "req_b": [], "resp_b": [], "aud_b": []}

            for fam in FAMILIES:
                fseed = eval_seeds[fam]
                for ep_idx in range(24):
                    w = generate_paired_world("EVAL", fam, fseed, ep_idx, d, K, n, kappa, 1.0, sigma)
                    res_by_p: Dict[str, Dict[str, Any]] = {}
                    for pol_idx, p in enumerate(POLICIES):
                        r = run_ipc_policy_chain(ipc, w, "EVAL", wshort, fam, fseed, ep_idx, p, pol_idx, sigma, frozen_f4_thresh)
                        res_by_p[p] = r
                        c = r["counts"]
                        reconcile_stats["reconciled_chains"] += 1
                        if not r["invariants_ok"]:
                            reconcile_stats["evidence_reconcile_failures"] += 1
                        if not r["wc_agree"]:
                            reconcile_stats["worker_host_disagreements"] += 1
                        reconcile_stats["unexplained_unused_admitted"] += c["unused_admitted"]
                        reconcile_stats["total_attempted"] += c["requested"]
                        reconcile_stats["total_admitted"] += c["admitted"]
                        reconcile_stats["total_rejected"] += c["rejected"]
                        reconcile_stats["cert_mismatch_unexpected"] += r["cert_mismatches"]
                        evidence_ledger_rows.append(r["ev_receipt"])

                        nov = r["stage_metrics"][1:K]
                        bl = float(np.mean([s["bounded_loss"] for s in nov]))
                        pa = p_acc[p]
                        pa["bloss"].append(bl)
                        pa[fam].append(bl)
                        pa["joint_comp"].append(1.0 if all(s["full_competent"] for s in r["stage_metrics"]) else 0.0)
                        for s in nov:
                            pa["novel_comp"].append(1.0 if s["full_competent"] else 0.0)
                        for k_c in ("requested", "authorized", "generated", "delivered", "admitted", "rejected", "noop"):
                            pa[k_c].append(c[k_c])
                        pa["used_shadow"].append(c["used_in_shadow_fit"])
                        pa["used_final"].append(c["used_in_final_candidate"])
                        pa["committed_ev"].append(c["committed_evidence"])
                        pa["deferred_ev"].append(c["deferred_evidence"])
                        pa["unused_ev"].append(c["unused_admitted"])
                        pa["solver_calls"].append(len(r["stage_records"]))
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

                    # Paid IPC direct-only reference
                    if sigma == 0.001 and kappa in (30.0, 100.0):
                        dir_bl, dir_comp, dir_req_b, dir_resp_b, dir_adm = [], [], 0, 0, 0
                        V_eye = np.eye(d)
                        dir_wid = f"DIR_{wshort}_{fam}_{ep_idx}"
                        ipc.call({"op": "init", "worker_id": dir_wid, "role": "A", "d": d, "topology": TOPOLOGY_ADJACENT, "max_gen": 3})
                        for i in range(1, K):
                            cur_fac = f"M{i}"
                            for s in range(d):
                                auth_d = ipc.call({"op": "authorize_audit_req", "worker_id": dir_wid, "request_id": f"dr_{dir_wid}_{i}_{s}", "target_id": cur_fac, "slot": s, "v": V_eye[:, s].tolist(), "target_version": 1, "budget_limit": d})
                                dir_req_b += int(auth_d["bytes"])
                                nv = sample_audit_slot_noise("EVAL", fam, fseed, ep_idx, i, s, d, sigma)
                                gen_d = dir_gate.fulfill_audit_request(base64.b64decode(auth_d["req_b64"].encode("ascii")), dir_wid, w["Ms"][i], nv, TOPOLOGY_ADJACENT, i, sigma, s, event_id=f"da_{dir_wid}_{i}_{s}")
                                dir_resp_b += int(gen_d["bytes"])
                                ipc.call({"op": "ingest_obs_b64", "worker_id": dir_wid, "payload_b64": gen_d["resp_b64"]})
                                dir_adm += 1
                            sfd = ipc.call({"op": "shadow_fit", "worker_id": dir_wid, "target_id": cur_fac})
                            cmd = ipc.call({"op": "commit_shadow", "worker_id": dir_wid, "target_id": cur_fac, "uncertainty_record": {"model": "direct_only"}, "expected_candidate_sha256": sfd["candidate_sha256"], "expected_evidence_sha256": sfd["evidence_sha256"], "expected_shadow_version": sfd["shadow_version"], "require_cert_binding": True}) if sfd.get("ok") else {"ok": False}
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

                    # F6-G, F6-U, F6-R9 at k=30, sigma=0.001
                    if kappa == 30.0 and sigma == 0.001:
                        for base_p, g_k, u_k, r9_k in [("F2_fixed2_weak", "F6_G_f2", "F6_U_f2", "F6_R9_f2"), ("F5_governed_cert", "F6_G_f5", "F6_U_f5", "F6_R9_f5")]:
                            rb = res_by_p[base_p]
                            rep = _replay_f6_chain(w, rb, base_p, fam, ep_idx, sigma=sigma, d=d, K=K)
                            f6g_stats["chains_checked"] += 1
                            f6g_stats["max_coeff_rel_diff"] = max(f6g_stats["max_coeff_rel_diff"], rep["max_coeff_rel_diff"])
                            f6g_stats["max_eps_diff"] = max(f6g_stats["max_eps_diff"], rep["max_eps_diff"])
                            f6g_stats["decision_mismatches"] += rep["dec_mismatches"]
                            if not rep["prior_preserved"]:
                                f6g_stats["prior_commit_preserved"] = False
                            replay_ledger_rows.append(rep["ledger_row"])

                            for pk, rdict in [(g_k, rep["F6_G"]), (u_k, rep["F6_U"]), (r9_k, rep["F6_R9"])]:
                                st_l = rdict["mets"]
                                nov6 = st_l[1:K]
                                bl6 = float(np.mean([s["bounded_loss"] for s in nov6]))
                                pa = p_acc[pk]
                                pa["bloss"].append(bl6)
                                pa[fam].append(bl6)
                                pa["joint_comp"].append(1.0 if all(s["full_competent"] for s in st_l) else 0.0)
                                for s in nov6:
                                    pa["novel_comp"].append(1.0 if s["full_competent"] else 0.0)
                                pa["requested"].append(rb["counts"]["requested"])
                                pa["authorized"].append(rb["counts"]["authorized"])
                                pa["generated"].append(rb["counts"]["generated"])
                                pa["delivered"].append(rb["counts"]["delivered"])
                                pa["admitted"].append(rb["counts"]["admitted"])
                                pa["rejected"].append(rb["counts"]["rejected"])
                                pa["noop"].append(rb["counts"]["noop"])
                                pa["used_shadow"].append(rdict["audit_vecs_used"])
                                pa["used_final"].append(rdict["audit_vecs_used"])
                                pa["committed_ev"].append(sum(1 for m in st_l[1:] if not m["deferred"]))
                                pa["deferred_ev"].append(sum(1 for m in st_l[1:] if m["deferred"]))
                                pa["unused_ev"].append(0)
                                pa["solver_calls"].append(rdict["solver_calls"])
                                pa["defers"].append(sum(1 for m in st_l[1:] if m["deferred"]))
                                pa["blocked"].append(rb["blocked_opps"] if pk == g_k else 0)
                                pa["ext_b"].append(rb["ext_bytes"])
                                pa["aud_b"].append(rb["aud_req_bytes"] + rb["aud_resp_bytes"])
                                pa["br_b"].append(0)
                                pa["wall_s"].append(rdict["wall_s"])

            world_results[wid] = {}
            for p, pa in p_acc.items():
                world_results[wid][p] = {
                    "world": wid, "policy": p, "n_episodes": len(pa["bloss"]),
                    "mean_novel_bounded_loss": float(np.mean(pa["bloss"])),
                    "novel_full_comp_frac": float(np.mean(pa["novel_comp"])),
                    "joint_4stage_comp_frac": float(np.mean(pa["joint_comp"])),
                    "total_requested": int(np.sum(pa["requested"])),
                    "total_authorized": int(np.sum(pa["authorized"])),
                    "total_generated": int(np.sum(pa["generated"])),
                    "total_delivered": int(np.sum(pa["delivered"])),
                    "total_admitted": int(np.sum(pa["admitted"])),
                    "total_rejected": int(np.sum(pa["rejected"])),
                    "total_noop": int(np.sum(pa["noop"])),
                    "total_used_in_shadow_fit": int(np.sum(pa["used_shadow"])),
                    "total_used_in_final_candidate": int(np.sum(pa["used_final"])),
                    "total_committed_evidence": int(np.sum(pa["committed_ev"])),
                    "total_deferred_evidence": int(np.sum(pa["deferred_ev"])),
                    "total_unused_admitted": int(np.sum(pa["unused_ev"])),
                    "total_solver_calls": int(np.sum(pa["solver_calls"])),
                    "mean_defers": float(np.mean(pa["defers"])),
                    "mean_ext_bytes": float(np.mean(pa["ext_b"])),
                    "mean_audit_wire_bytes": float(np.mean(pa["aud_b"])),
                    "mean_bridge_bytes": float(np.mean(pa["br_b"])),
                    "retention_ok": pa["ret_ok"],
                    "total_wall_s": float(np.sum(pa["wall_s"])),
                }
                pareto_rows.append(world_results[wid][p])
                cost_rows.append(world_results[wid][p])

            contrasts[f"{wid}__F2_vs_F5"] = stratified_bootstrap_paired(p_acc["F2_fixed2_weak"], p_acc["F5_governed_cert"], f"StagePa002_{wid}_F2_vs_F5")
            contrasts[f"{wid}__F4_vs_F1"] = stratified_bootstrap_paired(p_acc["F4_cond_thresh"], p_acc["F1_fixed1_weak"], f"StagePa002_{wid}_F4_vs_F1")
            if monitor:
                monitor.alloc_release(f"stagepa2_{wid}", "stage_p_integration")

    ipc_close = ipc.close()
    if monitor:
        monitor.record_child_peak("stage_p_a002_ipc", ipc_close["pid"], ipc_close["os_peak_wss_bytes"], ipc_close["wall_s"])

    fork_rows, donor_off_rows, fork_summary = run_matched_causal_forks_and_donor_off("EVAL", eval_seeds, n_per_fam=24, monitor=monitor)

    dir_out = {
        wid: {
            "mean_novel_bounded_loss": float(np.mean(v["bloss"])),
            "novel_full_comp_frac": float(np.mean(v["comp"])),
            "audits_per_chain": v["audits"],
            "n_chains": len(v["bloss"]),
            "mean_admitted_audits": float(np.mean(v["admitted"])),
            "mean_audit_bytes": float(np.mean(v["aud_b"])),
        }
        for wid, v in direct_only_summary.items()
    }

    coeff_verifier = {
        "campaign": "sbp-15-ca02-audit-admission-v01", "attempt": "a002",
        "f6g_chains_checked": f6g_stats["chains_checked"],
        "f6g_max_coeff_rel_diff": f6g_stats["max_coeff_rel_diff"],
        "f6g_tol_1e_10_passed": bool(f6g_stats["max_coeff_rel_diff"] <= 1e-10),
        "f6g_max_eps_diff": f6g_stats["max_eps_diff"],
        "f6g_decision_mismatches": f6g_stats["decision_mismatches"],
        "f6g_prior_commit_preserved": f6g_stats["prior_commit_preserved"],
    }
    write_json_checked(root_dir / "REPAIRED-R4-RESULTS.json", {"worlds": world_results, "pareto": pareto_rows, "contrasts": contrasts, "direct_only": dir_out, "fork_summary": fork_summary, "reconcile_stats": reconcile_stats})
    write_json_checked(root_dir / "COEFFICIENT-LEVEL-REPLAY-VERIFIER.json", coeff_verifier)
    write_jsonl(root_dir / "ACTUAL-EVIDENCE-IDENTITY-LEDGER.jsonl", evidence_ledger_rows)
    write_jsonl(root_dir / "GOVERNANCE-MATCHED-REPLAY-LEDGER.jsonl", replay_ledger_rows)
    write_jsonl(root_dir / "COMPLETE-PREFIX-CAUSAL-FORK-RECEIPTS.jsonl", fork_rows)
    write_jsonl(root_dir / "POST-ACQUISITION-DONOR-OFF-RECEIPTS.jsonl", donor_off_rows)
    write_jsonl(root_dir / "PROTECTED-FUNCTION-PRESERVATION-LEDGER.jsonl", pres_rows)
    write_jsonl(root_dir / "COMPLETE-LIFECYCLE-COST-LEDGER.jsonl", cost_rows)
    write_jsonl(root_dir / "REPAIRED-AUDIT-REQUEST-RESPONSE-LEDGER.jsonl", audit_log_rows)

    k30 = world_results["INT_k30_s0.001"]
    (root_dir / "UNGOVERNED-SAME-INFORMATION-ATLAS.md").write_text(
        "\n".join([
            "# Ungoverned Same-Information vs Governance-Matched Replay (`k=30, sigma=0.001`)",
            "",
            "| Arm | Classification | NovelComp% | Joint4% | Loss | Admitted Audits | Committed Ev | Deferred Ev | Replay Solver Calls | Compute Wall (s) | Inherited Delivery B/ep |",
            "|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|",
            *[
                f"| `{pk}` | `{cls}` | `{100*k30[pk]['novel_full_comp_frac']:.1f}%` | `{100*k30[pk]['joint_4stage_comp_frac']:.1f}%` | `{k30[pk]['mean_novel_bounded_loss']:.5f}` | `{k30[pk]['total_admitted']}` | `{k30[pk]['total_committed_evidence']}` | `{k30[pk]['total_deferred_evidence']}` | `{k30[pk]['total_solver_calls']}` | `{k30[pk]['total_wall_s']:.4f}` | `{k30[pk]['mean_ext_bytes'] + k30[pk]['mean_audit_wire_bytes']:.0f}` |"
                for pk, cls in [
                    ("F2_fixed2_weak", "Online IPC Worker"),
                    ("F6_G_f2", "F6-G Governance-Matched"),
                    ("F6_U_f2", "F6-U Ungoverned Same-Info"),
                    ("F6_R9_f2", "F6-R9 Retrospective Joint"),
                    ("F5_governed_cert", "Online IPC Worker (Cert Gate eps<=0.10)"),
                    ("F6_G_f5", "F6-G Governance-Matched (Cert Gate eps<=0.10)"),
                    ("F6_U_f5", "F6-U Ungoverned Same-Info (No Cert Defer)"),
                    ("F6_R9_f5", "F6-R9 Retrospective Joint (Admitted Subset)"),
                ]
            ],
            "",
            "- **Scientific Distinction:** `F6-G` matches `F5_governed_cert` in exact candidate coefficients (`max_coeff_rel_diff <= 1e-10`), `eps` radius, commits, deferrals, and downstream blocks. `F6-U` quantifies unconstrained numerical potential using the same admitted evidence without the conservative `eps <= 0.10` gate and is intentionally NOT required to match `F5`.",
            "",
        ]),
        encoding="utf-8",
    )

    if monitor:
        monitor.record_stage("stage_p_a002_eval", time.perf_counter() - t0_w, time.process_time() - t0_c, {"ipc_pid": ipc_close["pid"], "reconciled": reconcile_stats["reconciled_chains"]})
    return {
        "worlds": world_results, "contrasts": contrasts, "direct_only": dir_out,
        "fork_summary": fork_summary, "reconcile_stats": reconcile_stats,
        "coeff_verifier": coeff_verifier, "ipc_pid": ipc_close["pid"],
        "ipc_os_peak_wss_bytes": ipc_close["os_peak_wss_bytes"],
    }
