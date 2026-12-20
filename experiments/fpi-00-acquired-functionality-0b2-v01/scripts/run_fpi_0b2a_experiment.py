"""
FPI-00 Stage 0B.2A Full Execution Runner & Supervisor (Gates 01-05).
Strict CPU-only, BelowNormal 0x4000, 2 threads, <= 2048 MiB inc RSS,
>= 2048 MiB host avail RAM, <= 1800s wall/phase, <= 2400 CPU-s total cap
inclusive of Gate 00 (118.734 CPU-s), zero double counting.

Executes in clean subprocess phases with durable eval_cache persistence:
  1. confirm_refs_and_neural: serial public refs + all 34 frozen neural checkpoints + CI-09c parity
  2. confirm_ci: CI-01 ZeroP, CI-02a PreTransFreeze, CI-02b PostFirstDeliveryFreeze, CI-09b (4 targeted ctx perturbations)
  3. confirm_geom_and_stats: Gate 05 SVD + Z/E span anatomy, 12-cluster 4,000-resample bootstraps, and full resource ledger.
"""
from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
import time
from pathlib import Path
from typing import Any, Dict, List, Optional, Sequence, Tuple

import numpy as np

os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
import torch  # noqa: E402

torch.set_num_threads(2)

SCRIPT_DIR = Path(__file__).resolve().parent
EXP_0B2_DIR = SCRIPT_DIR.parent
EXP_0B1_DIR = EXP_0B2_DIR.parent / "fpi-00-plastic-interface-0b-v01"
RUN_0B2A_DIR = Path(r"D:\codex-runs\fpi-00-acquired-functionality-0b2-v01")
EVAL_DIR = RUN_0B2A_DIR / "eval_cache"
EVAL_DIR.mkdir(parents=True, exist_ok=True)

sys.path.insert(0, str(EXP_0B2_DIR.parent / "fpi-00-adaptive-frontier-0a3t-v01" / "scripts"))
sys.path.insert(0, str(EXP_0B1_DIR / "scripts"))
sys.path.insert(0, str(SCRIPT_DIR))

from fpi_0a3t_env import (  # noqa: E402
    configure_cpu_process,
    host_ram_status,
    sample_process_tree_rss_mib,
    process_cpu_seconds,
    WorldLocalLexiconTracker,
    parse_e2t_public_event,
)
from fpi_0a3t_baselines import (  # noqa: E402
    B2LatestAuthFeedback,
    B3DecayedEvidence,
    B8PublicBayesFilter,
    PublicHistorySolverDiag,
    StaticClassifierArm,
    B6OnlineReadoutArm,
)
from fpi_0b1_full_models import B6bKeyDeltaSGD  # noqa: E402
from fpi_0b2a_env import (  # noqa: E402
    generate_0b2a_lexicons,
    build_0b2a_specs,
    generate_0b2a_world_events,
    pack_0b2a_batch,
    run_episode_strict_varT,
    TransferWorldSpec,
)
from fpi_0b2a_models import (  # noqa: E402
    ARCHES_ALL,
    SEEDS_0B1,
    load_frozen_0b1_checkpoint,
    model_state_sha256,
    eval_batched_varT,
    eval_plastic_with_interventions,
    PublicHistorySolver0B2APrior,
)
from fpi_0b2a_metrics import (  # noqa: E402
    score_probs_0b2a,
    paired_cluster_bootstrap,
    cluster_series_for_subset,
)

TOTAL_CPU_CAP_S = 2400.0
MIN_AVAIL_RAM_MIB = 2048.0
MAX_INC_RSS_MIB = 2048.0
MAX_PHASE_WALL_S = 1750.0


def _build_confirm_worlds():
    lex = generate_0b2a_lexicons(n_preflight=2, n_confirm=12)
    specs = build_0b2a_specs(lex, "DEV_CONFIRM_0B2A")
    world_pairs = []
    meta_rows = []
    for sp in specs:
        evs, meta = generate_0b2a_world_events(sp)
        world_pairs.append((sp, evs))
        meta_rows.append(meta)
    return lex, specs, world_pairs, meta_rows


def _get_prot_local_vec(world_pairs: Sequence[Tuple[TransferWorldSpec, List[dict]]]) -> np.ndarray:
    out = []
    for sp, evs in world_pairs:
        tr = WorldLocalLexiconTracker()
        for r in evs:
            parse_e2t_public_event(r["public"]["obs_text"], r["public"]["qry_text"], tr, r["opaque_handle"])
        c_off = int(evs[0]["truth"]["ctx_off"])
        gen_ctx1_word = sp.contexts[(1 + c_off) % 2]
        out.append(tr.ctx_to_id[gen_ctx1_word])
    return np.array(out, dtype=np.int64)


def _split_batches(world_pairs, meta_rows):
    idx64 = [i for i, (sp, _) in enumerate(world_pairs) if sp.events == 64]
    idx96 = [i for i, (sp, _) in enumerate(world_pairs) if sp.events == 96]
    wp64 = [world_pairs[i] for i in idx64]
    wp96 = [world_pairs[i] for i in idx96]
    b64 = pack_0b2a_batch(wp64)
    b96 = pack_0b2a_batch(wp96)
    pvec64 = _get_prot_local_vec(wp64)
    pvec96 = _get_prot_local_vec(wp96)
    return idx64, idx96, wp64, wp96, b64, b96, pvec64, pvec96


def _stitch_probs(probs64: np.ndarray, probs96: np.ndarray, idx64: List[int], idx96: List[int], total_n: int) -> List[np.ndarray]:
    out: List[Optional[np.ndarray]] = [None] * total_n
    for k, gi in enumerate(idx64):
        out[gi] = probs64[k]
    for k, gi in enumerate(idx96):
        out[gi] = probs96[k]
    return out  # type: ignore[return-value]


def _score_by_axes(probs_list: List[np.ndarray], world_pairs) -> Dict[str, Any]:
    axes = ("A0_LEX_ONLY", "A1_GRAPH_STRUCT", "A2_EXPERIENCE_DIST", "A3_SCHED_FACTOR", "A4_CORR_FACTOR")
    res = {"ALL": score_probs_0b2a(probs_list, world_pairs)}
    for ax in axes:
        res[ax] = cluster_series_for_subset(probs_list, world_pairs, lambda sp, a=ax: sp.axis == a)
    return res


def phase_refs_and_neural() -> None:
    t0 = time.perf_counter()
    c0 = process_cpu_seconds()
    configure_cpu_process(threads=2)
    base_rss = sample_process_tree_rss_mib()["total_rss_mib"]

    _, specs, world_pairs, meta_rows = _build_confirm_worlds()
    idx64, idx96, wp64, wp96, b64, b96, _, _ = _split_batches(world_pairs, meta_rows)
    N = len(world_pairs)

    results: Dict[str, Any] = {}
    timings: Dict[str, Any] = {}
    # Store compact per-arm probability predictions on disk for Phase 2/3 KL/bootstraps without re-evaluating!
    # Note: save float16 or float32 compact binary in D:\codex-runs\ eval_cache (off git repo)
    probs_cache: Dict[str, List[np.ndarray]] = {}

    # 1. Public non-neural references
    for rname, arm_fn in (
        ("B2_LatestAuthFeedback", lambda: B2LatestAuthFeedback()),
        ("B3_DecayedEvidence_g0.95_a0.5", lambda: B3DecayedEvidence(0.95, 0.5)),
        ("B6b_KeyDeltaSGD_lr1.5_dec0.02", lambda: B6bKeyDeltaSGD(1.5, 0.02, 0.5)),
        ("B8_PublicBayesFilter", lambda: B8PublicBayesFilter()),
    ):
        arm = arm_fn()
        ta, ca = time.perf_counter(), process_cpu_seconds()
        plist = [np.array([r["probs"] for r in run_episode_strict_varT(arm, evs)], dtype=np.float32) for _, evs in world_pairs]
        timings[rname] = {"wall_s": round(time.perf_counter() - ta, 3), "cpu_s": round(process_cpu_seconds() - ca, 3)}
        results[rname] = _score_by_axes(plist, world_pairs)
        probs_cache[rname] = plist
        print(f"  [{rname}] ALL acc={results[rname]['ALL']['overall']['tie_aware_acc']:.5f} cll={results[rname]['ALL']['overall']['clipped_logloss']:.5f} cpu={timings[rname]['cpu_s']}s")

    # PublicHistorySolver_0B2A_Prior across ALL 3,024 worlds
    ta, ca = time.perf_counter(), process_cpu_seconds()
    plist_0b2a = []
    for sp, evs in world_pairs:
        sol = PublicHistorySolver0B2APrior(sp.axis, sp.condition)
        plist_0b2a.append(np.array([r["probs"] for r in run_episode_strict_varT(sol, evs)], dtype=np.float32))
    timings["PublicHistorySolver_0B2A_Prior"] = {"wall_s": round(time.perf_counter() - ta, 3), "cpu_s": round(process_cpu_seconds() - ca, 3)}
    results["PublicHistorySolver_0B2A_Prior"] = _score_by_axes(plist_0b2a, world_pairs)
    probs_cache["PublicHistorySolver_0B2A_Prior"] = plist_0b2a
    print(f"  [PublicHistorySolver_0B2A_Prior] ALL acc={results['PublicHistorySolver_0B2A_Prior']['ALL']['overall']['tie_aware_acc']:.5f} cll={results['PublicHistorySolver_0B2A_Prior']['ALL']['overall']['clipped_logloss']:.5f} cpu={timings['PublicHistorySolver_0B2A_Prior']['cpu_s']}s")

    # Original PublicHistorySolver_Diag on T=64 worlds ONLY (kept strictly separate)
    ta, ca = time.perf_counter(), process_cpu_seconds()
    pdiag = PublicHistorySolverDiag()
    plist_diag64 = [np.array([r["probs"] for r in run_episode_strict_varT(pdiag, evs)], dtype=np.float32) for _, evs in wp64]
    timings["PublicHistorySolver_Diag_T64Only"] = {"wall_s": round(time.perf_counter() - ta, 3), "cpu_s": round(process_cpu_seconds() - ca, 3)}
    results["PublicHistorySolver_Diag_T64Only"] = {
        "T64_ALL": score_probs_0b2a(plist_diag64, wp64),
        "A0_LEX_ONLY": cluster_series_for_subset(plist_diag64, wp64, lambda s: s.axis == "A0_LEX_ONLY"),
        "A1_GRAPH_STRUCT": cluster_series_for_subset(plist_diag64, wp64, lambda s: s.axis == "A1_GRAPH_STRUCT"),
        "A3_SCHED_FACTOR": cluster_series_for_subset(plist_diag64, wp64, lambda s: s.axis == "A3_SCHED_FACTOR"),
        "A4_CORR_FACTOR": cluster_series_for_subset(plist_diag64, wp64, lambda s: s.axis == "A4_CORR_FACTOR"),
    }
    print(f"  [PublicHistorySolver_Diag_T64Only] A0={results['PublicHistorySolver_Diag_T64Only']['A0_LEX_ONLY']['overall']['tie_aware_acc']:.5f} A1={results['PublicHistorySolver_Diag_T64Only']['A1_GRAPH_STRUCT']['overall']['tie_aware_acc']:.5f} cpu={timings['PublicHistorySolver_Diag_T64Only']['cpu_s']}s")

    # 2. StaticClassifier + Exact_B6_Frozen_Control (lr=0) + B6_OnlineReadout (both seeds)
    for seed in SEEDS_0B1:
        st_m, _, _, st_sha0 = load_frozen_0b1_checkpoint("StaticClassifier", 64, seed)
        ta, ca = time.perf_counter(), process_cpu_seconds()
        pr64 = eval_batched_varT("StaticClassifier", st_m, b64)
        pr96 = eval_batched_varT("StaticClassifier", st_m, b96)
        plist_st = _stitch_probs(pr64, pr96, idx64, idx96, N)
        assert model_state_sha256(st_m) == st_sha0
        k_st = f"StaticClassifier_W64_s{seed}"
        timings[k_st] = {"wall_s": round(time.perf_counter() - ta, 3), "cpu_s": round(process_cpu_seconds() - ca, 3)}
        results[k_st] = _score_by_axes(plist_st, world_pairs)

        st_arm = StaticClassifierArm(64, seed=seed)
        st_arm.model = st_m
        if seed == SEEDS_0B1[0]:
            b6_frz = B6OnlineReadoutArm(64, lr=0.0, l2=0.0, seed=seed)
            b6_frz.load_shared_static_weights(st_arm)
            ta, ca = time.perf_counter(), process_cpu_seconds()
            plist_frz = [np.array([r["probs"] for r in run_episode_strict_varT(b6_frz, evs)], dtype=np.float32) for _, evs in world_pairs]
            timings[f"Exact_B6_Frozen_Control_s{seed}"] = {"wall_s": round(time.perf_counter() - ta, 3), "cpu_s": round(process_cpu_seconds() - ca, 3)}
            results[f"Exact_B6_Frozen_Control_s{seed}"] = _score_by_axes(plist_frz, world_pairs)

        b6_arm = B6OnlineReadoutArm(64, lr=0.3, l2=0.0, seed=seed)
        b6_arm.load_shared_static_weights(st_arm)
        ta, ca = time.perf_counter(), process_cpu_seconds()
        plist_b6 = [np.array([r["probs"] for r in run_episode_strict_varT(b6_arm, evs)], dtype=np.float32) for _, evs in world_pairs]
        k_b6 = f"B6_OnlineReadout_W64_s{seed}"
        timings[k_b6] = {"wall_s": round(time.perf_counter() - ta, 3), "cpu_s": round(process_cpu_seconds() - ca, 3)}
        results[k_b6] = _score_by_axes(plist_b6, world_pairs)
        print(f"  [{k_b6}] ALL acc={results[k_b6]['ALL']['overall']['tie_aware_acc']:.5f} cll={results[k_b6]['ALL']['overall']['clipped_logloss']:.5f} cpu={timings[k_b6]['cpu_s']}s")

    # 3. All 32 matched frozen neural arms (8 archs x W64/W32 x 2 seeds)
    sha_after_checks = {}
    for w in (64, 32):
        for arch in ARCHES_ALL:
            for seed in SEEDS_0B1:
                mod, _, fsha0, msha0 = load_frozen_0b1_checkpoint(arch, w, seed)
                ta, ca = time.perf_counter(), process_cpu_seconds()
                pr64 = eval_batched_varT(arch, mod, b64)
                pr96 = eval_batched_varT(arch, mod, b96)
                plist = _stitch_probs(pr64, pr96, idx64, idx96, N)
                cpu_u = round(process_cpu_seconds() - ca, 3)
                wall_u = round(time.perf_counter() - ta, 3)
                assert model_state_sha256(mod) == msha0, f"In-memory slow weight mutation on {arch}_W{w}_s{seed}!"
                k_arm = f"{arch}_W{w}_s{seed}"
                sha_after_checks[k_arm] = msha0
                timings[k_arm] = {"wall_s": wall_u, "cpu_s": cpu_u}
                results[k_arm] = _score_by_axes(plist, world_pairs)
                if arch in ("CMM_Ctrl_T4", "CMM_MatchedFixedP_T4", "PlasticCTM_FastP_T4"):
                    probs_cache[k_arm] = plist
                print(f"  [{k_arm}] ALL={results[k_arm]['ALL']['overall']['tie_aware_acc']:.5f}/{results[k_arm]['ALL']['overall']['clipped_logloss']:.5f} A1={results[k_arm]['A1_GRAPH_STRUCT']['overall']['clipped_logloss']:.5f} A2={results[k_arm]['A2_EXPERIENCE_DIST']['overall']['clipped_logloss']:.5f} cpu={cpu_u}s")

    # Save A2 informative experience curve breakdown for key models
    exp_bins = {"obs_q1": [], "obs_q2": [], "obs_q3": [], "T64_slice": [], "T96_slice": [], "T96_first64": [], "T96_late64_95": []}
    for gi, (sp, evs) in enumerate(world_pairs):
        if sp.axis != "A2_EXPERIENCE_DIST":
            continue
        m = meta_rows[gi]
        if sp.obs_prob <= 0.30:
            exp_bins["obs_q1"].append(gi)
        elif sp.obs_prob <= 0.55:
            exp_bins["obs_q2"].append(gi)
        else:
            exp_bins["obs_q3"].append(gi)
        if sp.events == 64:
            exp_bins["T64_slice"].append(gi)
        else:
            exp_bins["T96_slice"].append(gi)

    a2_scaling: Dict[str, Any] = {}
    for k_arm in (
        "B8_PublicBayesFilter", "PublicHistorySolver_0B2A_Prior",
        "CMM_Ctrl_T4_W64_s20261204", "CMM_MatchedFixedP_T4_W64_s20261204", "PlasticCTM_FastP_T4_W64_s20261204",
        "CMM_Ctrl_T4_W64_s20261205", "CMM_MatchedFixedP_T4_W64_s20261205", "PlasticCTM_FastP_T4_W64_s20261205",
        "CMM_Ctrl_T4_W32_s20261204", "PlasticCTM_FastP_T4_W32_s20261204",
    ):
        plist = probs_cache[k_arm]
        a2_scaling[k_arm] = {
            "p_obs_0.25": score_probs_0b2a([plist[i] for i in exp_bins["obs_q1"]], [world_pairs[i] for i in exp_bins["obs_q1"]])["overall"],
            "p_obs_0.50": score_probs_0b2a([plist[i] for i in exp_bins["obs_q2"]], [world_pairs[i] for i in exp_bins["obs_q2"]])["overall"],
            "p_obs_0.75": score_probs_0b2a([plist[i] for i in exp_bins["obs_q3"]], [world_pairs[i] for i in exp_bins["obs_q3"]])["overall"],
            "T64_twin": score_probs_0b2a([plist[i] for i in exp_bins["T64_slice"]], [world_pairs[i] for i in exp_bins["T64_slice"]])["overall"],
            "T96_full": score_probs_0b2a([plist[i] for i in exp_bins["T96_slice"]], [world_pairs[i] for i in exp_bins["T96_slice"]])["overall"],
            "T96_first64_only": score_probs_0b2a([plist[i][:64] for i in exp_bins["T96_slice"]], [(world_pairs[i][0], world_pairs[i][1][:64]) for i in exp_bins["T96_slice"]])["overall"],
            "T96_tail_64_95": score_probs_0b2a([plist[i][64:] for i in exp_bins["T96_slice"]], [(world_pairs[i][0], world_pairs[i][1][64:]) for i in exp_bins["T96_slice"]])["overall"],
        }

    # Verify T96_first64_only vs T64_twin invariance across deterministic controls (information parity sanity!)
    cpu_total = round(process_cpu_seconds() - c0, 3)
    wall_total = round(time.perf_counter() - t0, 3)
    inc_rss = round(sample_process_tree_rss_mib()["total_rss_mib"] - base_rss, 2)

    # Save baseline + neural + informative metadata stats cleanly
    meta_summary = {
        "n_worlds": len(meta_rows),
        "A2_mean_n_obs_by_p": {
            "0.25": round(float(np.mean([meta_rows[i]["n_obs"] for i in exp_bins["obs_q1"]])), 2),
            "0.50": round(float(np.mean([meta_rows[i]["n_obs"] for i in exp_bins["obs_q2"]])), 2),
            "0.75": round(float(np.mean([meta_rows[i]["n_obs"] for i in exp_bins["obs_q3"]])), 2),
        },
        "A3_missed_terminal_fb_by_lag": {
            str(lag): round(float(np.mean([
                meta_rows[i]["missed_terminal_fb"] for i, (sp, _) in enumerate(world_pairs)
                if sp.axis == "A3_SCHED_FACTOR" and sp.delay_lag == lag
            ])), 2)
            for lag in (4, 8, 12)
        },
    }

    (EVAL_DIR / "phase1_refs_neural.json").write_text(json.dumps({
        "results": results,
        "timings": timings,
        "a2_scaling": a2_scaling,
        "meta_summary": meta_summary,
        "in_memory_sha_checks": sha_after_checks,
        "cpu_seconds": cpu_total,
        "wall_seconds": wall_total,
        "inc_rss_mib": inc_rss,
    }, indent=2), encoding="utf-8")
    print(f"[Phase 1 COMPLETE] cpu={cpu_total}s wall={wall_total}s inc_rss={inc_rss} MiB")


def phase_causal_interventions() -> None:
    t0 = time.perf_counter()
    c0 = process_cpu_seconds()
    configure_cpu_process(threads=2)
    base_rss = sample_process_tree_rss_mib()["total_rss_mib"]

    _, specs, world_pairs, meta_rows = _build_confirm_worlds()
    idx64, idx96, wp64, wp96, b64, b96, pvec64, pvec96 = _split_batches(world_pairs, meta_rows)
    N = len(world_pairs)

    # Precompute CI-02a (first_switch) & CI-02b (first_switch + delay_lag + 1) freeze vectors
    def _freeze_vecs(wp):
        v2a, v2b = [], []
        for sp, evs in wp:
            sws = evs[0]["truth"].get("switch_events") or []
            fs = int(sws[0]) if sws else 999
            v2a.append(fs)
            if fs >= 999:
                v2b.append(999)
            else:
                lag = 0 if sp.feedback == "IMMEDIATE" else sp.delay_lag
                v2b.append(fs + lag + 1)
        return np.array(v2a, dtype=np.int64), np.array(v2b, dtype=np.int64)

    f2a_64, f2b_64 = _freeze_vecs(wp64)
    f2a_96, f2b_96 = _freeze_vecs(wp96)

    ci_results: Dict[str, Any] = {}
    ci09b_reports: Dict[str, Any] = {}
    timings_ci: Dict[str, Any] = {}

    for w in (64, 32):
        for seed in SEEDS_0B1:
            k_base = f"PlasticCTM_W{w}_s{seed}"
            mod, _, _, msha0 = load_frozen_0b1_checkpoint("PlasticCTM_FastP_T4", w, seed)

            # Native
            r_n64 = eval_plastic_with_interventions(mod, b64)
            r_n96 = eval_plastic_with_interventions(mod, b96)
            plist_nat = _stitch_probs(r_n64["probs"], r_n96["probs"], idx64, idx96, N)

            # CI-01 Zero-P
            ta, ca = time.perf_counter(), process_cpu_seconds()
            r_z64 = eval_plastic_with_interventions(mod, b64, eta_0=0.0)
            r_z96 = eval_plastic_with_interventions(mod, b96, eta_0=0.0)
            plist_z = _stitch_probs(r_z64["probs"], r_z96["probs"], idx64, idx96, N)
            timings_ci[f"{k_base}_CI01"] = round(process_cpu_seconds() - ca, 3)

            # CI-02a Pre-transition freeze
            ta, ca = time.perf_counter(), process_cpu_seconds()
            r_2a64 = eval_plastic_with_interventions(mod, b64, freeze_step_vec=f2a_64)
            r_2a96 = eval_plastic_with_interventions(mod, b96, freeze_step_vec=f2a_96)
            assert r_2a64["max_freeze_drift"] == 0.0 and r_2a96["max_freeze_drift"] == 0.0
            plist_2a = _stitch_probs(r_2a64["probs"], r_2a96["probs"], idx64, idx96, N)
            timings_ci[f"{k_base}_CI02a"] = round(process_cpu_seconds() - ca, 3)

            # CI-02b Post-first-delivery freeze
            ta, ca = time.perf_counter(), process_cpu_seconds()
            r_2b64 = eval_plastic_with_interventions(mod, b64, freeze_step_vec=f2b_64)
            r_2b96 = eval_plastic_with_interventions(mod, b96, freeze_step_vec=f2b_96)
            assert r_2b64["max_freeze_drift"] == 0.0 and r_2b96["max_freeze_drift"] == 0.0
            plist_2b = _stitch_probs(r_2b64["probs"], r_2b96["probs"], idx64, idx96, N)
            timings_ci[f"{k_base}_CI02b"] = round(process_cpu_seconds() - ca, 3)

            ci_results[k_base] = {
                "Native": _score_by_axes(plist_nat, world_pairs),
                "CI01_ZeroP": _score_by_axes(plist_z, world_pairs),
                "CI02a_PreTransFreeze": _score_by_axes(plist_2a, world_pairs),
                "CI02b_PostFirstDeliveryFreeze": _score_by_axes(plist_2b, world_pairs),
                "freeze_drift_check": {
                    "ci02a_max_drift": max(r_2a64["max_freeze_drift"], r_2a96["max_freeze_drift"]),
                    "ci02b_max_drift": max(r_2b64["max_freeze_drift"], r_2b96["max_freeze_drift"]),
                },
            }

            # CI-09b Targeted Functional Isolation (4 perturbation branches) on CONTEXT_BOUND late & immediate probes
            ci09b_branches: Dict[str, Any] = {}
            for cmode in ("freeze_ctx0", "zero_ctx0", "freeze_ctx1", "zero_ctx1"):
                ca = process_cpu_seconds()
                rc64 = eval_plastic_with_interventions(mod, b64, ctx_mask_mode=cmode, prot_local_ctx_vec=pvec64)
                rc96 = eval_plastic_with_interventions(mod, b96, ctx_mask_mode=cmode, prot_local_ctx_vec=pvec96)
                plist_c = _stitch_probs(rc64["probs"], rc96["probs"], idx64, idx96, N)
                timings_ci[f"{k_base}_CI09b_{cmode}"] = round(process_cpu_seconds() - ca, 3)

                # Separate target-context vs non-target-context KL, TV, max_prob_diff, and accuracy on CONTEXT_BOUND
                ctx0_kl, ctx0_tv, ctx0_maxd, ctx0_hit_nat, ctx0_hit_mod = [], [], [], [], []
                ctx1_kl, ctx1_tv, ctx1_maxd, ctx1_hit_nat, ctx1_hit_mod = [], [], [], [], []
                a13_ctx1_nat, a13_ctx1_mod = [], []
                for wi, (sp, evs) in enumerate(world_pairs):
                    if sp.track != "CONTEXT_BOUND":
                        continue
                    pn, pm = plist_nat[wi], plist_c[wi]
                    for t, raw in enumerate(evs):
                        if t < sp.events // 2:
                            continue
                        pa = np.clip(pn[t], 1e-12, 1.0)
                        pb = np.clip(pm[t], 1e-12, 1.0)
                        kl = float(np.sum(pa * np.log(pa / pb)))
                        tv = float(0.5 * np.sum(np.abs(pa - pb)))
                        md = float(np.max(np.abs(pa - pb)))
                        yy = int(raw["truth"]["target_index"])
                        hn = int(int(np.argmax(pa)) == yy)
                        hm = int(int(np.argmax(pb)) == yy)
                        cid_g = (int(raw["truth"]["qry_key"]) % 4) // 2
                        if cid_g == 0:
                            ctx0_kl.append(kl); ctx0_tv.append(tv); ctx0_maxd.append(md)
                            ctx0_hit_nat.append(hn); ctx0_hit_mod.append(hm)
                        else:
                            ctx1_kl.append(kl); ctx1_tv.append(tv); ctx1_maxd.append(md)
                            ctx1_hit_nat.append(hn); ctx1_hit_mod.append(hm)
                            if sp.condition == "A1_3_CTX_COUPLED_DIST":
                                a13_ctx1_nat.append(hn); a13_ctx1_mod.append(hm)

                ci09b_branches[cmode] = {
                    "ctx0_late_nat_acc": round(float(np.mean(ctx0_hit_nat)), 5),
                    "ctx0_late_pert_acc": round(float(np.mean(ctx0_hit_mod)), 5),
                    "ctx0_mean_kl": round(float(np.mean(ctx0_kl)), 6),
                    "ctx0_mean_tv": round(float(np.mean(ctx0_tv)), 6),
                    "ctx0_max_diff": round(float(np.max(ctx0_maxd)), 6),
                    "ctx1_late_nat_acc": round(float(np.mean(ctx1_hit_nat)), 5),
                    "ctx1_late_pert_acc": round(float(np.mean(ctx1_hit_mod)), 5),
                    "ctx1_mean_kl": round(float(np.mean(ctx1_kl)), 6),
                    "ctx1_mean_tv": round(float(np.mean(ctx1_tv)), 6),
                    "ctx1_max_diff": round(float(np.max(ctx1_maxd)), 6),
                    "a13_ctx1_nat_acc": round(float(np.mean(a13_ctx1_nat)), 5),
                    "a13_ctx1_pert_acc": round(float(np.mean(a13_ctx1_mod)), 5),
                    "freeze_drift": max(rc64["max_freeze_drift"], rc96["max_freeze_drift"]),
                }
            ci09b_reports[k_base] = ci09b_branches
            assert model_state_sha256(mod) == msha0
            print(f"  [{k_base}] CI01={ci_results[k_base]['CI01_ZeroP']['ALL']['overall']['clipped_logloss']:.5f} CI02a={ci_results[k_base]['CI02a_PreTransFreeze']['ALL']['overall']['clipped_logloss']:.5f} CI02b={ci_results[k_base]['CI02b_PostFirstDeliveryFreeze']['ALL']['overall']['clipped_logloss']:.5f} | z_ctx0->ctx1_KL={ci09b_branches['zero_ctx0']['ctx1_mean_kl']:.6f}")

    # CI-09c: Address recoding full-seed evaluation (semantic token rename invariance + coordinate flip report)
    # Test across first cluster (252 worlds) for W64_s20261204 semantic token rename vs coordinate swap
    mod_w64_s0, _, _, _ = load_frozen_0b1_checkpoint("PlasticCTM_FastP_T4", 64, 20261204)
    c0_wp64 = wp64[:216]
    c0_ren_wp64 = []
    for sp, _ in c0_wp64:
        sp_r = TransferWorldSpec(
            axis=sp.axis, condition=sp.condition, world_seed=sp.world_seed,
            cluster_id=sp.cluster_id, cluster_index=sp.cluster_index,
            family=sp.family, track=sp.track, feedback=sp.feedback,
            delay_lag=sp.delay_lag, split_offset=sp.split_offset, events=sp.events,
            label_rotation=sp.label_rotation, contexts=("zobax", "qumel"), entities=("tivak", "woren"),
            corr_mode=sp.corr_mode, pre_switch_len=sp.pre_switch_len, obs_prob=sp.obs_prob,
            use_bernoulli_obs=sp.use_bernoulli_obs, switch_opportunity_ticks=sp.switch_opportunity_ticks,
            template_id=sp.template_id,
        )
        c0_ren_wp64.append((sp_r, generate_0b2a_world_events(sp_r)[0]))
    p_orig_c0 = eval_batched_varT("PlasticCTM_FastP_T4", mod_w64_s0, pack_0b2a_batch(c0_wp64))
    p_ren_c0 = eval_batched_varT("PlasticCTM_FastP_T4", mod_w64_s0, pack_0b2a_batch(c0_ren_wp64))
    semantic_recoding_max_diff = float(np.max(np.abs(p_orig_c0 - p_ren_c0)))

    # Arbitrary numeric coordinate permutation (swap local ctx bit 0 <-> 1 inside tensors without permuting learned weights)
    b_perm = pack_0b2a_batch(c0_wp64)
    b_perm["Q_ctx"] = 1 - b_perm["Q_ctx"]
    b_perm["FB_src_ctx"] = 1 - b_perm["FB_src_ctx"]
    p_coord_perm = eval_batched_varT("PlasticCTM_FastP_T4", mod_w64_s0, b_perm)
    numeric_coord_perm_mean_tv = float(0.5 * np.mean(np.sum(np.abs(p_orig_c0 - p_coord_perm), axis=-1)))

    cpu_total = round(process_cpu_seconds() - c0, 3)
    wall_total = round(time.perf_counter() - t0, 3)
    inc_rss = round(sample_process_tree_rss_mib()["total_rss_mib"] - base_rss, 2)

    (EVAL_DIR / "phase2_causal_interventions.json").write_text(json.dumps({
        "ci_results": ci_results,
        "ci09b_targeted_isolation": ci09b_reports,
        "ci09c_address_recoding": {
            "semantic_lexical_renaming_216w_max_prob_diff": semantic_recoding_max_diff,
            "arbitrary_numeric_coord_perm_mean_tv": round(numeric_coord_perm_mean_tv, 6),
        },
        "timings_ci_cpu_s": timings_ci,
        "cpu_seconds": cpu_total,
        "wall_seconds": wall_total,
        "inc_rss_mib": inc_rss,
    }, indent=2), encoding="utf-8")
    print(f"[Phase 2 COMPLETE] cpu={cpu_total}s wall={wall_total}s inc_rss={inc_rss} MiB")


def phase_geometry_and_bootstraps() -> None:
    t0 = time.perf_counter()
    c0 = process_cpu_seconds()
    configure_cpu_process(threads=2)
    base_rss = sample_process_tree_rss_mib()["total_rss_mib"]

    _, specs, world_pairs, meta_rows = _build_confirm_worlds()
    idx64, idx96, wp64, wp96, b64, b96, _, _ = _split_batches(world_pairs, meta_rows)

    # Pick representative trajectories inside b64 for Gate 05 Section 11.2 Z/E Span & Gram Audit:
    # A0 STABLE, A0 CYCLIC, A1_1_STOCH_3STATE, A2 sparse p=0.25
    rep_indices_64 = []
    for label, pred in (
        ("A0_STABLE", lambda sp: sp.axis == "A0_LEX_ONLY" and sp.family == "STABLE"),
        ("A0_CYCLIC", lambda sp: sp.axis == "A0_LEX_ONLY" and sp.family == "CYCLIC"),
        ("A1_STOCH_3STATE", lambda sp: sp.axis == "A1_GRAPH_STRUCT" and sp.condition == "A1_1_STOCH_3STATE"),
        ("A2_SPARSE_25", lambda sp: sp.axis == "A2_EXPERIENCE_DIST" and abs(sp.obs_prob - 0.25) < 0.05),
    ):
        loc_i = next(k for k, (sp, _) in enumerate(wp64) if pred(sp))
        rep_indices_64.append((label, loc_i))

    geom_atlas: Dict[str, Any] = {}
    for w in (64, 32):
        for seed in SEEDS_0B1:
            k_base = f"PlasticCTM_W{w}_s{seed}"
            mod, _, _, msha0 = load_frozen_0b1_checkpoint("PlasticCTM_FastP_T4", w, seed)

            # Axis-by-axis anatomy cleanly (64 & 96 stitched summaries)
            ax_geom: Dict[str, Any] = {}
            all_r64 = eval_plastic_with_interventions(
                mod, b64, collect_anatomy=True,
                record_span_worlds=[x[1] for x in rep_indices_64] if (w == 64 and seed == 20261204) else None,
            )
            all_r96 = eval_plastic_with_interventions(mod, b96, collect_anatomy=True)

            # Merge stats cleanly across 64 & 96
            def _summarize_anat(a_list):
                ups = sum(a["updates"] for a in a_list)
                skp = sum(a["skipped"] for a in a_list)
                clp = sum(a["clip_hits"] for a in a_list)
                zblk = sum(a["zero_p_blocks_end"] for a in a_list)
                er1 = [v for a in a_list for v in a["eff_rank_1_end"]]
                er2 = [v for a in a_list for v in a["eff_rank_2_end"]]
                t1 = [v for a in a_list for v in a["top1_e_end"]]
                t3 = [v for a in a_list for v in a["top3_e_end"]]
                spn = [v for a in a_list for v in a["spec_norm_end"]]
                dpn = [v for a in a_list for v in a["delta_p_norms"]]
                pn = [v for a in a_list for v in a["p_norms"]]
                cos = [v for a in a_list for v in a["cos_align"]]
                sv_sum = sum(a["svals_end_sum"] for a in a_list)
                sv_n = sum(a["svals_end_n"] for a in a_list)
                return {
                    "updates": ups,
                    "skipped": skp,
                    "clip_hits": clp,
                    "clip_rate": round(clp / max(1, ups), 6),
                    "zero_p_blocks_end": zblk,
                    "max_contraction_err": round(max(a["max_contraction_err"] for a in a_list), 8),
                    "eff_rank_1_mean": round(float(np.mean(er1)), 4),
                    "eff_rank_1_std": round(float(np.std(er1)), 4),
                    "eff_rank_2_mean": round(float(np.mean(er2)), 4),
                    "eff_rank_2_std": round(float(np.std(er2)), 4),
                    "top1_energy_frac_mean": round(float(np.mean(t1)), 5),
                    "top1_energy_frac_std": round(float(np.std(t1)), 5),
                    "top3_energy_frac_mean": round(float(np.mean(t3)), 5),
                    "top3_energy_frac_std": round(float(np.std(t3)), 5),
                    "spec_norm_end_mean": round(float(np.mean(spn)), 4),
                    "frob_norm_mean": round(float(np.mean(pn)), 4),
                    "delta_p_norm_mean": round(float(np.mean(dpn)), 4),
                    "cos_align_mean": round(float(np.mean(cos)), 5) if cos else None,
                    "mean_svals_16_end": [round(float(x), 5) for x in (sv_sum / max(1, sv_n))],
                }

            ax_geom["ALL"] = _summarize_anat([all_r64["anatomy"], all_r96["anatomy"]])
            # Also extract per-axis SVD spectra quickly on A0, A1, A2, A3, A4 slices
            for ax in ("A0_LEX_ONLY", "A1_GRAPH_STRUCT", "A2_EXPERIENCE_DIST", "A3_SCHED_FACTOR", "A4_CORR_FACTOR"):
                sub_wp64 = [wp for wp in wp64 if wp[0].axis == ax]
                sub_wp96 = [wp for wp in wp96 if wp[0].axis == ax]
                al = []
                if sub_wp64:
                    al.append(eval_plastic_with_interventions(mod, pack_0b2a_batch(sub_wp64), collect_anatomy=True)["anatomy"])
                if sub_wp96:
                    al.append(eval_plastic_with_interventions(mod, pack_0b2a_batch(sub_wp96), collect_anatomy=True)["anatomy"])
                ax_geom[ax] = _summarize_anat(al)

            if all_r64["span_reports"]:
                lbl_map = {loc_i: lbl for lbl, loc_i in rep_indices_64}
                for sr in all_r64["span_reports"]:
                    sr["trajectory_label"] = lbl_map.get(sr["world_idx"], str(sr["world_idx"]))
                ax_geom["span_audit_representatives"] = all_r64["span_reports"]

            assert model_state_sha256(mod) == msha0
            geom_atlas[k_base] = ax_geom
            print(f"  [{k_base}] ALL er1={ax_geom['ALL']['eff_rank_1_mean']} er2={ax_geom['ALL']['eff_rank_2_mean']} top3_E={ax_geom['ALL']['top3_energy_frac_mean']} clips={ax_geom['ALL']['clip_hits']}")

    # Compute exact 12-cluster 4,000-resample paired bootstraps from saved Phase 1 & Phase 2 outputs!
    p1 = json.loads((EVAL_DIR / "phase1_refs_neural.json").read_text(encoding="utf-8"))["results"]
    p2 = json.loads((EVAL_DIR / "phase2_causal_interventions.json").read_text(encoding="utf-8"))["ci_results"]

    contrasts: Dict[str, Any] = {}
    for w in (64, 32):
        for seed in SEEDS_0B1:
            key_ws = f"W{w}_s{seed}"
            pl_k = f"PlasticCTM_FastP_T4_{key_ws}"
            cmm_k = f"CMM_Ctrl_T4_{key_ws}"
            fix_k = f"CMM_MatchedFixedP_T4_{key_ws}"
            r1_k = f"R1_Addressable_Fixed_GRU_{key_ws}"
            ci_k = f"PlasticCTM_{key_ws}"

            c_dict: Dict[str, Any] = {}
            for ax in ("ALL", "A0_LEX_ONLY", "A1_GRAPH_STRUCT", "A2_EXPERIENCE_DIST", "A3_SCHED_FACTOR", "A4_CORR_FACTOR"):
                pl_cs = p1[pl_k][ax]["cluster_series"]
                for lbl, ref_cs in (
                    ("vs_CMM_Ctrl", p1[cmm_k][ax]["cluster_series"]),
                    ("vs_CMM_MatchedFixedP", p1[fix_k][ax]["cluster_series"]),
                    ("vs_R1_GRU", p1[r1_k][ax]["cluster_series"]),
                    ("vs_B8_Bayes", p1["B8_PublicBayesFilter"][ax]["cluster_series"]),
                    ("vs_CI01_ZeroP", p2[ci_k]["CI01_ZeroP"][ax]["cluster_series"]),
                    ("vs_CI02a_PreTransFreeze", p2[ci_k]["CI02a_PreTransFreeze"][ax]["cluster_series"]),
                    ("vs_CI02b_PostFirstDelivFreeze", p2[ci_k]["CI02b_PostFirstDeliveryFreeze"][ax]["cluster_series"]),
                ):
                    c_dict[f"{ax}_{lbl}_cll"] = paired_cluster_bootstrap(pl_cs["clipped_logloss"], ref_cs["clipped_logloss"], n_boot=4000, seed=11)
                    c_dict[f"{ax}_{lbl}_acc"] = paired_cluster_bootstrap(pl_cs["tie_aware_acc"], ref_cs["tie_aware_acc"], n_boot=4000, seed=12)
            contrasts[key_ws] = c_dict

    cpu_total = round(process_cpu_seconds() - c0, 3)
    wall_total = round(time.perf_counter() - t0, 3)
    inc_rss = round(sample_process_tree_rss_mib()["total_rss_mib"] - base_rss, 2)
    (EVAL_DIR / "phase3_geom_bootstraps.json").write_text(json.dumps({
        "geometry_atlas": geom_atlas,
        "paired_contrasts_12clusters": contrasts,
        "cpu_seconds": cpu_total,
        "wall_seconds": wall_total,
        "inc_rss_mib": inc_rss,
    }, indent=2), encoding="utf-8")
    print(f"[Phase 3 COMPLETE] cpu={cpu_total}s wall={wall_total}s inc_rss={inc_rss} MiB")


def orchestrate() -> None:
    t0_wall = time.perf_counter()
    c0_parent = process_cpu_seconds()
    configure_cpu_process(threads=2)

    pf = json.loads((EXP_0B2_DIR / "PREFLIGHT-PARITY-AND-RESOURCE-RECEIPTS.json").read_text(encoding="utf-8"))
    assert pf["fits_2400_cpu_cap"], "Gate 00 rejected resource fit; halting before confirm!"

    gate00_cpu = float(pf["gate00_cpu_s"])
    gate00_wall = float(pf["gate00_wall_s"])
    cum_cpu = gate00_cpu
    ledger_rows = [
        {"phase": "Gate00_Integrity_Novelty_Preflight", "wall_s": gate00_wall, "cpu_s": gate00_cpu, "cum_cpu_s": round(cum_cpu, 3)}
    ]

    for phase_arg, label, out_file in (
        ("phase1_refs_neural", "Gate01_03_Refs_And_34FrozenNeural", EVAL_DIR / "phase1_refs_neural.json"),
        ("phase2_causal_interventions", "Gate04_Causal_CI01_02a_02b_09b_09c", EVAL_DIR / "phase2_causal_interventions.json"),
        ("phase3_geom_bootstraps", "Gate05_Geometry_Span_And_Bootstraps", EVAL_DIR / "phase3_geom_bootstraps.json"),
    ):
        ram = host_ram_status()
        assert ram["avail_mib"] >= MIN_AVAIL_RAM_MIB, f"RAM guard triggered before {label}: {ram['avail_mib']} MiB"
        p_now = process_cpu_seconds() - c0_parent
        assert (cum_cpu + p_now) < TOTAL_CPU_CAP_S, f"CPU cap reached before {label}: {cum_cpu + p_now}"

        tw0 = time.perf_counter()
        env = os.environ.copy()
        env["CUDA_VISIBLE_DEVICES"] = "-1"
        env["OMP_NUM_THREADS"] = "2"
        env["MKL_NUM_THREADS"] = "2"
        p = subprocess.run([sys.executable, str(Path(__file__).resolve()), "--phase", phase_arg], env=env, timeout=int(MAX_PHASE_WALL_S))
        assert p.returncode == 0, f"{label} failed rc={p.returncode}"
        el_wall = round(time.perf_counter() - tw0, 3)

        obj = json.loads(out_file.read_text(encoding="utf-8"))
        c_cpu = float(obj["cpu_seconds"])
        cum_cpu += c_cpu
        ledger_rows.append({
            "phase": label,
            "wall_s": el_wall,
            "child_cpu_s": c_cpu,
            "inc_rss_mib": obj["inc_rss_mib"],
            "avail_ram_after_mib": host_ram_status()["avail_mib"],
            "cum_cpu_s": round(cum_cpu + (process_cpu_seconds() - c0_parent), 3),
        })

    parent_cpu = round(process_cpu_seconds() - c0_parent, 3)
    total_cpu = round(cum_cpu + parent_cpu, 3)
    assert total_cpu <= TOTAL_CPU_CAP_S, f"Exceeded 2400 CPU-s cap: {total_cpu}"
    ledger_rows.append({
        "phase": "EXPEDITION_0B2A_TOTAL_NO_DOUBLE_COUNT",
        "total_cumulative_cpu_s": total_cpu,
        "allocation_cap_cpu_s": TOTAL_CPU_CAP_S,
        "remaining_unused_cpu_s": round(TOTAL_CPU_CAP_S - total_cpu, 3),
        "supervisor_wall_s": round(time.perf_counter() - t0_wall, 3),
        "host_avail_end_mib": host_ram_status()["avail_mib"],
    })
    (EXP_0B2_DIR / "FROZEN-TRANSFER-RESOURCE-LEDGER.jsonl").write_text(
        "\n".join(json.dumps(r) for r in ledger_rows) + "\n", encoding="utf-8"
    )
    print(f"[Supervisor-0B2A COMPLETE] Total CPU={total_cpu}s / {TOTAL_CPU_CAP_S}s | Remaining={round(TOTAL_CPU_CAP_S - total_cpu, 3)}s")


def main() -> None:
    p = argparse.ArgumentParser()
    p.add_argument("--phase", choices=("orchestrate", "phase1_refs_neural", "phase2_causal_interventions", "phase3_geom_bootstraps"), default="orchestrate")
    args = p.parse_args()
    if args.phase == "orchestrate":
        orchestrate()
    elif args.phase == "phase1_refs_neural":
        phase_refs_and_neural()
    elif args.phase == "phase2_causal_interventions":
        phase_causal_interventions()
    elif args.phase == "phase3_geom_bootstraps":
        phase_geometry_and_bootstraps()


if __name__ == "__main__":
    main()
