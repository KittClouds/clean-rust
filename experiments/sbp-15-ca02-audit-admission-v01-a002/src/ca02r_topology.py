"""CA-2R Stage R0: Dual-Topology Independent Verifier, Noncommuting Witness,
Stateful Worker / Bridge / Complete-Prefix Clone / Negative Interface Checks & DEV Calibration.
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

import ast
import base64
import copy
import json
import math
import pathlib
import time
from typing import Any, Dict, List, Optional, Tuple

import numpy as np

from ca02r_common import (
    CAMPAIGN_ID,
    DEV_SEEDS,
    FAMILIES,
    RCOND_FIXED,
    SHARED_WORLD_KEY,
    TOPOLOGY_ADJACENT,
    TOPOLOGY_CUMULATIVE,
    ResourceLedgerMonitor,
    build_adjacent_products,
    build_cumulative_products,
    build_support_X,
    canonical_json_bytes,
    eval_map_metrics,
    quantile_summary,
    sample_factors_M,
    sample_noise_prefix,
    sample_query_vectors,
    sample_support_Q,
    sha256_bytes,
    svd_solve_right,
    write_json_checked,
    write_jsonl,
)
from stage_p_worker_abi import (
    IpcWorkerSession,
    LearnerWorker,
    encode_bridge_wire,
    encode_observation_wire,
)


def independent_verify_tapes(
    Ms: List[np.ndarray],
    Xs: List[np.ndarray],
    Es: List[np.ndarray],
    Ys: List[np.ndarray],
    topology: str,
    tol: float = 1e-10,
) -> Tuple[bool, List[float]]:
    """Independent reference verifier computing exact products from Ms directly without shared helper code."""
    K = len(Ms)
    scaled_errs: List[float] = []
    cum_prod = Ms[0].copy()
    for i in range(K):
        if i == 0:
            intended = Ms[0]
        elif topology == TOPOLOGY_ADJACENT:
            # Direct product of two adjacent factors only
            intended = Ms[i] @ Ms[i - 1]
        elif topology == TOPOLOGY_CUMULATIVE:
            cum_prod = Ms[i] @ cum_prod
            intended = cum_prod
        else:
            raise ValueError(f"Unknown topology {topology}")
        lhs = Ys[i] - Es[i]
        rhs = intended @ Xs[i]
        denom = max(float(np.linalg.norm(rhs, ord="fro")), 1e-15)
        scaled_errs.append(float(np.linalg.norm(lhs - rhs, ord="fro") / denom))
    return all(e <= tol for e in scaled_errs), scaled_errs


def generate_paired_world(
    split: str,
    family: str,
    family_seed: int,
    episode: int,
    d: int,
    K: int,
    n: int,
    kappa: float,
    kx: float,
    sigma: float,
    singular_rank_m0: Optional[int] = None,
) -> Dict[str, Any]:
    """Generates paired exogenous targets, supports, noise, and BOTH topology observations from identical streams."""
    Ms = sample_factors_M(split, family, family_seed, episode, d, K, kappa, singular_rank_m0=singular_rank_m0)
    Ps_adj = build_adjacent_products(Ms)
    Cs_cum = build_cumulative_products(Ms)
    m = n // d
    Xs: List[np.ndarray] = []
    Es: List[np.ndarray] = []
    Zs: List[np.ndarray] = []
    Ys_adj: List[np.ndarray] = []
    Ys_cum: List[np.ndarray] = []
    for i in range(K):
        Q = sample_support_Q(split, family, family_seed, episode, i, d)
        X = build_support_X(Q, d, m, kx, family)
        E = sample_noise_prefix(split, family, family_seed, episode, i, d, n, sigma)
        Xs.append(X)
        Es.append(E)
        Zs.append(sample_query_vectors(split, family, family_seed, episode, i, d, 64))
        Ys_adj.append((Ps_adj[i] @ X + E).astype(np.float64))
        Ys_cum.append((Cs_cum[i] @ X + E).astype(np.float64))
    return {
        "Ms": Ms,
        "Ps_adj": Ps_adj,
        "Cs_cum": Cs_cum,
        "Xs": Xs,
        "Es": Es,
        "Zs": Zs,
        "Ys_adj": Ys_adj,
        "Ys_cum": Ys_cum,
    }


def _verify_noncommuting_topology_witness(tol: float = 1e-10) -> Dict[str, Any]:
    """R0.4: Exact 2x2 noncommuting witness verifying ADJACENT_FACTOR vs CUMULATIVE_PRODUCT."""
    M0 = np.array([[2.0, 0.0], [0.0, 1.0]], dtype=np.float64)
    M1 = np.array([[1.0, 1.0], [0.0, 1.0]], dtype=np.float64)
    M2 = np.array([[0.0, 1.0], [1.0, 0.0]], dtype=np.float64)
    M3 = np.array([[1.0, 0.0], [0.0, 3.0]], dtype=np.float64)
    Ms = [M0, M1, M2, M3]

    Ps = build_adjacent_products(Ms)
    Cs = build_cumulative_products(Ms)

    exp_P2 = np.array([[0.0, 1.0], [1.0, 1.0]], dtype=np.float64)
    exp_P3 = np.array([[0.0, 1.0], [3.0, 0.0]], dtype=np.float64)
    exp_C2 = np.array([[0.0, 1.0], [2.0, 1.0]], dtype=np.float64)
    exp_C3 = np.array([[0.0, 1.0], [6.0, 3.0]], dtype=np.float64)

    first_link_equal = bool(np.allclose(Ps[1], Cs[1], atol=tol))
    p2_ok = bool(np.max(np.abs(Ps[2] - exp_P2)) <= tol)
    p3_ok = bool(np.max(np.abs(Ps[3] - exp_P3)) <= tol)
    c2_ok = bool(np.max(np.abs(Cs[2] - exp_C2)) <= tol)
    c3_ok = bool(np.max(np.abs(Cs[3] - exp_C3)) <= tol)
    subsequent_differ = bool(np.linalg.norm(Ps[2] - Cs[2]) > 0.5 and np.linalg.norm(Ps[3] - Cs[3]) > 1.0)
    wrong_order_diff = float(np.linalg.norm(Ps[1] - (M0 @ M1)))

    # Exercise actual LearnerWorker execution on BOTH topologies using this exact witness
    X_id = np.hstack([np.eye(2), np.eye(2)])
    results_worker: Dict[str, Any] = {}
    for topo, target_prods in [(TOPOLOGY_ADJACENT, Ps), (TOPOLOGY_CUMULATIVE, Cs)]:
        wA = LearnerWorker("A", 2, topo, max_generation=3)
        wB = LearnerWorker("B", 2, topo, max_generation=3)
        # i = 0 (A fits M0)
        wA.ingest_observation_bytes(encode_observation_wire("w0", "ev", "A", "M0", topo, 0, 1, "direct", X_id, target_prods[0] @ X_id, 1.0, 0.0))
        wA.shadow_fit_target("M0")
        wA.commit_shadow("M0")
        prev_tid = "M0"
        prev_donor = wA
        rel_errs = [eval_map_metrics(wA.export_public_read_view("M0")["coeff_matrix"], Ms[0])["relF"]]
        for i in range(1, 4):
            rec_role = "B" if i % 2 == 1 else "A"
            w_rec = wB if rec_role == "B" else wA
            br_bytes = prev_donor.export_bridge_bytes(prev_tid, rec_role, version=i, cumulative_target_id=f"C{i-1}")
            exp_pred = prev_tid if topo == TOPOLOGY_ADJACENT else f"C{i-1}"
            adm = w_rec.admit_bridge_bytes(br_bytes, expected_predecessor_target=exp_pred)
            assert adm["accepted"], adm
            w_rec.ingest_observation_bytes(encode_observation_wire(f"w{i}", "ev", rec_role, f"M{i}", topo, i, i + 1, "composite", X_id, target_prods[i] @ X_id, float(i + 1), 0.0))
            sf = w_rec.shadow_fit_target(f"M{i}", bridge_target_id=exp_pred)
            cm = w_rec.commit_shadow(f"M{i}")
            assert sf["ok"] and cm["ok"]
            rel_errs.append(eval_map_metrics(w_rec.export_public_read_view(f"M{i}")["coeff_matrix"], Ms[i])["relF"])
            prev_tid = f"M{i}"
            prev_donor = w_rec

        # Test switching topology or wrong bridge identity is rejected!
        other_topo = TOPOLOGY_CUMULATIVE if topo == TOPOLOGY_ADJACENT else TOPOLOGY_ADJACENT
        w_wrong = LearnerWorker("A", 2, other_topo, max_generation=3)
        br_cross = wB.export_bridge_bytes("M1", "A", version=10, cumulative_target_id="C1")
        rej_cross = w_wrong.admit_bridge_bytes(br_cross)
        # Wrong predecessor target rejection
        br_self = wA.export_bridge_bytes("M0", "B", version=11, cumulative_target_id="C0")
        rej_pred = wB.admit_bridge_bytes(br_self, expected_predecessor_target="M99")
        results_worker[topo] = {
            "relF_all_stages": rel_errs,
            "all_exact": all(e <= tol for e in rel_errs),
            "topology_switch_rejected": (not rej_cross["accepted"] and rej_cross["code"] == "TOPOLOGY_MISMATCH"),
            "wrong_pred_rejected": (not rej_pred["accepted"] and rej_pred["code"] == "PREDECESSOR_IDENTITY_MISMATCH"),
        }

    overall = bool(
        first_link_equal and p2_ok and p3_ok and c2_ok and c3_ok
        and subsequent_differ and wrong_order_diff > 0.5
        and all(v["all_exact"] and v["topology_switch_rejected"] and v["wrong_pred_rejected"] for v in results_worker.values())
    )
    return {
        "overall_pass": overall,
        "first_link_equal": first_link_equal,
        "P2_exact": p2_ok,
        "P3_exact": p3_ok,
        "C2_exact": c2_ok,
        "C3_exact": c3_ok,
        "subsequent_differ": subsequent_differ,
        "wrong_order_diff_M1M0_vs_M0M1": wrong_order_diff,
        "worker_execution": results_worker,
    }


def _ast_worker_scan(worker_path: pathlib.Path) -> Dict[str, Any]:
    src = worker_path.read_text(encoding="utf-8")
    tree = ast.parse(src)
    bad = {"sample_factors_M", "build_adjacent_products", "build_cumulative_products", "DEV_SEEDS", "EVAL_FAMILY_SEEDS", "generate_paired_world"}
    hits = []
    for node in ast.walk(tree):
        if isinstance(node, ast.ImportFrom):
            for al in node.names:
                if al.name in bad:
                    hits.append(al.name)
        elif isinstance(node, ast.Name) and node.id in bad:
            hits.append(node.id)
    return {"file": str(worker_path), "sha256": sha256_bytes(src.encode("utf-8")), "forbidden_hits": sorted(set(hits)), "clean": len(hits) == 0}


def run_stage_r0_preflight(
    root_dir: pathlib.Path,
    monitor: Optional[ResourceLedgerMonitor] = None,
) -> Dict[str, Any]:
    """Runs Stage R0 checks (noncommuting witness, AST scan, negative/clone/IPC tests, DEV generator verification)."""
    t0_w = time.perf_counter()
    t0_c = time.process_time()
    src_dir = pathlib.Path(__file__).resolve().parent
    worker_abi_path = src_dir / "stage_p_worker_abi.py"

    # 1. Noncommuting 2x2 witness + worker boundary check
    witness_res = _verify_noncommuting_topology_witness()
    ast_res = _ast_worker_scan(worker_abi_path)

    # 2. All 12 Negative Interface Tests + Valid No-Op + Deep Prefix Clone Verification + OS Subprocess IPC
    d = 4
    dev_ep = generate_paired_world("DEV", "F1", DEV_SEEDS[0], 0, d, 4, 8, kappa=10.0, kx=1.0, sigma=0.0)
    Ms, Xs, Ys_adj, Ys_cum = dev_ep["Ms"], dev_ep["Xs"], dev_ep["Ys_adj"], dev_ep["Ys_cum"]

    wA = LearnerWorker("A", d, TOPOLOGY_ADJACENT, max_generation=0)
    wB = LearnerWorker("B", d, TOPOLOGY_ADJACENT, max_generation=0)
    obs0 = encode_observation_wire("ev0", "ev", "A", "M0", TOPOLOGY_ADJACENT, 0, 1, "direct", Xs[0], Ys_adj[0], 1.0, 0.0)
    wA.ingest_observation_bytes(obs0)
    wA.shadow_fit_target("M0")
    wA.commit_shadow("M0")
    br0_to_B = wA.export_bridge_bytes("M0", "B", version=1)

    neg_receipts: List[Dict[str, Any]] = []

    def _rec(name: str, res: Dict[str, Any], passed: bool) -> None:
        neg_receipts.append({"test": name, "passed": bool(passed), "result": res})

    # (1) Wrong topology on observation & bridge
    obs_wrong_top = encode_observation_wire("ev_wt", "ev", "B", "M1", TOPOLOGY_CUMULATIVE, 0, 1, "composite", Xs[1], Ys_cum[1], 1.0, 0.0)
    r_wt_obs = wB.ingest_observation_bytes(obs_wrong_top)
    _rec("wrong_topology_obs", r_wt_obs, r_wt_obs["code"] == "TOPOLOGY_MISMATCH" and r_wt_obs["state_unchanged"])

    wB_cum = LearnerWorker("B", d, TOPOLOGY_CUMULATIVE, max_generation=1)
    r_wt_br = wB_cum.admit_bridge_bytes(br0_to_B)
    _rec("wrong_topology_bridge", r_wt_br, r_wt_br["code"] == "TOPOLOGY_MISMATCH" and r_wt_br["state_unchanged"])

    # (2) Wrong predecessor target
    r_wp = wB.admit_bridge_bytes(br0_to_B, expected_predecessor_target="M99")
    _rec("wrong_predecessor_target", r_wp, r_wp["code"] == "PREDECESSOR_IDENTITY_MISMATCH" and r_wp["state_unchanged"])

    # (3) Wrong recipient
    br_to_A = wA.export_bridge_bytes("M0", "A", version=2)
    r_wr = wB.admit_bridge_bytes(br_to_A)
    _rec("wrong_recipient", r_wr, r_wr["code"] == "WRONG_RECIPIENT" and r_wr["state_unchanged"])

    # (4) Invalid checksum & malformed payload
    mut = json.loads(obs0.decode("utf-8")); mut["Y"][0][0] += 1.0
    r_cs = wB.ingest_observation_bytes(canonical_json_bytes(mut))
    _rec("bad_checksum", r_cs, r_cs["code"] == "BAD_CHECKSUM" and r_cs["state_unchanged"])
    r_mal = wB.ingest_observation_bytes(b"{malformed")
    _rec("malformed_payload", r_mal, r_mal["code"] == "MALFORMED_JSON" and r_mal["state_unchanged"])

    # (5) Future generation, duplicate delivery, stale version
    obs_fut = encode_observation_wire("ev_fut", "ev", "A", "M0", TOPOLOGY_ADJACENT, 5, 9, "direct", Xs[0], Ys_adj[0], 1.0, 0.0)
    r_fut = wA.ingest_observation_bytes(obs_fut)
    _rec("future_generation", r_fut, r_fut["code"] == "FUTURE_GENERATION_REJECTED" and r_fut["state_unchanged"])

    r_dup = wA.ingest_observation_bytes(obs0)
    _rec("duplicate_delivery", r_dup, r_dup["code"] == "DUPLICATE_EVENT_ID" and r_dup["state_unchanged"])

    obs_stale_seq = encode_observation_wire("ev0_newid", "ev", "A", "M0", TOPOLOGY_ADJACENT, 0, 1, "direct", Xs[0], Ys_adj[0], 1.0, 0.0)
    r_stale_obs = wA.ingest_observation_bytes(obs_stale_seq)
    _rec("stale_authority_seq", r_stale_obs, r_stale_obs["code"] == "OBSOLETE_AUTHORITY_SEQ" and r_stale_obs["state_unchanged"])

    # (6) Missing bridge & missing support
    wB.advance_generation(1)
    obs1 = encode_observation_wire("ev1", "ev", "B", "M1", TOPOLOGY_ADJACENT, 1, 2, "composite", Xs[1], Ys_adj[1], 2.0, 0.0)
    wB.ingest_observation_bytes(obs1)
    r_miss_br = wB.shadow_fit_target("M1", bridge_target_id="M0")
    _rec("missing_bridge", r_miss_br, r_miss_br["code"] == "MISSING_REQUIRED_BRIDGE")

    wB.admit_bridge_bytes(br0_to_B, expected_predecessor_target="M0")
    r_stale_br = wB.admit_bridge_bytes(br0_to_B, expected_predecessor_target="M0")
    _rec("stale_bridge_version", r_stale_br, r_stale_br["code"] == "OBSOLETE_OR_DUPLICATE_BRIDGE_VERSION" and r_stale_br["state_unchanged"])

    wB_nosup = LearnerWorker("B", d, TOPOLOGY_ADJACENT, max_generation=1)
    wB_nosup.admit_bridge_bytes(wA.export_bridge_bytes("M0", "B", version=1), expected_predecessor_target="M0")
    r_miss_sup = wB_nosup.shadow_fit_target("M1", bridge_target_id="M0")
    _rec("missing_support", r_miss_sup, r_miss_sup["code"] == "NO_ADMITTED_SUPPORT")

    # (7) Unauthorized overwrite on wA M0
    wA.shadow_fit_target("M0")
    r_ovw = wA.commit_shadow("M0", allow_overwrite=False)
    _rec("unauthorized_overwrite", r_ovw, r_ovw["code"] == "UNAUTHORIZED_OVERWRITE" and r_ovw["pre_hash"] == r_ovw["post_hash"])

    # (8) Prohibited donor access (post-commit readonly fork & channel off)
    ro_a0 = wA.create_post_commit_readonly_fork("M0")
    r_ro_pull = ro_a0.request_donor_bridge_pull("M1")
    r_ro_obs = ro_a0.ingest_observation_bytes(obs1)
    r_ro_q = ro_a0.execute_readonly_queries("M0", np.eye(d))
    _rec("prohibited_donor_access_ro_fork", r_ro_pull, r_ro_pull["code"] == "ACCESS_DENIED" and r_ro_obs["code"] == "READONLY_EXECUTION_FORK_DENIED" and r_ro_q["unchanged"])

    # (9) Valid no-op preserves numerical maps and retention
    obs_noop = encode_observation_wire("ev_noop", "ev", "A", "M0", TOPOLOGY_ADJACENT, 0, 5, "direct", np.zeros((d, 0)), np.zeros((d, 0)), 5.0, 0.0)
    h_m0_before = sha256_bytes(np.ascontiguousarray(wA.own_factors["M0"]["coeff_matrix"]).tobytes())
    r_noop = wA.ingest_observation_bytes(obs_noop)
    h_m0_after = sha256_bytes(np.ascontiguousarray(wA.own_factors["M0"]["coeff_matrix"]).tobytes())
    _rec("valid_noop", r_noop, r_noop["accepted"] and r_noop["noop"] and h_m0_before == h_m0_after)

    # 3. Complete-prefix deep cloning check + OS IPC subprocess verification
    wB.shadow_fit_target("M1", bridge_target_id="M0")
    wB.commit_shadow("M1")
    raw_clone = wB.export_full_state_bytes()
    wB_clone = LearnerWorker.clone_from_state_bytes(raw_clone)
    clone_hash_match = (wB.snapshot_hash() == wB_clone.snapshot_hash())
    # Mutate clone only via remove_bridge and confirm original wB unaffected!
    wB_clone.remove_bridge("M0")
    no_shared_mutation = ("M0" in wB.admitted_bridges and "M0" not in wB_clone.admitted_bridges)
    clone_verifier = {
        "serialized_bytes": len(raw_clone),
        "hash_match": clone_hash_match,
        "isolated_after_mutation": no_shared_mutation,
        "retention_clone_ok": wB_clone.verify_retention()["ok"],
        "pass": bool(clone_hash_match and no_shared_mutation and wB_clone.verify_retention()["ok"]),
    }

    # Persistent OS Subprocess IPC check across BOTH topologies on DEV F1 ep0
    ipc = IpcWorkerSession(worker_abi_path)
    bridge_identity_receipts = []
    ipc_topo_pass = {}
    for topo, y_list, true_prods in [(TOPOLOGY_ADJACENT, Ys_adj, dev_ep["Ps_adj"]), (TOPOLOGY_CUMULATIVE, Ys_cum, dev_ep["Cs_cum"])]:
        ipc.call({"op": "init", "worker_id": f"A_{topo}", "role": "A", "d": d, "topology": topo, "max_gen": 3})
        ipc.call({"op": "init", "worker_id": f"B_{topo}", "role": "B", "d": d, "topology": topo, "max_gen": 3})
        o0 = encode_observation_wire(f"d0_{topo}", "ev", "A", "M0", topo, 0, 1, "direct", Xs[0], y_list[0], 1.0, 0.0)
        ipc.call({"op": "ingest_obs_b64", "worker_id": f"A_{topo}", "payload_b64": base64.b64encode(o0).decode("ascii")})
        ipc.call({"op": "shadow_fit", "worker_id": f"A_{topo}", "target_id": "M0"})
        ipc.call({"op": "commit_shadow", "worker_id": f"A_{topo}", "target_id": "M0"})
        prev_wid = f"A_{topo}"
        prev_fac = "M0"
        rel_errs = [eval_map_metrics(np.asarray(ipc.call({"op": "read_view", "worker_id": prev_wid, "target_id": "M0"})["view"]["coeff_matrix"]), Ms[0])["relF"]]
        for i in range(1, 4):
            rrole = "B" if i % 2 == 1 else "A"
            rwid = f"{rrole}_{topo}"
            exp_pred = prev_fac if topo == TOPOLOGY_ADJACENT else f"C{i-1}"
            br = ipc.call({"op": "export_bridge_b64", "worker_id": prev_wid, "factor_target_id": prev_fac, "intended_recipient": rrole, "version": i, "cumulative_target_id": f"C{i-1}"})
            adm = ipc.call({"op": "admit_bridge_b64", "worker_id": rwid, "payload_b64": br["payload_b64"], "expected_predecessor_target": exp_pred})
            oi = encode_observation_wire(f"d{i}_{topo}", "ev", rrole, f"M{i}", topo, i, i + 1, "composite", Xs[i], y_list[i], float(i + 1), 0.0)
            ipc.call({"op": "ingest_obs_b64", "worker_id": rwid, "payload_b64": base64.b64encode(oi).decode("ascii")})
            sf = ipc.call({"op": "shadow_fit", "worker_id": rwid, "target_id": f"M{i}", "bridge_target_id": exp_pred})
            cm = ipc.call({"op": "commit_shadow", "worker_id": rwid, "target_id": f"M{i}"})
            rv = ipc.call({"op": "read_view", "worker_id": rwid, "target_id": f"M{i}"})
            rel_errs.append(eval_map_metrics(np.asarray(rv["view"]["coeff_matrix"]), Ms[i])["relF"])
            bridge_identity_receipts.append({
                "topology": topo,
                "stage": i,
                "donor_worker": prev_wid,
                "recipient_worker": rwid,
                "bridge_bytes": br["bytes"],
                "admitted_bridge_id": adm.get("bridge_id"),
                "admitted_sha256": adm.get("bridge_sha256"),
                "shadow_fit_used_bridge_id": sf.get("bridge_used_id"),
                "commit_retention_ok": cm["retention"]["ok"],
            })
            prev_wid = rwid
            prev_fac = f"M{i}"
        ipc_topo_pass[topo] = {"relF_errors": rel_errs, "all_clean": all(e <= 1e-10 for e in rel_errs)}
    ipc_close = ipc.close()
    if monitor is not None:
        monitor.record_child_peak("r0_ipc_worker", ipc_close["pid"], ipc_close["os_peak_wss_bytes"], ipc_close["wall_s"])

    # 4. Verify DEV observation tapes with independent generator verifier
    dev_gen_receipts: List[Dict[str, Any]] = []
    max_dev_gen_err = 0.0
    for fam in FAMILIES:
        for fseed in DEV_SEEDS:
            for ep_idx in range(4):
                w = generate_paired_world("DEV", fam, fseed, ep_idx, 4, 4, 8, 30.0, 1.0, 0.001)
                ok_a, errs_a = independent_verify_tapes(w["Ms"], w["Xs"], w["Es"], w["Ys_adj"], TOPOLOGY_ADJACENT)
                ok_c, errs_c = independent_verify_tapes(w["Ms"], w["Xs"], w["Es"], w["Ys_cum"], TOPOLOGY_CUMULATIVE)
                max_dev_gen_err = max(max_dev_gen_err, max(errs_a), max(errs_c))
                if ep_idx == 0 and fseed == DEV_SEEDS[0]:
                    dev_gen_receipts.append({
                        "split": "DEV", "family": fam, "seed": fseed, "episode": ep_idx,
                        "adj_ok": ok_a, "adj_max_scaled_err": max(errs_a),
                        "cum_ok": ok_c, "cum_max_scaled_err": max(errs_c),
                    })

    bridge_verifier_doc = {
        "receipt_count": len(bridge_identity_receipts),
        "all_used_exact_admitted_bridge": all(r["admitted_bridge_id"] == r["shadow_fit_used_bridge_id"] and r["commit_retention_ok"] for r in bridge_identity_receipts),
        "ipc_topology_clean_results": ipc_topo_pass,
        "ipc_child_pid": ipc_close["pid"],
        "ipc_child_os_peak_wss_bytes": ipc_close["os_peak_wss_bytes"],
        "receipts": bridge_identity_receipts,
    }

    all_neg_ok = all(r["passed"] for r in neg_receipts)
    overall_r0 = bool(
        witness_res["overall_pass"]
        and ast_res["clean"]
        and all_neg_ok
        and clone_verifier["pass"]
        and bridge_verifier_doc["all_used_exact_admitted_bridge"]
        and all(v["all_clean"] for v in ipc_topo_pass.values())
        and max_dev_gen_err <= 1e-10
    )

    write_json_checked(root_dir / "NONCOMMUTING-TOPOLOGY-VERIFIER.json", witness_res)
    write_json_checked(root_dir / "ACQUIRED-BRIDGE-IDENTITY-VERIFIER.json", bridge_verifier_doc)
    write_json_checked(root_dir / "PREFIX-STATE-CLONE-VERIFIER.json", clone_verifier)
    write_jsonl(root_dir / "NEGATIVE-INTERFACE-RECEIPTS.jsonl", neg_receipts)
    write_jsonl(root_dir / "ACTUAL-GENERATOR-TOPOLOGY-RECEIPTS.jsonl", dev_gen_receipts)

    (root_dir / "STATEFUL-WORKER-ABI.md").write_text(
        "\n".join([
            "# CA-2R Stateful Worker & Evaluator ABI",
            "",
            f"- **Static AST Boundary Audit:** `clean={ast_res['clean']}` (`forbidden_hits={ast_res['forbidden_hits']}`)",
            f"- **Isolated Child OS IPC Worker:** `pid={ipc_close['pid']}`, `os_peak_wss={ipc_close['os_peak_wss_bytes'] / (1024**2):.2f} MiB`",
            f"- **Noncommuting 2x2 Witness (`R0.4`):** `overall_pass={witness_res['overall_pass']}`",
            f"- **Bridge Provenance & Admission (`R0.6`):** `all_used_exact_admitted_bridge={bridge_verifier_doc['all_used_exact_admitted_bridge']}`",
            f"- **Complete-Prefix Deep State Cloning (`R0.8`):** `pass={clone_verifier['pass']}` (`bytes={clone_verifier['serialized_bytes']}`)",
            f"- **Negative Interface Checks (`R0.9`):** `{sum(1 for r in neg_receipts if r['passed'])}/{len(neg_receipts)}` passed (including valid no-op).",
            "",
        ]),
        encoding="utf-8",
    )

    if monitor is not None:
        monitor.record_stage("stage_r0", time.perf_counter() - t0_w, time.process_time() - t0_c, {"overall_r0": overall_r0})
    return {
        "overall_pass": overall_r0,
        "witness": witness_res,
        "ast": ast_res,
        "neg_count": len(neg_receipts),
        "neg_passed": sum(1 for r in neg_receipts if r["passed"]),
        "clone_pass": clone_verifier["pass"],
        "dev_max_scaled_gen_err": max_dev_gen_err,
    }
