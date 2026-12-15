"""Phase P0: CA-3 Reciprocal Operational Qualification (Independent A0->B1->A2->B3, 9 Forks, IPC, Lifecycle Drift)."""
from __future__ import annotations

import copy
import json
import pathlib
import time
from typing import Any, Dict, List, Optional, Sequence, Tuple

import numpy as np

from ca04_common import (
    CA4_DEV_SEEDS,
    CA4_EVAL_SEEDS,
    ResourceLedgerMonitor,
    append_exposure_event,
    gf2_inv,
    gf2_rank_int_list,
    gf2_span_complement_basis,
    int_to_vec_gf2,
    make_pcg64,
    sample_gl_gf2,
    wilson_ci,
    write_json_checked,
    write_jsonl,
    write_text_checked,
)
from ca04_worker_abi import GF2Participant, GF2WorldOracle, IpcWorkerClient


def _sample_perm(rng: np.random.Generator, d: int) -> np.ndarray:
    N = (1 << d) - 1
    vals = np.arange(1, N + 1, dtype=np.int32)
    rng.shuffle(vals)
    return vals


def _gather_until_rank_d(oracle: GF2WorldOracle, epoch_tag: str, ord_addrs: np.ndarray, actor: str) -> Tuple[List[int], List[np.ndarray], int]:
    """Worker queries oracle addresses sequentially without peeking until rank d is collected."""
    d = oracle.dim
    masks: List[int] = []
    q_addrs: List[int] = []
    q_vecs: List[np.ndarray] = []
    rk = 0
    total_q = 0
    for a in ord_addrs.tolist():
        total_q += 1
        v = oracle.query_address(epoch_tag, int(a), actor=actor)
        q_addrs.append(int(a))
        q_vecs.append(v)
        m = sum((int(v[i]) & 1) << i for i in range(d))
        if gf2_rank_int_list(masks + [m]) > rk:
            masks.append(m)
            rk += 1
        if rk == d:
            break
    return q_addrs, q_vecs, total_q


def _run_b3_with_selected_addr(
    wB3: GF2Participant,
    oracle: GF2WorldOracle,
    S_basis: np.ndarray,
    Y_sup: np.ndarray,
    sel_addr: Optional[int],
    allow_cold_fallback_addr: Optional[int] = None,
) -> Dict[str, Any]:
    """B3 acquires W_prime using d-1 shared supports + 1 chosen address (or defers cleanly if missing/invalid)."""
    addr_to_use = sel_addr if sel_addr is not None else allow_cold_fallback_addr
    if addr_to_use is None:
        return {"committed": False, "deferred": True, "w_prime_recovered": False, "sel_addr": None}
    x_obs = oracle.query_address("pi2_canonical", int(addr_to_use), actor="B3")
    y_obs = oracle.query_map_action("W_prime", x_obs, actor="B3")
    X_full = np.column_stack([S_basis, x_obs]).astype(np.uint8)
    Y_full = np.column_stack([Y_sup, y_obs]).astype(np.uint8)
    res = wB3.fit_and_commit_map_from_observations("W_prime_B3", X_full, Y_full, version=1, target_queries_spent=wB3.d)
    rec_ok = False
    if res["committed"]:
        rec_ok = oracle.evaluator_verify_recovered_map("W_prime", wB3.own_maps["W_prime_B3"]["M"])
    return {"committed": bool(res["committed"]), "deferred": not bool(res["committed"]), "w_prime_recovered": bool(rec_ok), "sel_addr": int(addr_to_use)}


def _run_all_hyperplanes_b3(
    wB3: GF2Participant,
    oracle: GF2WorldOracle,
    basis_id: str,
    from_admitted: bool,
    all_h: Sequence[np.ndarray],
) -> float:
    hits = 0
    for h in all_h:
        addr = wB3.select_address_outside_hyperplane(basis_id, h, from_admitted=from_admitted)
        if oracle.evaluator_check_hyperplane_escape("pi2_canonical", addr, h):
            hits += 1
    return hits / float(len(all_h))


def _execute_ipc_parity_slice(
    d: int,
    pi0: np.ndarray,
    pi2: np.ndarray,
    W: np.ndarray,
    W_prime: np.ndarray,
    ord0: np.ndarray,
    ord2: np.ndarray,
    h_pub: np.ndarray,
    S_basis: np.ndarray,
    Y_sup: np.ndarray,
) -> Dict[str, Any]:
    """Executes genuine cross-process A0 -> B1 -> A2 -> B3 over --ipc-worker stdio JSON-RPC."""
    oracle = GF2WorldOracle(d, pi0, pi2, W, W_prime)
    client = IpcWorkerClient()
    try:
        for pid in ("A0", "B1", "A2", "B3"):
            r = client.call({"op": "gf2_init", "participant_id": pid, "d": d})
            assert r["ok"], r
        q0_a, q0_v, q0_cnt = _gather_until_rank_d(oracle, "pi0", ord0, "A0_ipc")
        r_a0 = client.call({
            "op": "gf2_acquire_selector", "participant_id": "A0", "basis_id": "canon_A0",
            "addrs": q0_a, "vecs": [v.tolist() for v in q0_v], "total_cal_queries": q0_cnt,
            "encoding_mode": "canonical", "mapping_epoch": "pi0", "version": 1,
        })
        assert r_a0["result"]["committed"]
        exp_a0 = client.call({"op": "gf2_export_selector", "participant_id": "A0", "basis_id": "canon_A0"})
        adm_b1 = client.call({"op": "gf2_admit_selector", "participant_id": "B1", "payload_utf8": exp_a0["payload_utf8"], "expected_encoding": "canonical"})
        assert adm_b1["result"]["accepted"]

        b1_addrs = client.call({"op": "gf2_select_full_fit", "participant_id": "B1", "basis_id": "canon_A0", "from_admitted": True})["addrs"]
        X_B1 = np.column_stack([oracle.query_address("pi0", a, actor="B1_ipc") for a in b1_addrs]).astype(np.uint8)
        Y_B1 = np.column_stack([oracle.query_map_action("W", X_B1[:, i], actor="B1_ipc") for i in range(d)]).astype(np.uint8)
        r_b1 = client.call({
            "op": "gf2_fit_commit", "participant_id": "B1", "map_id": "W_B1",
            "X_obs": X_B1.tolist(), "Y_obs": Y_B1.tolist(), "version": 1, "target_queries_spent": d,
        })
        assert r_b1["result"]["committed"]
        exp_inv = client.call({"op": "gf2_export_inv", "participant_id": "B1", "map_id": "W_B1"})
        adm_a2 = client.call({"op": "gf2_admit_bridge", "participant_id": "A2", "payload_utf8": exp_inv["payload_utf8"], "expected_kind": "gf2_inverse_bridge_v1"})
        assert adm_a2["result"]["accepted"]

        q2_a, q2_z, q2_cnt = _gather_until_rank_d(oracle, "pi2_encoded_W", ord2, "A2_ipc")
        r_a2 = client.call({
            "op": "gf2_decode_commit_selector", "participant_id": "A2", "basis_id": "canon_A2",
            "addrs": q2_a, "Z_vecs": [v.tolist() for v in q2_z], "total_cal_queries": q2_cnt,
            "bridge_map_id": "W_B1", "mapping_epoch": "pi2", "version": 2,
        })
        assert r_a2["result"]["committed"]
        exp_a2 = client.call({"op": "gf2_export_selector", "participant_id": "A2", "basis_id": "canon_A2"})
        adm_b3 = client.call({"op": "gf2_admit_selector", "participant_id": "B3", "payload_utf8": exp_a2["payload_utf8"], "expected_encoding": "canonical_decoded"})
        assert adm_b3["result"]["accepted"]

        sel_addr = client.call({"op": "gf2_select_outside_h", "participant_id": "B3", "basis_id": "canon_A2", "h": h_pub.tolist(), "from_admitted": True})["addr"]
        x_b3 = oracle.query_address("pi2_canonical", int(sel_addr), actor="B3_ipc")
        y_b3 = oracle.query_map_action("W_prime", x_b3, actor="B3_ipc")
        X_f = np.column_stack([S_basis, x_b3]).astype(np.uint8)
        Y_f = np.column_stack([Y_sup, y_b3]).astype(np.uint8)
        r_b3 = client.call({
            "op": "gf2_fit_commit", "participant_id": "B3", "map_id": "W_prime_B3",
            "X_obs": X_f.tolist(), "Y_obs": Y_f.tolist(), "version": 1, "target_queries_spent": d,
        })
        snap_b3 = client.call({"op": "gf2_snapshot", "participant_id": "B3"})["snapshot"]
        M_rec = np.asarray(snap_b3["own_maps"]["W_prime_B3"]["M"], dtype=np.uint8)
        rec_ok = oracle.evaluator_verify_recovered_map("W_prime", M_rec)
        return {"ipc_calls": client.calls, "committed": bool(r_b3["result"]["committed"]), "w_prime_recovered": bool(rec_ok)}
    finally:
        client.close()


def run_phase_p0(
    root_dir: pathlib.Path,
    split: str,
    seeds: Sequence[int],
    n_per_seed: int = 40,
    n_ipc_verify_per_dim: int = 6,
    manifest_sha256: Optional[str] = None,
    monitor: Optional[ResourceLedgerMonitor] = None,
) -> Dict[str, Any]:
    """Executes Phase P0 (120 paired episodes/dim in EVAL = 3 seeds * 40; or DEV)."""
    t0_w, t0_c = time.perf_counter(), time.process_time()

    arms = [
        "F0_full_reciprocal",
        "F1_withheld_selector_A0",
        "F2_withheld_bridge_A2",
        "F3_stale_alignment",
        "F4_sham_retaining_accidental",
        "F5_malformed_incompatible",
        "F6_rank_only_no_canonical_prior",
        "F7_forward_only_alignment",
        "F8_ordinary_centralized",
        "F9_withheld_selector_B3_defer",
    ]
    arm_records: Dict[int, Dict[str, Dict[str, List[Any]]]] = {
        d: {
            a: {
                "b3_recovery": [],
                "escape_rate": [],
                "b1_success": [],
                "prior_preserved": [],
                "deferred": [],
                "wire_bytes": [],
                "cal_queries": [],
                "target_queries": [],
                "admissions_rejected": [],
            }
            for a in arms
        }
        for d in (3, 4)
    }
    drift_records: Dict[int, Dict[str, int]] = {
        d: {
            "episodes": 0,
            "pre_drift_canonical_100": 0,
            "rank_preserved_under_drift": 0,
            "canonical_invalid_under_drift": 0,
            "drift_detected_and_invalidated": 0,
            "reacquired_canonical_100": 0,
            "prior_map_intact": 0,
        }
        for d in (3, 4)
    }
    ipc_results: Dict[int, Dict[str, Any]] = {}
    raw_trace_rows: List[Dict[str, Any]] = []

    for d in (3, 4):
        N = (1 << d) - 1
        all_h = [int_to_vec_gf2(m, d) for m in range(1, 1 << d)]
        cell_id = f"P0_GF2_d{d}"
        if split == "EVAL":
            append_exposure_event(
                root_dir / "EXPOSURE-LEDGER.jsonl",
                split, "phase_p0", cell_id, len(seeds) * n_per_seed, seeds, manifest_sha256
            )
        if monitor:
            monitor.alloc_acquire(f"p0_d{d}", "ca04_p0", len(seeds) * n_per_seed * 4096)

        ipc_checked = 0
        ipc_passed = 0
        ipc_total_calls = 0

        for s_idx, seed in enumerate(seeds):
            for ep in range(n_per_seed):
                rng = make_pcg64(split, "phase_p0", seed, ep, f"d{d}")
                pi0 = _sample_perm(rng, d)
                pi2 = _sample_perm(rng, d)
                pi_sham = _sample_perm(rng, d)
                while np.array_equal(pi_sham, pi2):
                    pi_sham = _sample_perm(rng, d)
                pi_drifted = _sample_perm(rng, d)
                while np.array_equal(pi_drifted, pi2):
                    pi_drifted = _sample_perm(rng, d)

                ord0 = np.arange(N, dtype=np.int32)
                rng.shuffle(ord0)
                ord2 = np.arange(N, dtype=np.int32)
                rng.shuffle(ord2)
                ord_drift = np.arange(N, dtype=np.int32)
                rng.shuffle(ord_drift)

                W = sample_gl_gf2(rng, d)
                W_stale = sample_gl_gf2(rng, d)
                while np.array_equal(W_stale, W):
                    W_stale = sample_gl_gf2(rng, d)
                # Fresh unrestricted GL(d, 2) target W_prime generated cleanly per episode (Control #9)
                W_prime = sample_gl_gf2(rng, d)

                h_pub = int_to_vec_gf2(int(rng.integers(1, 1 << d)), d)
                S_basis, _ = gf2_span_complement_basis(h_pub)

                oracle = GF2WorldOracle(d, pi0, pi2, W, W_prime)
                Y_sup = np.column_stack([oracle.query_map_action("W_prime", S_basis[:, c], actor="shared_support") for c in range(d - 1)]).astype(np.uint8)

                # Run cross-process IPC parity check on designated slice
                if ipc_checked < n_ipc_verify_per_dim:
                    ipc_res = _execute_ipc_parity_slice(d, pi0, pi2, W, W_prime, ord0, ord2, h_pub, S_basis, Y_sup)
                    ipc_checked += 1
                    ipc_total_calls += int(ipc_res["ipc_calls"])
                    if ipc_res["w_prime_recovered"]:
                        ipc_passed += 1

                # --- F0: Full Genuine Independent Participant Chain (A0 -> B1 -> A2 -> B3) ---
                wA0 = GF2Participant("A0", d)
                wB1 = GF2Participant("B1", d)
                wA2 = GF2Participant("A2", d)
                wB3 = GF2Participant("B3", d)

                q0_a, q0_v, q0_cnt = _gather_until_rank_d(oracle, "pi0", ord0, "A0")
                wA0.acquire_selector("canon_A0", q0_a, q0_v, q0_cnt, "canonical", "pi0", version=1)
                bytes_A0 = wA0.export_selector_bytes("canon_A0")
                adm_b1 = wB1.admit_selector_bytes(bytes_A0, expected_encoding="canonical")

                b1_addrs = wB1.select_addrs_for_full_fit("canon_A0", from_admitted=True)
                assert adm_b1["accepted"] and b1_addrs is not None
                X_B1 = np.column_stack([oracle.query_address("pi0", a, actor="B1") for a in b1_addrs]).astype(np.uint8)
                Y_B1 = np.column_stack([oracle.query_map_action("W", X_B1[:, i], actor="B1") for i in range(d)]).astype(np.uint8)
                wB1.fit_and_commit_map_from_observations("W_B1", X_B1, Y_B1, version=1, target_queries_spent=d)
                b1_ok = oracle.evaluator_verify_recovered_map("W", wB1.own_maps["W_B1"]["M"])
                bytes_inv = wB1.export_inverse_bridge_bytes("W_B1")

                adm_a2_bridge = wA2.admit_bridge_bytes(bytes_inv, expected_kind="gf2_inverse_bridge_v1")
                q2_a, q2_z, q2_cnt = _gather_until_rank_d(oracle, "pi2_encoded_W", ord2, "A2")
                assert adm_a2_bridge["accepted"]
                wA2.decode_encoded_stream_and_commit_selector("canon_A2", q2_a, q2_z, q2_cnt, "W_B1", "pi2", version=2)
                bytes_A2 = wA2.export_selector_bytes("canon_A2")

                adm_b3 = wB3.admit_selector_bytes(bytes_A2, expected_encoding="canonical_decoded")
                assert adm_b3["accepted"]
                sel_f0 = wB3.select_address_outside_hyperplane("canon_A2", h_pub, from_admitted=True)
                b3_f0 = _run_b3_with_selected_addr(wB3, oracle, S_basis, Y_sup, sel_f0)
                esc_f0 = _run_all_hyperplanes_b3(wB3, oracle, "canon_A2", True, all_h)
                prior_f0 = oracle.evaluator_verify_recovered_map("W", wB1.own_maps["W_B1"]["M"])
                rec_f0 = {
                    "b3_recovery": int(b3_f0["w_prime_recovered"]),
                    "escape_rate": esc_f0,
                    "b1_success": int(b1_ok),
                    "prior_preserved": int(prior_f0),
                    "deferred": int(b3_f0["deferred"]),
                    "wire_bytes": len(bytes_A0) + len(bytes_inv) + len(bytes_A2),
                    "cal_queries": q0_cnt + q2_cnt,
                    "target_queries": d + d,
                    "admissions_rejected": 0,
                }
                for k, v in rec_f0.items():
                    arm_records[d]["F0_full_reciprocal"][k].append(v)

                # --- F1: Withheld selector A0 (B1 operates cold from uncalibrated ord0[:d], genuine propagation!) ---
                wB1_f1 = GF2Participant("B1_f1", d)
                wA2_f1 = GF2Participant("A2_f1", d)
                wB3_f1 = GF2Participant("B3_f1", d)
                cold_addrs = ord0[:d].tolist()
                X_cold = np.column_stack([oracle.query_address("pi0", a, actor="B1_f1") for a in cold_addrs]).astype(np.uint8)
                Y_cold = np.column_stack([oracle.query_map_action("W", X_cold[:, i], actor="B1_f1") for i in range(d)]).astype(np.uint8)
                res_b1_f1 = wB1_f1.fit_and_commit_map_from_observations("W_B1", X_cold, Y_cold, version=1, target_queries_spent=d)
                b1_ok_f1 = bool(res_b1_f1["committed"] and oracle.evaluator_verify_recovered_map("W", wB1_f1.own_maps["W_B1"]["M"]))
                wire_f1 = 0
                if res_b1_f1["committed"]:
                    binv_f1 = wB1_f1.export_inverse_bridge_bytes("W_B1")
                    wire_f1 += len(binv_f1)
                    wA2_f1.admit_bridge_bytes(binv_f1, "gf2_inverse_bridge_v1")
                    wA2_f1.decode_encoded_stream_and_commit_selector("canon_A2", q2_a, q2_z, q2_cnt, "W_B1", "pi2", version=2)
                    ba2_f1 = wA2_f1.export_selector_bytes("canon_A2")
                    wire_f1 += len(ba2_f1)
                    wB3_f1.admit_selector_bytes(ba2_f1, expected_encoding="canonical_decoded")
                    sel_f1 = wB3_f1.select_address_outside_hyperplane("canon_A2", h_pub, from_admitted=True)
                    b3_f1 = _run_b3_with_selected_addr(wB3_f1, oracle, S_basis, Y_sup, sel_f1)
                    esc_f1 = _run_all_hyperplanes_b3(wB3_f1, oracle, "canon_A2", True, all_h)
                else:
                    # B1 failed to acquire invertible W -> bridge absent -> B3 falls back cold on ord2[0]
                    b3_f1 = _run_b3_with_selected_addr(wB3_f1, oracle, S_basis, Y_sup, None, allow_cold_fallback_addr=int(ord2[0]))
                    esc_f1 = float(oracle.evaluator_check_hyperplane_escape("pi2_canonical", int(ord2[0]), all_h[0]))
                arm_records[d]["F1_withheld_selector_A0"]["b3_recovery"].append(int(b3_f1["w_prime_recovered"]))
                arm_records[d]["F1_withheld_selector_A0"]["escape_rate"].append(esc_f1)
                arm_records[d]["F1_withheld_selector_A0"]["b1_success"].append(int(b1_ok_f1))
                arm_records[d]["F1_withheld_selector_A0"]["prior_preserved"].append(int(b1_ok_f1))
                arm_records[d]["F1_withheld_selector_A0"]["deferred"].append(int(not res_b1_f1["committed"]))
                arm_records[d]["F1_withheld_selector_A0"]["wire_bytes"].append(wire_f1)
                arm_records[d]["F1_withheld_selector_A0"]["cal_queries"].append(q2_cnt if res_b1_f1["committed"] else 0)
                arm_records[d]["F1_withheld_selector_A0"]["target_queries"].append(d + d)
                arm_records[d]["F1_withheld_selector_A0"]["admissions_rejected"].append(0)

                # --- F2: Withheld bridge to A2 (A2 explicitly refuses/defers decoding) ---
                wA2_f2 = GF2Participant("A2_f2", d)
                wB3_f2 = GF2Participant("B3_f2", d)
                adm_miss = wA2_f2.admit_bridge_bytes(None, "gf2_inverse_bridge_v1")
                dec_f2 = wA2_f2.decode_encoded_stream_and_commit_selector("canon_A2", q2_a, q2_z, q2_cnt, "W_B1", "pi2", version=2)
                assert not adm_miss["accepted"] and not dec_f2["committed"]
                b3_f2 = _run_b3_with_selected_addr(wB3_f2, oracle, S_basis, Y_sup, None, allow_cold_fallback_addr=None)
                arm_records[d]["F2_withheld_bridge_A2"]["b3_recovery"].append(0)
                arm_records[d]["F2_withheld_bridge_A2"]["escape_rate"].append(0.0)
                arm_records[d]["F2_withheld_bridge_A2"]["b1_success"].append(int(b1_ok))
                arm_records[d]["F2_withheld_bridge_A2"]["prior_preserved"].append(int(b1_ok))
                arm_records[d]["F2_withheld_bridge_A2"]["deferred"].append(1)
                arm_records[d]["F2_withheld_bridge_A2"]["wire_bytes"].append(len(bytes_A0))
                arm_records[d]["F2_withheld_bridge_A2"]["cal_queries"].append(q0_cnt)
                arm_records[d]["F2_withheld_bridge_A2"]["target_queries"].append(d)
                arm_records[d]["F2_withheld_bridge_A2"]["admissions_rejected"].append(wA2_f2.costs["admissions_rejected"])

                # --- F3: Stale alignment (stale W_stale^-1 bridge exported to A2; retains real accidental hits) ---
                wB1_f3 = GF2Participant("B1_f3", d)
                wB1_f3.own_maps["W_B1"] = {"M": W_stale, "version": 0, "valid": True}
                bytes_inv_stale = wB1_f3.export_inverse_bridge_bytes("W_B1")
                wA2_f3 = GF2Participant("A2_f3", d)
                wB3_f3 = GF2Participant("B3_f3", d)
                wA2_f3.admit_bridge_bytes(bytes_inv_stale, "gf2_inverse_bridge_v1")
                wA2_f3.decode_encoded_stream_and_commit_selector("canon_A2", q2_a, q2_z, q2_cnt, "W_B1", "pi2", version=1)
                ba2_f3 = wA2_f3.export_selector_bytes("canon_A2")
                wB3_f3.admit_selector_bytes(ba2_f3, expected_encoding="canonical_decoded")
                sel_f3 = wB3_f3.select_address_outside_hyperplane("canon_A2", h_pub, from_admitted=True)
                b3_f3 = _run_b3_with_selected_addr(wB3_f3, oracle, S_basis, Y_sup, sel_f3, allow_cold_fallback_addr=int(ord2[0]))
                esc_f3 = _run_all_hyperplanes_b3(wB3_f3, oracle, "canon_A2", True, all_h)
                arm_records[d]["F3_stale_alignment"]["b3_recovery"].append(int(b3_f3["w_prime_recovered"]))
                arm_records[d]["F3_stale_alignment"]["escape_rate"].append(esc_f3)
                arm_records[d]["F3_stale_alignment"]["b1_success"].append(int(b1_ok))
                arm_records[d]["F3_stale_alignment"]["prior_preserved"].append(int(b1_ok))
                arm_records[d]["F3_stale_alignment"]["deferred"].append(int(b3_f3["deferred"]))
                arm_records[d]["F3_stale_alignment"]["wire_bytes"].append(len(bytes_inv_stale) + len(ba2_f3))
                arm_records[d]["F3_stale_alignment"]["cal_queries"].append(q0_cnt + q2_cnt)
                arm_records[d]["F3_stale_alignment"]["target_queries"].append(d + d)
                arm_records[d]["F3_stale_alignment"]["admissions_rejected"].append(0)

                # --- F4: Sham alignment retaining accidental hits (sham bridge W_sham^-1, genuinely unrelated, including any accidental hit!) ---
                W_sham = sample_gl_gf2(rng, d)
                while np.array_equal(W_sham, W):
                    W_sham = sample_gl_gf2(rng, d)
                wB1_f4 = GF2Participant("B1_f4", d)
                wB1_f4.own_maps["W_B1"] = {"M": W_sham, "version": 1, "valid": True}
                bytes_inv_sham = wB1_f4.export_inverse_bridge_bytes("W_B1")
                wA2_f4 = GF2Participant("A2_f4", d)
                wB3_f4 = GF2Participant("B3_f4", d)
                wA2_f4.admit_bridge_bytes(bytes_inv_sham, "gf2_inverse_bridge_v1")
                wA2_f4.decode_encoded_stream_and_commit_selector("canon_A2", q2_a, q2_z, q2_cnt, "W_B1", "pi2", version=2)
                ba2_f4 = wA2_f4.export_selector_bytes("canon_A2")
                wB3_f4.admit_selector_bytes(ba2_f4, expected_encoding="canonical_decoded")
                sel_f4 = wB3_f4.select_address_outside_hyperplane("canon_A2", h_pub, from_admitted=True)
                b3_f4 = _run_b3_with_selected_addr(wB3_f4, oracle, S_basis, Y_sup, sel_f4, allow_cold_fallback_addr=int(ord2[0]))
                esc_f4 = _run_all_hyperplanes_b3(wB3_f4, oracle, "canon_A2", True, all_h)
                arm_records[d]["F4_sham_retaining_accidental"]["b3_recovery"].append(int(b3_f4["w_prime_recovered"]))
                arm_records[d]["F4_sham_retaining_accidental"]["escape_rate"].append(esc_f4)
                arm_records[d]["F4_sham_retaining_accidental"]["b1_success"].append(int(b1_ok))
                arm_records[d]["F4_sham_retaining_accidental"]["prior_preserved"].append(int(b1_ok))
                arm_records[d]["F4_sham_retaining_accidental"]["deferred"].append(int(b3_f4["deferred"]))
                arm_records[d]["F4_sham_retaining_accidental"]["wire_bytes"].append(len(bytes_inv_sham) + len(ba2_f4))
                arm_records[d]["F4_sham_retaining_accidental"]["cal_queries"].append(q0_cnt + q2_cnt)
                arm_records[d]["F4_sham_retaining_accidental"]["target_queries"].append(d + d)
                arm_records[d]["F4_sham_retaining_accidental"]["admissions_rejected"].append(0)

                # --- F5: Malformed / Incompatible artifact (tampered checksum + wrong encoding mode rejected at admission!) ---
                wB3_f5 = GF2Participant("B3_f5", d)
                tampered_bytes = (bytes_A2[:-2] + b"XX") if len(bytes_A2) > 4 else b"bad"
                adm_tamp = wB3_f5.admit_selector_bytes(tampered_bytes, expected_encoding="canonical_decoded")
                # Also attempt admitting incompatible encoding_mode="rank_only_encoded" when expecting canonical
                wA2_enc = GF2Participant("A2_enc", d)
                wA2_enc.acquire_selector("raw_enc", q2_a, q2_z, q2_cnt, "rank_only_encoded", "pi2_encoded", version=2)
                adm_incomp = wB3_f5.admit_selector_bytes(wA2_enc.export_selector_bytes("raw_enc"), expected_encoding="canonical_decoded")
                assert (not adm_tamp["accepted"]) and (not adm_incomp["accepted"])
                b3_f5 = _run_b3_with_selected_addr(wB3_f5, oracle, S_basis, Y_sup, wB3_f5.select_address_outside_hyperplane("raw_enc", h_pub, True))
                arm_records[d]["F5_malformed_incompatible"]["b3_recovery"].append(int(b3_f5["w_prime_recovered"]))
                arm_records[d]["F5_malformed_incompatible"]["escape_rate"].append(0.0)
                arm_records[d]["F5_malformed_incompatible"]["b1_success"].append(int(b1_ok))
                arm_records[d]["F5_malformed_incompatible"]["prior_preserved"].append(int(b1_ok))
                arm_records[d]["F5_malformed_incompatible"]["deferred"].append(int(b3_f5["deferred"]))
                arm_records[d]["F5_malformed_incompatible"]["wire_bytes"].append(len(tampered_bytes))
                arm_records[d]["F5_malformed_incompatible"]["cal_queries"].append(q0_cnt + q2_cnt)
                arm_records[d]["F5_malformed_incompatible"]["target_queries"].append(0)
                arm_records[d]["F5_malformed_incompatible"]["admissions_rejected"].append(wB3_f5.costs["admissions_rejected"])

                # --- F6: Rank-only selection WITHOUT canonical prior knowledge (A2 queries d independent z vectors, exports raw rank basis without bridge) ---
                wA2_f6 = GF2Participant("A2_f6", d)
                wB3_f6 = GF2Participant("B3_f6", d)
                wA2_f6.acquire_selector("rank_only", q2_a, q2_z, q2_cnt, "rank_only_no_prior", "pi2_encoded", version=2)
                ba2_f6 = wA2_f6.export_selector_bytes("rank_only")
                adm_f6 = wB3_f6.admit_selector_bytes(ba2_f6, expected_encoding=None)
                assert adm_f6["accepted"]
                # B3 knows h_pub and uses the rank-only selector's basis blindly (interpreting stored encoded vecs as canonical -> mismatches true x!)
                sel_f6 = wB3_f6.select_address_outside_hyperplane("rank_only", h_pub, from_admitted=True)
                b3_f6 = _run_b3_with_selected_addr(wB3_f6, oracle, S_basis, Y_sup, sel_f6, allow_cold_fallback_addr=int(ord2[0]))
                esc_f6 = _run_all_hyperplanes_b3(wB3_f6, oracle, "rank_only", True, all_h)
                arm_records[d]["F6_rank_only_no_canonical_prior"]["b3_recovery"].append(int(b3_f6["w_prime_recovered"]))
                arm_records[d]["F6_rank_only_no_canonical_prior"]["escape_rate"].append(esc_f6)
                arm_records[d]["F6_rank_only_no_canonical_prior"]["b1_success"].append(int(b1_ok))
                arm_records[d]["F6_rank_only_no_canonical_prior"]["prior_preserved"].append(int(b1_ok))
                arm_records[d]["F6_rank_only_no_canonical_prior"]["deferred"].append(int(b3_f6["deferred"]))
                arm_records[d]["F6_rank_only_no_canonical_prior"]["wire_bytes"].append(len(ba2_f6))
                arm_records[d]["F6_rank_only_no_canonical_prior"]["cal_queries"].append(q2_cnt)
                arm_records[d]["F6_rank_only_no_canonical_prior"]["target_queries"].append(d)
                arm_records[d]["F6_rank_only_no_canonical_prior"]["admissions_rejected"].append(0)

                # --- F7: Independent forward-only alignment (exports W instead of W^-1; applies W @ z directly instead of solving W^-1 z!) ---
                bytes_fwd = wB1.export_forward_bridge_bytes("W_B1")
                wA2_f7 = GF2Participant("A2_f7", d)
                wB3_f7 = GF2Participant("B3_f7", d)
                wA2_f7.admit_bridge_bytes(bytes_fwd, expected_kind="gf2_forward_bridge_v1")
                wA2_f7.decode_encoded_stream_and_commit_selector("fwd_sel", q2_a, q2_z, q2_cnt, "W_B1", "pi2_fwd", version=2)
                ba2_f7 = wA2_f7.export_selector_bytes("fwd_sel")
                wB3_f7.admit_selector_bytes(ba2_f7, expected_encoding="canonical_decoded")
                sel_f7 = wB3_f7.select_address_outside_hyperplane("fwd_sel", h_pub, from_admitted=True)
                b3_f7 = _run_b3_with_selected_addr(wB3_f7, oracle, S_basis, Y_sup, sel_f7, allow_cold_fallback_addr=int(ord2[0]))
                esc_f7 = _run_all_hyperplanes_b3(wB3_f7, oracle, "fwd_sel", True, all_h)
                arm_records[d]["F7_forward_only_alignment"]["b3_recovery"].append(int(b3_f7["w_prime_recovered"]))
                arm_records[d]["F7_forward_only_alignment"]["escape_rate"].append(esc_f7)
                arm_records[d]["F7_forward_only_alignment"]["b1_success"].append(int(b1_ok))
                arm_records[d]["F7_forward_only_alignment"]["prior_preserved"].append(int(b1_ok))
                arm_records[d]["F7_forward_only_alignment"]["deferred"].append(int(b3_f7["deferred"]))
                arm_records[d]["F7_forward_only_alignment"]["wire_bytes"].append(len(bytes_fwd) + len(ba2_f7))
                arm_records[d]["F7_forward_only_alignment"]["cal_queries"].append(q0_cnt + q2_cnt)
                arm_records[d]["F7_forward_only_alignment"]["target_queries"].append(d + d)
                arm_records[d]["F7_forward_only_alignment"]["admissions_rejected"].append(0)

                # --- F8: Ordinary centralized computation (single central participant holds all lawful observations, 0 inter-agent wire) ---
                wCent = GF2Participant("Central", d)
                wCent.acquire_selector("canon_A0", q0_a, q0_v, q0_cnt, "canonical", "pi0", version=1)
                wCent.fit_and_commit_map_from_observations("W_cent", X_B1, Y_B1, version=1, target_queries_spent=d)
                # Central node computes inverse directly from its own W_cent and decodes q2_z
                M_cent_inv = gf2_inv(wCent.own_maps["W_cent"]["M"])
                decoded_cent = [((M_cent_inv @ z) & 1).astype(np.uint8) for z in q2_z]
                wCent.acquire_selector("canon_cent2", q2_a, decoded_cent, q2_cnt, "canonical_decoded", "pi2", version=2)
                sel_f8 = wCent.select_address_outside_hyperplane("canon_cent2", h_pub, from_admitted=False)
                b3_f8 = _run_b3_with_selected_addr(wCent, oracle, S_basis, Y_sup, sel_f8)
                esc_f8 = _run_all_hyperplanes_b3(wCent, oracle, "canon_cent2", False, all_h)
                arm_records[d]["F8_ordinary_centralized"]["b3_recovery"].append(int(b3_f8["w_prime_recovered"]))
                arm_records[d]["F8_ordinary_centralized"]["escape_rate"].append(esc_f8)
                arm_records[d]["F8_ordinary_centralized"]["b1_success"].append(1)
                arm_records[d]["F8_ordinary_centralized"]["prior_preserved"].append(int(oracle.evaluator_verify_recovered_map("W", wCent.own_maps["W_cent"]["M"])))
                arm_records[d]["F8_ordinary_centralized"]["deferred"].append(int(b3_f8["deferred"]))
                arm_records[d]["F8_ordinary_centralized"]["wire_bytes"].append(0)
                arm_records[d]["F8_ordinary_centralized"]["cal_queries"].append(q0_cnt + q2_cnt)
                arm_records[d]["F8_ordinary_centralized"]["target_queries"].append(d + d)
                arm_records[d]["F8_ordinary_centralized"]["admissions_rejected"].append(0)

                # --- F9: Withheld A2 selector strictly to B3 (B3 rejects / defers rather than falling back) ---
                wB3_f9 = GF2Participant("B3_f9", d)
                adm_f9 = wB3_f9.admit_selector_bytes(None, expected_encoding="canonical_decoded")
                b3_f9 = _run_b3_with_selected_addr(wB3_f9, oracle, S_basis, Y_sup, wB3_f9.select_address_outside_hyperplane("canon_A2", h_pub, True))
                assert (not adm_f9["accepted"]) and b3_f9["deferred"]
                arm_records[d]["F9_withheld_selector_B3_defer"]["b3_recovery"].append(0)
                arm_records[d]["F9_withheld_selector_B3_defer"]["escape_rate"].append(0.0)
                arm_records[d]["F9_withheld_selector_B3_defer"]["b1_success"].append(int(b1_ok))
                arm_records[d]["F9_withheld_selector_B3_defer"]["prior_preserved"].append(int(b1_ok))
                arm_records[d]["F9_withheld_selector_B3_defer"]["deferred"].append(1)
                arm_records[d]["F9_withheld_selector_B3_defer"]["wire_bytes"].append(len(bytes_A0) + len(bytes_inv))
                arm_records[d]["F9_withheld_selector_B3_defer"]["cal_queries"].append(q0_cnt + q2_cnt)
                arm_records[d]["F9_withheld_selector_B3_defer"]["target_queries"].append(d)
                arm_records[d]["F9_withheld_selector_B3_defer"]["admissions_rejected"].append(wB3_f9.costs["admissions_rejected"])

                # --- P0.3 Lifecycle Drift Test: Rank vs Canonical Validity + Drift Detection + Reacquisition ---
                drift_records[d]["episodes"] += 1
                if esc_f0 == 1.0:
                    drift_records[d]["pre_drift_canonical_100"] += 1
                # Shift public environment mapping to pi_drifted (represented as drifted pi2 oracle!)
                oracle_drift = GF2WorldOracle(d, pi0, pi_drifted, W, W_prime)
                kept_addrs_a2 = wA2.own_bases["canon_A2"]["addrs"]
                probes_drift = [(a, oracle_drift.query_address("pi2_canonical", a, actor="drift_probe")) for a in kept_addrs_a2]
                v_res = wA2.verify_and_handle_drift(probes_drift, "canon_A2", from_admitted=False)
                if v_res["rank_valid"]:
                    drift_records[d]["rank_preserved_under_drift"] += 1
                if not v_res["canonical_valid"]:
                    drift_records[d]["canonical_invalid_under_drift"] += 1
                if v_res["invalidated"]:
                    drift_records[d]["drift_detected_and_invalidated"] += 1
                # Reacquire canon_A2_v3 on drifted pi2_encoded_W
                qd_a, qd_z, qd_cnt = _gather_until_rank_d(oracle_drift, "pi2_encoded_W", ord_drift, "A2_reacq")
                wA2.decode_encoded_stream_and_commit_selector("canon_A2_reacq", qd_a, qd_z, qd_cnt, "W_B1", "pi_drifted", version=3)
                bytes_reacq = wA2.export_selector_bytes("canon_A2_reacq")
                wB3_reacq = GF2Participant("B3_reacq", d)
                wB3_reacq.admit_selector_bytes(bytes_reacq, expected_encoding="canonical_decoded")
                esc_reacq = _run_all_hyperplanes_b3(wB3_reacq, oracle_drift, "canon_A2_reacq", True, all_h)
                if esc_reacq == 1.0:
                    drift_records[d]["reacquired_canonical_100"] += 1
                if oracle.evaluator_verify_recovered_map("W", wB1.own_maps["W_B1"]["M"]):
                    drift_records[d]["prior_map_intact"] += 1

                raw_trace_rows.append({
                    "split": split, "d": d, "seed": int(seed), "ep": int(ep),
                    "f0_b3_recovery": rec_f0["b3_recovery"], "f0_escape": esc_f0,
                    "f4_sham_recovery": int(b3_f4["w_prime_recovered"]),
                    "f6_rank_only_recovery": int(b3_f6["w_prime_recovered"]),
                    "f7_fwd_only_recovery": int(b3_f7["w_prime_recovered"]),
                    "f8_centralized_recovery": int(b3_f8["w_prime_recovered"]),
                    "f5_rejected": int(wB3_f5.costs["admissions_rejected"] >= 2),
                    "f9_deferred": int(b3_f9["deferred"]),
                    "drift_detected": bool(v_res["invalidated"]),
                    "drift_rank_still_valid": bool(v_res["rank_valid"]),
                    "reacq_escape": esc_reacq,
                })

        ipc_results[d] = {
            "ipc_episodes": ipc_checked,
            "ipc_passed": ipc_passed,
            "ipc_total_calls": ipc_total_calls,
            "all_passed": bool(ipc_checked == n_ipc_verify_per_dim and ipc_passed == ipc_checked),
        }
        if monitor:
            monitor.alloc_release(f"p0_d{d}")

    summary_rows: List[Dict[str, Any]] = []
    for d in (3, 4):
        for arm in arms:
            recs = arm_records[d][arm]
            n = len(recs["b3_recovery"])
            k_rec = int(sum(recs["b3_recovery"]))
            ci = wilson_ci(k_rec, n)
            summary_rows.append({
                "d": d,
                "arm": arm,
                "n_episodes": n,
                "b3_recovery_count": k_rec,
                "b3_recovery_rate": k_rec / float(n),
                "b3_recovery_ci95": [ci[0], ci[1]],
                "mean_escape_rate": float(np.mean(recs["escape_rate"])),
                "b1_success_rate": float(np.mean(recs["b1_success"])),
                "prior_preserved_rate": float(np.mean(recs["prior_preserved"])),
                "deferral_rate": float(np.mean(recs["deferred"])),
                "mean_wire_bytes": float(np.mean(recs["wire_bytes"])),
                "mean_cal_queries": float(np.mean(recs["cal_queries"])),
                "mean_target_queries": float(np.mean(recs["target_queries"])),
                "mean_admissions_rejected": float(np.mean(recs["admissions_rejected"])),
            })

    # Gate G0 evaluation
    g0_checks = {
        "d3_f0_exact_100": all(x == 1 for x in arm_records[3]["F0_full_reciprocal"]["b3_recovery"]),
        "d4_f0_exact_100": all(x == 1 for x in arm_records[4]["F0_full_reciprocal"]["b3_recovery"]),
        "d3_f8_central_exact_100": all(x == 1 for x in arm_records[3]["F8_ordinary_centralized"]["b3_recovery"]),
        "d4_f8_central_exact_100": all(x == 1 for x in arm_records[4]["F8_ordinary_centralized"]["b3_recovery"]),
        "d3_f5_malformed_100_rejected": all(x == 0 and dfr == 1 for x, dfr in zip(arm_records[3]["F5_malformed_incompatible"]["b3_recovery"], arm_records[3]["F5_malformed_incompatible"]["deferred"])),
        "d4_f5_malformed_100_rejected": all(x == 0 and dfr == 1 for x, dfr in zip(arm_records[4]["F5_malformed_incompatible"]["b3_recovery"], arm_records[4]["F5_malformed_incompatible"]["deferred"])),
        "d3_f9_withheld_100_deferred": all(x == 0 and dfr == 1 for x, dfr in zip(arm_records[3]["F9_withheld_selector_B3_defer"]["b3_recovery"], arm_records[3]["F9_withheld_selector_B3_defer"]["deferred"])),
        "d4_f9_withheld_100_deferred": all(x == 0 and dfr == 1 for x, dfr in zip(arm_records[4]["F9_withheld_selector_B3_defer"]["b3_recovery"], arm_records[4]["F9_withheld_selector_B3_defer"]["deferred"])),
        "d3_f4_f6_below_f0": float(np.mean(arm_records[3]["F4_sham_retaining_accidental"]["b3_recovery"])) < 0.8 and float(np.mean(arm_records[3]["F6_rank_only_no_canonical_prior"]["b3_recovery"])) < 0.8,
        "d4_f4_f6_below_f0": float(np.mean(arm_records[4]["F4_sham_retaining_accidental"]["b3_recovery"])) < 0.8 and float(np.mean(arm_records[4]["F6_rank_only_no_canonical_prior"]["b3_recovery"])) < 0.8,
        "ipc_d3_all_passed": ipc_results[3]["all_passed"],
        "ipc_d4_all_passed": ipc_results[4]["all_passed"],
        "drift_d3_detected_and_reacquired_100": drift_records[3]["drift_detected_and_invalidated"] == drift_records[3]["episodes"] and drift_records[3]["reacquired_canonical_100"] == drift_records[3]["episodes"],
        "drift_d4_detected_and_reacquired_100": drift_records[4]["drift_detected_and_invalidated"] == drift_records[4]["episodes"] and drift_records[4]["reacquired_canonical_100"] == drift_records[4]["episodes"],
        "prior_maps_preserved_100": drift_records[3]["prior_map_intact"] == drift_records[3]["episodes"] and drift_records[4]["prior_map_intact"] == drift_records[4]["episodes"],
    }
    g0_pass = all(g0_checks.values())

    res = {
        "split": split,
        "seeds": list(seeds),
        "n_per_seed": int(n_per_seed),
        "n_episodes_per_dim": len(seeds) * n_per_seed,
        "summary_rows": summary_rows,
        "drift_lifecycle": drift_records,
        "ipc_cross_process_verification": ipc_results,
        "g0_checks": g0_checks,
        "g0_pass": bool(g0_pass),
        "elapsed_wall_s": round(time.perf_counter() - t0_w, 4),
        "elapsed_cpu_s": round(time.process_time() - t0_c, 4),
    }

    if split == "EVAL":
        write_json_checked(root_dir / "CA04_P0_RECIPROCAL_QUALIFICATION_V01.json", res)
        write_jsonl(root_dir / "raw_p0_episodes.jsonl", raw_trace_rows)
        md_lines = [
            "# CA-4 Phase P0 · CA-3 Reciprocal Operational Qualification (`sbp-15-ca04-learning-to-teach-v01`)",
            "",
            f"- **Split:** `{split}` | **Seeds:** `{list(seeds)}` | **Episodes per dim:** `{len(seeds) * n_per_seed}` (`d in {{3, 4}}`)",
            f"- **Gate G0 Disposition:** `{'PASS' if g0_pass else 'FAIL'}`",
            f"- **Cross-Process IPC Parity (`--ipc-worker`):** `d=3`: `{ipc_results[3]['ipc_passed']}/{ipc_results[3]['ipc_episodes']}` (`{ipc_results[3]['ipc_total_calls']}` RPC calls), `d=4`: `{ipc_results[4]['ipc_passed']}/{ipc_results[4]['ipc_episodes']}` (`{ipc_results[4]['ipc_total_calls']}` RPC calls)",
            "",
            "## 1. Independent Control Forks (`A0 -> B1 -> A2 -> B3`)",
            "",
            "| dim | arm | B3 rec rate (95% CI) | escape | B1 succ | defer | wire bytes | cal q |",
            "|---:|---|---:|---:|---:|---:|---:|---:|",
        ]
        for r in summary_rows:
            md_lines.append(
                f"| {r['d']} | `{r['arm']}` | {r['b3_recovery_rate']:.4f} [{r['b3_recovery_ci95'][0]:.4f}, {r['b3_recovery_ci95'][1]:.4f}] | {r['mean_escape_rate']:.4f} | {r['b1_success_rate']:.4f} | {r['deferral_rate']:.4f} | {r['mean_wire_bytes']:.1f} | {r['mean_cal_queries']:.2f} |"
            )
        md_lines.extend([
            "",
            "## 2. Lifecycle Verification: Rank Validity vs Canonical Validity & Drift Reacquisition",
            "",
            "| dim | episodes | pre-drift 100% | rank preserved under drift | canonical invalid under drift | detected & invalidated | reacquired 100% | prior W intact |",
            "|---:|---:|---:|---:|---:|---:|---:|---:|",
        ])
        for d in (3, 4):
            dr = drift_records[d]
            md_lines.append(
                f"| {d} | {dr['episodes']} | {dr['pre_drift_canonical_100']} | {dr['rank_preserved_under_drift']} | {dr['canonical_invalid_under_drift']} | {dr['drift_detected_and_invalidated']} | {dr['reacquired_canonical_100']} | {dr['prior_map_intact']} |"
            )
        md_lines.append("")
        md_lines.append("## 3. G0 Integrity Predicates")
        md_lines.append("")
        for k, v in g0_checks.items():
            md_lines.append(f"- `{k}`: `{v}`")
        write_text_checked(root_dir / "CA04_P0_CA3_RECIPROCAL_QUALIFICATION_V01.md", "\n".join(md_lines) + "\n")

    if monitor:
        monitor.record_stage(f"phase_p0_{split.lower()}", time.perf_counter() - t0_w, time.process_time() - t0_c, {"g0_pass": g0_pass})
    return res
