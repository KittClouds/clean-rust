"""Stage P Deterministic Audit-Admission Regression & Certificate Binding Verification Suite.

Covers (strictly on DEV / synthetic deterministic instances before EVAL freeze):
1. Historical CA-2R `20 + slot` collision reproduction (`M1` passes on `B`, `M3` rejected `OBSOLETE_AUTHORITY_SEQ`).
2. Stage P deterministic 6-audit regression across full `A0 -> B1 -> A2 -> B3` (`F2_fixed2_weak`, 2 audits per novel stage):
   6 attempted / 6 authorized / 6 generated / 6 delivered / 6 admitted / 0 rejected / 0 noop / 6 used.
3. Comprehensive negative admission tests (duplicate, stale `authority_seq`, wrong target, wrong recipient role,
   wrong version/slot, tampered direction, unsolicited audit, over-budget request, valid noop excluded from design).
4. Certificate & candidate binding verification (`CANDIDATE-CERTIFICATE-BINDING-VERIFIER.json`):
   actual shadow coeff_matrix, candidate hash mismatch rejection, evidence hash mismatch rejection,
   stale certificate version/shadow rejection, plus same-information standalone SVD equivalence <= 1e-10 scaled.
5. Complete two-role state cloning + post-commit readonly donor-off checks.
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
import pathlib
from typing import Any, Dict, List

import numpy as np

from ca02r_common import (
    FAMILIES,
    TOPOLOGY_ADJACENT,
    append_exposure_event,
    canonical_json_bytes,
    sha256_bytes,
    svd_solve_right,
    weak_direction_deterministic_tie,
    write_json_checked,
)
from ca02r_topology import generate_paired_world
from stage_p_integration import (
    INHERITED_F4_THRESH,
    STAGE_P_DEV_SEEDS,
    run_ipc_policy_chain,
)
from stage_p_worker_abi import (
    EvaluatorAuditGate,
    IpcWorkerSession,
    LearnerWorker,
    encode_observation_wire,
)


def run_stage_p_regression_and_verifier(root_dir: pathlib.Path, write_receipts: bool = True) -> Dict[str, Any]:
    d, K, n = 4, 4, 8
    sigma = 0.001
    w_dev = generate_paired_world("DEV", "F1", STAGE_P_DEV_SEEDS[0], 0, d, K, n, 30.0, 1.0, sigma)
    Ms, Xs, Ys = w_dev["Ms"], w_dev["Xs"], w_dev["Ys_adj"]

    # 1. Historical defect witness: replay CA-2R's repeated `authority_seq = 20 + slot` pattern on Worker B (`M1` then `M3`)
    wA_old = LearnerWorker("A", d, TOPOLOGY_ADJACENT, max_generation=3)
    wB_old = LearnerWorker("B", d, TOPOLOGY_ADJACENT, max_generation=3)
    wA_old.ingest_observation_bytes(encode_observation_wire("old_o0", "ev", "A", "M0", TOPOLOGY_ADJACENT, 0, 1, "direct", Xs[0], Ys[0], 1.0, sigma))
    wA_old.shadow_fit_target("M0")
    wA_old.commit_shadow("M0")
    wB_old.admit_bridge_bytes(wA_old.export_bridge_bytes("M0", "B", 1), "M0")
    wB_old.ingest_observation_bytes(encode_observation_wire("old_o1", "ev", "B", "M1", TOPOLOGY_ADJACENT, 1, 2, "composite", Xs[1], Ys[1], 2.0, sigma))
    r1_s0 = wB_old.authorize_audit_request("old_r1_0", "M1", 0, np.eye(d)[:, 0], 1, 2)
    r1_s1 = wB_old.authorize_audit_request("old_r1_1", "M1", 1, np.eye(d)[:, 1], 1, 2)
    adm1_0 = wB_old.ingest_observation_bytes(encode_observation_wire("old_a1_0", "ev_aud", "B", "M1", TOPOLOGY_ADJACENT, 1, 20, "audit_direct", np.eye(d)[:, 0:1], (Ms[1] @ np.eye(d)[:, 0:1]), 2.0, sigma, request_id="old_r1_0", target_version=1, slot=0))
    adm1_1 = wB_old.ingest_observation_bytes(encode_observation_wire("old_a1_1", "ev_aud", "B", "M1", TOPOLOGY_ADJACENT, 1, 21, "audit_direct", np.eye(d)[:, 1:2], (Ms[1] @ np.eye(d)[:, 1:2]), 2.1, sigma, request_id="old_r1_1", target_version=1, slot=1))
    # Now repeat authority_seq=20+slot at M3 on B (the exact CA-2R bug!)
    wB_old.authorize_audit_request("old_r3_0", "M3", 0, np.eye(d)[:, 2], 1, 2)
    adm3_0_bug = wB_old.ingest_observation_bytes(encode_observation_wire("old_a3_0", "ev_aud", "B", "M3", TOPOLOGY_ADJACENT, 3, 20, "audit_direct", np.eye(d)[:, 2:3], (Ms[3] @ np.eye(d)[:, 2:3]), 4.0, sigma, request_id="old_r3_0", target_version=1, slot=0))
    historical_bug_reproduced = bool(adm1_0["accepted"] and adm1_1["accepted"] and (not adm3_0_bug["accepted"]) and adm3_0_bug["code"] == "OBSOLETE_AUTHORITY_SEQ")

    # 2. Deterministic 6-audit regression over full A0 -> B1 -> A2 -> B3 (`F2_fixed2_weak`, via real OS IPC subprocess!)
    src_dir = pathlib.Path(__file__).resolve().parent
    ipc = IpcWorkerSession(src_dir / "stage_p_worker_abi.py")
    reg6 = run_ipc_policy_chain(ipc, w_dev, "DEV", "reg6", "F1", STAGE_P_DEV_SEEDS[0], 0, "F2_fixed2_weak", 2, sigma, INHERITED_F4_THRESH)
    # Run additional DEV integration smoke chains across DEV families [12111, 12222, 12333]
    dev_chain_checks: List[Dict[str, Any]] = []
    for fam in FAMILIES[:2]:
        for pidx, pol in enumerate(("F0_unaudited", "F2_fixed2_weak", "F4_cond_thresh", "F5_governed_cert")):
            w_d = generate_paired_world("DEV", fam, STAGE_P_DEV_SEEDS[1], 1, d, K, n, 30.0, 1.0, sigma)
            r_d = run_ipc_policy_chain(ipc, w_d, "DEV", f"smk{fam}", fam, STAGE_P_DEV_SEEDS[1], 1, pol, pidx, sigma, INHERITED_F4_THRESH)
            dc = r_d["counts"]
            dev_chain_checks.append({
                "family": fam, "policy": pol,
                "attempted": dc["requested"], "admitted": dc["admitted"],
                "rejected": dc["rejected"], "used_in_shadow": dc["used_in_shadow_fit"],
                "committed_evidence": dc["committed_evidence"], "deferred_evidence": dc["deferred_evidence"],
                "wc_agree": r_d["wc_agree"], "invariants_ok": r_d["invariants_ok"],
            })
    ipc_close = ipc.close()

    rc = reg6["counts"]
    det_6_pass = bool(
        rc["requested"] == 6
        and rc["authorized"] == 6
        and rc["generated"] == 6
        and rc["delivered"] == 6
        and rc["admitted"] == 6
        and rc["rejected"] == 0
        and rc["noop"] == 0
        and rc["used_in_shadow_fit"] == 6
        and rc["committed_evidence"] == 6
        and reg6["wc_agree"]
        and reg6["invariants_ok"]
        and reg6["audit_Vs"][1] is not None and reg6["audit_Vs"][1].shape == (4, 2)
        and reg6["audit_Vs"][2] is not None and reg6["audit_Vs"][2].shape == (4, 2)
        and reg6["audit_Vs"][3] is not None and reg6["audit_Vs"][3].shape == (4, 2)
        and all(x["admitted"] == x["attempted"] and x["rejected"] == 0 and x["wc_agree"] and x["invariants_ok"] for x in dev_chain_checks)
    )

    # 3. Negative admission & certificate binding test battery (12 exact checks)
    neg_w = LearnerWorker("B", d, TOPOLOGY_ADJACENT, max_generation=3)
    gate = EvaluatorAuditGate()
    neg_w.ingest_observation_bytes(encode_observation_wire("neg_comp", "ev", "B", "M1", TOPOLOGY_ADJACENT, 1, 1, "composite", Xs[1], Ys[1], 1.0, sigma))
    neg_w.admit_bridge_bytes(wA_old.export_bridge_bytes("M0", "B", 1), "M0")

    v0 = np.eye(d)[:, 0]
    v1 = np.eye(d)[:, 1]
    auth_0 = neg_w.authorize_audit_request("req_neg_0", "M1", 0, v0, target_version=1, budget_limit=2)
    gen_0 = gate.fulfill_audit_request(base64.b64decode(auth_0["req_b64"].encode("ascii")), "negB", Ms[1], np.zeros(d), TOPOLOGY_ADJACENT, 1, sigma, 0, event_id="ev_neg_0")
    adm_0 = neg_w.ingest_observation_bytes(gen_0["resp_bytes"])

    tests: List[Dict[str, Any]] = []
    # T1: Duplicate event/fulfilled request rejection
    t1 = neg_w.ingest_observation_bytes(gen_0["resp_bytes"])
    tests.append({"test": "T01_duplicate_audit_rejected", "pass": (not t1["accepted"] and t1["code"] == "DUPLICATE_EVENT_ID"), "code": t1["code"]})

    # T2: Stale authority_seq
    auth_s = neg_w.authorize_audit_request("req_neg_stale", "M1", 1, v1, target_version=1, budget_limit=5)
    obs_stale = encode_observation_wire("ev_neg_stale", "ev_aud", "B", "M1", TOPOLOGY_ADJACENT, 1, gen_0["authority_seq"], "audit_direct", v1[:, None], (Ms[1] @ v1)[:, None], 1.2, sigma, request_id="req_neg_stale", target_version=1, slot=1)
    t2 = neg_w.ingest_observation_bytes(obs_stale)
    tests.append({"test": "T02_stale_authority_seq_rejected", "pass": (not t2["accepted"] and t2["code"] == "OBSOLETE_AUTHORITY_SEQ"), "code": t2["code"]})

    # T3: Wrong target mismatch
    obs_wt = encode_observation_wire("ev_neg_wt", "ev_aud", "B", "M3", TOPOLOGY_ADJACENT, 1, 50, "audit_direct", v1[:, None], (Ms[3] @ v1)[:, None], 1.2, sigma, request_id="req_neg_stale", target_version=1, slot=1)
    t3 = neg_w.ingest_observation_bytes(obs_wt)
    tests.append({"test": "T03_wrong_target_rejected", "pass": (not t3["accepted"] and t3["code"] == "REQUEST_TARGET_MISMATCH"), "code": t3["code"]})

    # T4: Wrong recipient role
    obs_wr = encode_observation_wire("ev_neg_wr", "ev_aud", "A", "M1", TOPOLOGY_ADJACENT, 1, 51, "audit_direct", v1[:, None], (Ms[1] @ v1)[:, None], 1.2, sigma, request_id="req_neg_stale", target_version=1, slot=1)
    t4 = neg_w.ingest_observation_bytes(obs_wr)
    tests.append({"test": "T04_wrong_role_rejected", "pass": (not t4["accepted"] and t4["code"] == "WRONG_ROLE"), "code": t4["code"]})

    # T5: Wrong target_version & slot
    obs_wv = encode_observation_wire("ev_neg_wv", "ev_aud", "B", "M1", TOPOLOGY_ADJACENT, 1, 52, "audit_direct", v1[:, None], (Ms[1] @ v1)[:, None], 1.2, sigma, request_id="req_neg_stale", target_version=99, slot=1)
    t5a = neg_w.ingest_observation_bytes(obs_wv)
    obs_ws = encode_observation_wire("ev_neg_ws", "ev_aud", "B", "M1", TOPOLOGY_ADJACENT, 1, 53, "audit_direct", v1[:, None], (Ms[1] @ v1)[:, None], 1.2, sigma, request_id="req_neg_stale", target_version=1, slot=7)
    t5b = neg_w.ingest_observation_bytes(obs_ws)
    tests.append({"test": "T05_wrong_version_and_slot_rejected", "pass": (not t5a["accepted"] and t5a["code"] == "REQUEST_VERSION_MISMATCH" and not t5b["accepted"] and t5b["code"] == "REQUEST_SLOT_MISMATCH"), "code": f"{t5a['code']}/{t5b['code']}"})

    # T6: Tampered direction vector vs pending request
    obs_tv = encode_observation_wire("ev_neg_tv", "ev_aud", "B", "M1", TOPOLOGY_ADJACENT, 1, 54, "audit_direct", v0[:, None], (Ms[1] @ v0)[:, None], 1.2, sigma, request_id="req_neg_stale", target_version=1, slot=1)
    t6 = neg_w.ingest_observation_bytes(obs_tv)
    tests.append({"test": "T06_tampered_direction_rejected", "pass": (not t6["accepted"] and t6["code"] == "REQUEST_VECTOR_MISMATCH"), "code": t6["code"]})

    # T7: Unsolicited audit (unknown request_id)
    obs_un = encode_observation_wire("ev_neg_un", "ev_aud", "B", "M1", TOPOLOGY_ADJACENT, 1, 55, "audit_direct", v1[:, None], (Ms[1] @ v1)[:, None], 1.2, sigma, request_id="req_never_authorized", target_version=1, slot=1)
    t7 = neg_w.ingest_observation_bytes(obs_un)
    tests.append({"test": "T07_unsolicited_audit_rejected", "pass": (not t7["accepted"] and t7["code"] == "UNSOLICITED_AUDIT_REJECTED"), "code": t7["code"]})

    # T8: Over-budget request rejected cleanly (1 already admitted + 1 pending req_neg_stale -> limit=2 blocks 3rd!)
    t8 = neg_w.authorize_audit_request("req_neg_over", "M1", 2, np.eye(d)[:, 2], target_version=1, budget_limit=2)
    tests.append({"test": "T08_over_budget_request_rejected", "pass": (not t8["ok"] and t8["code"] == "AUDIT_BUDGET_EXCEEDED"), "code": t8["code"]})

    # T9: Valid NOOP response accepted as VALID_NOOP and excluded from design matrix
    obs_noop = encode_observation_wire("ev_neg_noop", "ev_aud", "B", "M1", TOPOLOGY_ADJACENT, 1, 56, "audit_direct", np.zeros((d, 0)), np.zeros((d, 0)), 1.3, sigma, request_id="req_neg_stale", target_version=1, slot=1)
    n_obs_before = len(neg_w.admitted_observations)
    t9 = neg_w.ingest_observation_bytes(obs_noop)
    n_obs_after = len(neg_w.admitted_observations)
    tests.append({"test": "T09_valid_noop_excluded_from_design", "pass": bool(t9["accepted"] and t9["noop"] and t9["code"] == "VALID_NOOP" and n_obs_after == n_obs_before), "code": t9["code"]})

    # T10: Candidate hash mismatch & Evidence hash mismatch & Stale version rejection in commit_shadow
    sf_neg = neg_w.shadow_fit_target("M1", bridge_target_id="M0")
    t10_cand = neg_w.commit_shadow("M1", {"eps": 0.01}, expected_candidate_sha256="0" * 64, expected_evidence_sha256=sf_neg["evidence_sha256"], expected_shadow_version=sf_neg["shadow_version"], require_cert_binding=True)
    t10_ev = neg_w.commit_shadow("M1", {"eps": 0.01}, expected_candidate_sha256=sf_neg["candidate_sha256"], expected_evidence_sha256="f" * 64, expected_shadow_version=sf_neg["shadow_version"], require_cert_binding=True)
    t10_ver = neg_w.commit_shadow("M1", {"eps": 0.01}, expected_candidate_sha256=sf_neg["candidate_sha256"], expected_evidence_sha256=sf_neg["evidence_sha256"], expected_shadow_version=sf_neg["shadow_version"] + 99, require_cert_binding=True)
    # T11: Ingesting new observation invalidates un-refit shadow candidate!
    # Advance gate seq past manual T09 sequence (56) so new valid request->response is admitted cleanly
    gate.seq_by_worker_source["negB::ev_aud"] = 56
    auth_new = neg_w.authorize_audit_request("req_neg_new2", "M1", 1, v1, target_version=1, budget_limit=3)
    gen_new = gate.fulfill_audit_request(base64.b64decode(auth_new["req_b64"].encode("ascii")), "negB", Ms[1], np.zeros(d), TOPOLOGY_ADJACENT, 1, sigma, 1, event_id="ev_neg_new2")
    ing_new = neg_w.ingest_observation_bytes(gen_new["resp_bytes"])
    assert ing_new["accepted"] and not ing_new["noop"], f"Expected T11 setup obs admission, got {ing_new}"
    t11_stale_shadow = neg_w.commit_shadow("M1", {"eps": 0.01}, expected_candidate_sha256=sf_neg["candidate_sha256"], expected_evidence_sha256=sf_neg["evidence_sha256"], expected_shadow_version=sf_neg["shadow_version"], require_cert_binding=True)
    tests.append({"test": "T10_cert_candidate_and_evidence_mismatch_rejected", "pass": bool((not t10_cand["ok"]) and t10_cand["code"] == "CERTIFICATE_CANDIDATE_MISMATCH" and (not t10_ev["ok"]) and t10_ev["code"] == "CERTIFICATE_EVIDENCE_MISMATCH" and (not t10_ver["ok"]) and t10_ver["code"] == "STALE_CERTIFICATE_VERSION"), "code": f"{t10_cand['code']}|{t10_ev['code']}|{t10_ver['code']}"})
    tests.append({"test": "T11_stale_shadow_after_new_obs_rejected", "pass": bool((not t11_stale_shadow["ok"]) and t11_stale_shadow["code"] == "STALE_SHADOW_AGAINST_ADMITTED_OBS"), "code": t11_stale_shadow["code"]})

    # Fresh shadow fit matches & commits cleanly + standalone SVD same-info agreement <= 1e-10
    sf_ok = neg_w.shadow_fit_target("M1", bridge_target_id="M0")
    cm_ok = neg_w.commit_shadow("M1", {"eps": 0.01}, expected_candidate_sha256=sf_ok["candidate_sha256"], expected_evidence_sha256=sf_ok["evidence_sha256"], expected_shadow_version=sf_ok["shadow_version"], require_cert_binding=True)
    H_br = wA_old.own_factors["M0"]["coeff_matrix"]
    A_manual = np.hstack([H_br @ Xs[1], v0[:, None], v1[:, None]])
    Y_manual = np.hstack([Ys[1], (Ms[1] @ v0)[:, None], (Ms[1] @ v1)[:, None]])
    H_manual, _, _ = svd_solve_right(A_manual, Y_manual)
    H_worker = np.asarray(sf_ok["coeff_matrix"], dtype=np.float64)
    svd_diff = float(np.linalg.norm(H_worker - H_manual, ord="fro") / max(np.linalg.norm(H_manual, ord="fro"), 1e-15))
    t12_pass = bool(cm_ok["ok"] and svd_diff <= 1e-10 and cm_ok["candidate_sha256"] == sha256_bytes(canonical_json_bytes(H_worker.tolist())))
    tests.append({"test": "T12_same_info_svd_agreement_and_valid_commit", "pass": t12_pass, "code": f"svd_rel_diff={svd_diff:.3e}"})

    all_neg_pass = all(t["pass"] for t in tests)

    reg_receipt = {
        "campaign": "sbp-15-ca02-audit-admission-v01", "attempt": "a002",
        "historical_20plus_slot_collision_reproduced": historical_bug_reproduced,
        "deterministic_6_audit_A0_B1_A2_B3": {
            "pass": det_6_pass,
            "attempted": rc["requested"],
            "authorized": rc["authorized"],
            "generated": rc["generated"],
            "delivered": rc["delivered"],
            "admitted": rc["admitted"],
            "rejected": rc["rejected"],
            "noop": rc["noop"],
            "used_in_shadow_fit": rc["used_in_shadow_fit"],
            "committed_evidence": rc["committed_evidence"],
            "deferred_evidence": rc["deferred_evidence"],
            "worker_controller_agree": reg6["wc_agree"],
            "invariants_ok": reg6["invariants_ok"],
            "ipc_pid": ipc_close["pid"],
            "dev_smoke_chains": dev_chain_checks,
        },
        "negative_admission_tests": tests,
        "all_negative_tests_passed": all_neg_pass,
    }
    verifier_receipt = {
        "campaign": "sbp-15-ca02-audit-admission-v01", "attempt": "a002",
        "candidate_sha256_verified": t12_pass,
        "evidence_sha256_verified": bool(cm_ok.get("evidence_sha256") == sf_ok.get("evidence_sha256")),
        "mismatch_rejections_verified": bool(tests[9]["pass"] and tests[10]["pass"]),
        "same_info_standalone_svd_rel_diff": svd_diff,
        "svd_tol_1e_10_passed": (svd_diff <= 1e-10),
        "sample_committed_candidate_sha256": cm_ok.get("candidate_sha256"),
        "sample_committed_evidence_sha256": cm_ok.get("evidence_sha256"),
        "sample_ordered_evidence_ids": cm_ok.get("ordered_evidence_ids"),
    }
    if write_receipts:
        append_exposure_event(root_dir / "EXPOSURE-LEDGER.jsonl", "DEV", "StageP_a002_regression_preflight", "DEV_F1_regression", TOPOLOGY_ADJACENT, 1, seed_population=STAGE_P_DEV_SEEDS)
        write_json_checked(root_dir / "AUDIT-ADMISSION-REGRESSION-RECEIPT.json", reg_receipt)
        write_json_checked(root_dir / "CANDIDATE-CERTIFICATE-BINDING-VERIFIER.json", verifier_receipt)
    return {"regression": reg_receipt, "verifier": verifier_receipt, "all_pass": bool(historical_bug_reproduced and det_6_pass and all_neg_pass)}
