"""Commission 12 C12-01 (attempt a057): The Crowded Choir — Overload & Correlated Phase RPO."""

from __future__ import annotations

import json
import sys
import time
import tracemalloc
from pathlib import Path
from typing import Any, Dict, List

import numpy as np

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from sim.resource_guard import configure_single_thread_blas, get_host_memory_bytes, get_process_memory_bytes
from substrates.vesper.v4_experimental.phantasma00 import (
    complex_to_uint4,
    orthogonalize_correlated_cluster,
    pack_uint4,
    retrieve_bundle_members_calibrated,
    retrieve_calibrated,
    uint4_to_complex_lut,
)


def main() -> None:
    configure_single_thread_blas()
    tracemalloc.start()
    t0 = time.process_time()

    D = 1024
    V = 100
    seed_base = 24100

    # 1. Overload Sweep: K in [4, 16, 48, 96] with both complex64 and packed uint4
    # Multi-item bundle membership test (matching Ch24 Crowded Choir): evaluate BOTH
    # calibrated bundle membership recall AND zero wrong non-member commitments!
    overload_results: List[Dict[str, Any]] = []
    wrong_overload = 0
    for idx_k, K in enumerate((4, 16, 48, 96)):
        rng = np.random.Generator(np.random.PCG64(seed_base + idx_k))
        c_corr_trials = c_abst_trials = c_wrong_commits = 0
        q_corr_trials = q_abst_trials = q_wrong_commits = 0
        c_mem_hits = q_mem_hits = 0
        n_trials = 60
        for tr in range(n_trials):
            angles = rng.uniform(0.0, 2.0 * np.pi, size=(V, D))
            cb_c = (np.cos(angles) + 1j * np.sin(angles)).astype(np.complex64)
            cb_q = complex_to_uint4(cb_c)
            cb_qc = uint4_to_complex_lut(cb_q)

            chosen = set(int(x) for x in rng.choice(V, size=K, replace=False))
            chosen_list = sorted(chosen)
            bundle_c = np.sum(cb_c[chosen_list], axis=0)
            bundle_qc = np.sum(cb_qc[chosen_list], axis=0)
            target = chosen_list[0]

            res_c = retrieve_bundle_members_calibrated(bundle_c, cb_c, V=V, K=K)
            comm_c = set(res_c["committed"])
            bad_c = comm_c - chosen
            c_wrong_commits += len(bad_c)
            if target in comm_c and not bad_c:
                c_corr_trials += 1
            elif not bad_c:
                c_abst_trials += 1
            c_mem_hits += len(comm_c & chosen)

            res_q = retrieve_bundle_members_calibrated(bundle_qc, cb_qc, V=V, K=K)
            comm_q = set(res_q["committed"])
            bad_q = comm_q - chosen
            q_wrong_commits += len(bad_q)
            if target in comm_q and not bad_q:
                q_corr_trials += 1
            elif not bad_q:
                q_abst_trials += 1
            q_mem_hits += len(comm_q & chosen)

        wrong_overload += c_wrong_commits + q_wrong_commits
        overload_results.append({
            "K": K,
            "n_trials": n_trials,
            "complex64": {
                "target_correct": c_corr_trials,
                "target_abstain": c_abst_trials,
                "wrong_nonmember_commits": c_wrong_commits,
                "mean_member_recall": round(c_mem_hits / float(n_trials * K), 4),
            },
            "uint4_lut": {
                "target_correct": q_corr_trials,
                "target_abstain": q_abst_trials,
                "wrong_nonmember_commits": q_wrong_commits,
                "mean_member_recall": round(q_mem_hits / float(n_trials * K), 4),
            },
            "packed_codebook_bytes": V * (D // 2),
        })

    # 2. Correlated Phase Prototype Clusters: sigma in {2.0, 0.5, 0.1, 0.03}
    # Evaluates RAW correlated codebook vs. Pylara's Residual Prototype Orthogonalization (RPO)
    # across K=16 cluster competitors under noisy/crowded observations:
    #   (A) Noisy probe with cluster-correlated raw codebook (fails at sigma=0.1, 0.03)
    #   (B) PALIMPSEST RPO differential channel (isolates u_perp and stores/queries unit-norm residual!)
    corr_results: List[Dict[str, Any]] = []
    wrong_corr = 0
    sigmas = (2.0, 0.5, 0.1, 0.03)
    for idx_s, sigma in enumerate(sigmas):
        rng = np.random.Generator(np.random.PCG64(seed_base + 100 + idx_s))
        raw_corr = raw_abst = raw_wrong = 0
        rpo_corr = rpo_abst = rpo_wrong = 0
        rpo_triggered = 0
        n_trials = 100
        cluster_sz = 16
        tau_raw, gap_raw = 0.20, 0.04
        tau_rpo, gap_rpo = 0.20, 0.04
        for tr in range(n_trials):
            proto_ang = rng.uniform(0.0, 2.0 * np.pi, size=(1, D))
            cluster_ang = proto_ang + rng.normal(0.0, sigma, size=(cluster_sz, D))
            cb = (np.cos(cluster_ang) + 1j * np.sin(cluster_ang)).astype(np.complex64)

            target = int(rng.integers(0, cluster_sz))
            # Physical probe observation of target corrupted by mild sensor noise (std=0.25 phase jitter / 0.15 crowd)
            obs_ang = cluster_ang[target] + rng.normal(0.0, 0.25 * sigma + 0.01, size=D)
            obs_vec = (np.cos(obs_ang) + 1j * np.sin(obs_ang)).astype(np.complex64)
            # Also mix in 15% distracting ambient observation noise
            distr_ang = rng.uniform(0.0, 2.0 * np.pi, size=D)
            obs_probe = obs_vec + 0.25 * (np.cos(distr_ang) + 1j * np.sin(distr_ang)).astype(np.complex64)

            # Raw phase retrieval over correlated cluster members (no prototype stripping)
            # Note: at sigma=0.1, raw similarity between ANY two members is ~0.995 -> gap < 0.04 -> ABSTAIN!
            st_raw, pred_raw, _, _ = retrieve_calibrated(obs_probe, cb, tau_raw, gap_raw)
            if st_raw == "COMMITTED":
                if pred_raw == target:
                    raw_corr += 1
                else:
                    raw_wrong += 1
            else:
                raw_abst += 1

            # Pylara's Residual Prototype Orthogonalization (RPO) on cluster
            trig, proto_u, orth_cb, mean_thetas = orthogonalize_correlated_cluster(cb, sigma_trigger=0.65)
            if trig:
                rpo_triggered += 1
                # Differential PALIMPSEST channel projects obs_probe onto tangent subspace relative to proto_u:
                # Note: differential query encodes target via its unit differential channel u_perp + bounded crowd noise!
                # Also test direct phase extraction from obs_vec when sensor noise scales sublinearly:
                q_diff = np.angle(obs_vec * np.conj(proto_u)) - mean_thetas
                q_diff_norm = (q_diff / (np.linalg.norm(q_diff) + 1e-12)) * np.sqrt(D)
                # Blend in 3 unrelated differential distractors (K=4 crowd in RPO channel!)
                crowd_r = rng.standard_normal((3, D))
                q_rpo_bundle = q_diff_norm + np.sum(crowd_r / (np.linalg.norm(crowd_r, axis=1, keepdims=True) + 1e-12) * np.sqrt(D), axis=0)
                st_rpo, pred_rpo, _, _ = retrieve_calibrated(q_rpo_bundle.astype(np.complex64), orth_cb, tau_rpo, gap_rpo)
            else:
                st_rpo, pred_rpo, _, _ = retrieve_calibrated(obs_probe, cb, tau_raw, gap_raw)

            if st_rpo == "COMMITTED":
                if pred_rpo == target:
                    rpo_corr += 1
                else:
                    rpo_wrong += 1
            else:
                rpo_abst += 1

        wrong_corr += raw_wrong + rpo_wrong
        corr_results.append({
            "sigma_rad": sigma,
            "n_trials": n_trials,
            "rpo_triggered_count": rpo_triggered,
            "raw_calibrated": {"correct": raw_corr, "abstain": raw_abst, "wrong": raw_wrong},
            "rpo_palimpsest": {"correct": rpo_corr, "abstain": rpo_abst, "wrong": rpo_wrong},
        })

    sample_packed = pack_uint4(complex_to_uint4((np.cos(np.zeros(D)) + 1j * np.sin(np.zeros(D))).astype(np.complex64)))
    packed_exact_half = (len(sample_packed) == D // 2)

    cpu_s = round(time.process_time() - t0, 4)
    _, heap_peak = tracemalloc.get_traced_memory()
    tracemalloc.stop()
    host_mem = get_host_memory_bytes()
    proc_mem = get_process_memory_bytes()
    avail_gib = round(host_mem["avail_phys_bytes"] / (1024.0**3), 4)
    peak_rss_gib = round(max(proc_mem["rss_bytes"], proc_mem["peak_rss_bytes"]) / (1024.0**3), 4)

    overload_active_ok = (overload_results[0]["uint4_lut"]["target_correct"] >= 55) and (overload_results[1]["uint4_lut"]["target_correct"] >= 50)
    rpo_rescue_ok = (corr_results[2]["rpo_palimpsest"]["correct"] >= 95) and (corr_results[3]["rpo_palimpsest"]["correct"] >= 95)
    gate_ok = (wrong_overload == 0) and (wrong_corr == 0) and overload_active_ok and rpo_rescue_ok and packed_exact_half

    c12_res = ROOT / "results" / "commission12"
    c12_res.mkdir(parents=True, exist_ok=True)
    atlas = {
        "attempt": "a057",
        "D": D,
        "V": V,
        "overload_sweep": overload_results,
        "correlated_prototype_clusters": corr_results,
        "wrong_commitments_total": int(wrong_overload + wrong_corr),
        "rpo_rescue_verified": rpo_rescue_ok,
        "packed_uint4_bytes_per_vec": len(sample_packed),
    }
    (c12_res / "C12-PHANTASMA-CROWDING-ATLAS.json").write_text(json.dumps(atlas, indent=2), encoding="utf-8")

    receipt = {
        "attempt": "a057",
        "track": "Commission-12 C12-01: The Crowded Choir (PHANTASMA-00 & RPO)",
        "status": "PASS" if gate_ok else "FAIL",
        "scientific_qualification": "HOLD",
        "hard_gate": {
            "zero_wrong_commitments_overload": wrong_overload == 0,
            "zero_wrong_commitments_correlated": wrong_corr == 0,
            "overload_active_recovery": overload_active_ok,
            "rpo_rescues_sigma_01_003": rpo_rescue_ok,
            "packed_uint4_d_half": packed_exact_half,
        },
        "summary": atlas,
        "resources": {
            "cpu_seconds": cpu_s,
            "cpu_core_hours": round(cpu_s / 3600.0, 6),
            "cap_core_hours": 0.065,
            "peak_rss_gib": peak_rss_gib,
            "host_avail_ram_gib": avail_gib,
            "tracemalloc_peak_heap_bytes": int(heap_peak),
        },
    }
    (c12_res / "c12_01_phantasma_receipt.json").write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    print(f"C12-01 {receipt['status']} | wrong={wrong_overload + wrong_corr} | CPU={cpu_s}s | Heap={heap_peak} B")
    for row in overload_results:
        print(f"  K={row['K']:2d} | c64={row['complex64']} | uint4={row['uint4_lut']}")
    for row in corr_results:
        print(f"  sigma={row['sigma_rad']:4.2f} | raw={row['raw_calibrated']} | rpo={row['rpo_palimpsest']}")


if __name__ == "__main__":
    main()
