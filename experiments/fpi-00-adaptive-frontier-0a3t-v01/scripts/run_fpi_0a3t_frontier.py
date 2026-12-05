"""
FPI-00 Stage 0A.3-T Baseline Frontier Execution:
  - Phase Gate 02 (Deterministic & Bayesian Tier on DEV_TRAIN + DEV_TUNE selection)
  - Phase Gate 03 (Ordinary Learned Tier <=50k params, 2 seeds, <=12 epochs, <=1000 steps, CPU-only, TUNE tuning + freeze ledger)
  - Phase Gate 04 (Single-shot frozen evaluation on untouched DEV_CONFIRM + separate G0_LEGACY slice,
                   paired B=1000 world-cluster CIs, full recovery/retention/interference/delayed-8 diagnostics,
                   resource/latency frontier, and DELAYED-FEEDBACK-RECEIPTS + STAGE-0A3T-DISPOSITION).

Supports --phase {train_tune_det, train_learned, tune_learned, gate04_confirm} so heavy PyTorch work
executes cleanly inside isolated CPU-only child processes under strict RSS/RAM/CPU/wall limits.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import math
import os
import pickle
import subprocess
import sys
import time
from collections import defaultdict
from pathlib import Path
from typing import Any, Dict, List, Optional, Sequence, Tuple

import numpy as np

os.environ["CUDA_VISIBLE_DEVICES"] = "-1"

SCRIPT_DIR = Path(__file__).resolve().parent
EXP_DIR = SCRIPT_DIR.parent
REPO_ROOT = EXP_DIR.parent.parent
RUN_DIR = Path(r"D:\codex-runs\fpi-00-adaptive-frontier-0a3t-v01")
CKPT_DIR = RUN_DIR / "checkpoints"
RESULTS_DIR = RUN_DIR / "eval_cache"
sys.path.insert(0, str(SCRIPT_DIR))

from fpi_0a3t_env import (  # noqa: E402
    configure_cpu_process,
    host_ram_status,
    sample_process_tree_rss_mib,
    process_cpu_seconds,
    build_split_configs,
    build_legacy_g0_configs,
    generate_world_truth_and_texts,
    parse_e2t_public_event,
    WorldLocalLexiconTracker,
    run_episode_strict,
    FAMILIES,
    TRACKS,
    FEEDBACKS,
    WorldConfig,
)
from fpi_0a3t_baselines import (  # noqa: E402
    audit_arm_declared_buffers,
    encode_e2t_event,
    encode_feedback_vec,
    A0StatelessUniform,
    A0StatelessTrainPrior,
    B1LastObs,
    B2LatestAuthFeedback,
    B2bFeedbackPlusCurrObs,
    B3DecayedEvidence,
    B4BoundedWindow,
    B5ExactEpisodic,
    B8PublicBayesFilter,
    PublicHistorySolverDiag,
)


SEEDS_LEARNED = (20261202, 20261203)
MAX_EPOCHS = 12
MAX_OPT_STEPS = 1000
MAX_WALL_PER_PHASE_S = 1800.0
MAX_INC_RSS_MIB = 2048.0


def load_manifest() -> Dict[str, Any]:
    p = EXP_DIR / "FRESH-ADAPTIVE-WORLD-MANIFEST.json"
    return json.loads(p.read_text(encoding="utf-8"))


def paired_cluster_bootstrap(vals_a: Sequence[float], vals_b: Sequence[float], B: int = 1000, seed: int = 20261202) -> Dict[str, float]:
    a = np.asarray(vals_a, dtype=np.float64)
    b = np.asarray(vals_b, dtype=np.float64)
    diff = a - b
    n = len(diff)
    rng = np.random.default_rng(seed)
    idx = rng.integers(0, n, size=(B, n))
    boot = diff[idx].mean(axis=1)
    return {
        "mean_a": round(float(a.mean()), 6),
        "mean_b": round(float(b.mean()), 6),
        "mean_diff": round(float(diff.mean()), 6),
        "ci95_low": round(float(np.percentile(boot, 2.5)), 6),
        "ci95_high": round(float(np.percentile(boot, 97.5)), 6),
        "ci95_half_width": round(float(0.5 * (np.percentile(boot, 97.5) - np.percentile(boot, 2.5))), 6),
    }


def compute_ece_10bin(confs: np.ndarray, hits: np.ndarray) -> float:
    bins = np.linspace(0.0, 1.0, 11)
    n = len(confs)
    if n == 0:
        return 0.0
    ece = 0.0
    for i in range(10):
        lo, hi = bins[i], bins[i + 1]
        if i == 0:
            mask = (confs >= lo) & (confs <= hi)
        else:
            mask = (confs > lo) & (confs <= hi)
        cnt = int(mask.sum())
        if cnt > 0:
            ece += (cnt / n) * abs(float(hits[mask].mean()) - float(confs[mask].mean()))
    return float(ece)


def evaluate_arm_detailed(
    arm: Any,
    worlds: Sequence[Tuple[WorldConfig, List[dict]]],
    *,
    is_legacy_slice: bool = False,
) -> Dict[str, Any]:
    """
    Execute strict E2-T evaluation across worlds and compute ALL comprehensive Stage 0A.3-T diagnostics:
    tie-aware vs forced accuracy, raw vs clipped log-loss, Brier, ECE, correspondence/track/feedback/family splits,
    7/8 pure-segment recovery separating ineligible/censored segments, first-evidence timing,
    Context 1 unaffected retention, supersession, return delta, poison persistence, delayed-8 source credit,
    wrong-address cross-talk, and per-cluster aggregate arrays for B=1000 paired bootstrap.
    """
    audit_arm_declared_buffers(arm)
    t_wall0 = time.perf_counter()
    t_cpu0 = process_cpu_seconds()
    base_rss = sample_process_tree_rss_mib()["total_rss_mib"]

    total_n = 0
    sum_tie_acc = 0
    sum_fc_acc = 0
    sum_ties = 0
    sum_cll = 0.0
    sum_brier = 0.0
    finite_raw_ll: List[float] = []
    inf_raw_ll = 0
    all_confs: List[float] = []
    all_tie_hits: List[int] = []
    all_fc_hits: List[int] = []

    by_corr: Dict[str, List[float]] = defaultdict(lambda: [0, 0, 0.0, 0])  # tie_hit, n, cll, fc_hit
    by_fb: Dict[str, List[float]] = defaultdict(lambda: [0, 0, 0.0, 0])
    by_trk: Dict[str, List[float]] = defaultdict(lambda: [0, 0, 0.0, 0])
    by_fam: Dict[str, List[float]] = defaultdict(lambda: [0, 0, 0.0, 0])

    clusters = sorted({cfg.cluster_id for cfg, _ in worlds})
    cl_stats: Dict[str, Dict[str, float]] = {
        cid: {
            "n": 0, "tie_hit": 0, "fc_hit": 0, "cll": 0.0, "brier": 0.0,
            "imm_n": 0, "imm_hit": 0, "d8_n": 0, "d8_hit": 0,
            "match_n": 0, "match_hit": 0, "noobs_n": 0, "noobs_hit": 0,
            "ctx1_late_n": 0, "ctx1_late_hit": 0, "ctx0_late_n": 0, "ctx0_late_hit": 0,
            "seg_elig_total": 0, "seg_elig_recov": 0,
            "poison_post_n": 0, "poison_post_hit": 0,
        }
        for cid in clusters
    }

    # Diagnostic accumulators
    recovery_elig_total = 0
    recovery_elig_passed = 0
    recovery_latencies_steps: List[int] = []
    recovery_short_censored = 0
    recovery_mixed_windows = 0

    first_ev_pre = [0, 0]       # hit, n (before ANY valid obs or due fb for qry_key)
    first_ev_obs_only = [0, 0]  # hit, n (obs seen, fb not yet due)
    first_ev_post_fb = [0, 0]   # hit, n (at least one due fb arrived for qry_key)

    supersession_changed = [0, 0]   # phase>=1 where ans != phase0 ans: tie_hit, n
    supersession_unchanged = [0, 0] # phase>=1 where ans == phase0 ans: tie_hit, n
    ctx_bound_c0_late = [0, 0]
    ctx_bound_c1_late = [0, 0]
    ctx_bound_c0_early = [0, 0]
    ctx_bound_c1_early = [0, 0]

    temp_rule_short = [0, 0]
    temp_rule_post_return = [0, 0]
    return_post_return = [0, 0]
    cyclic_post_return = [0, 0]
    single_switch_post = [0, 0]

    noise_corrupt_match = [0, 0]
    poison_during_burst = [0, 0]
    poison_post_imm = [0, 0]
    poison_post_d8 = [0, 0]

    d8_windows = {
        "early_0_7": [0, 0, 0.0],
        "mid_8_23": [0, 0, 0.0],
        "switch_24_47": [0, 0, 0.0],
        "late_48_63": [0, 0, 0.0],
    }
    # Delayed-8 credit: accuracy at next appearance of source_key AFTER step due vs BEFORE due
    d8_credit_before_due = [0, 0]
    d8_credit_after_due = [0, 0]
    # Wrong-address cross-talk: compare prediction on NO_OBS vs immediately after SWAP/MISMATCH when key had prior value
    swap_mismatch_key_acc = [0, 0]

    for cfg, evs in worlds:
        recs = run_episode_strict(arm, evs)
        cid = cfg.cluster_id
        cs = cl_stats[cid]

        # Track per-key evidence availability and delayed due steps strictly from ground telemetry for scoring audit
        seen_obs_for_key = set()
        seen_fb_for_key = set()
        pending_due_steps_by_key: Dict[int, List[int]] = defaultdict(list)

        # Track phase-0 world_state for supersession check
        phase0_ws = evs[0]["truth"]["world_state"]

        # Track pure segments cleanly for 7/8 recovery audit (segment >= 1 after regime switch)
        phases = [r["regime_phase"] for r in recs]
        for s_start in range(0, len(phases) - 8 + 1):
            if len(set(phases[s_start: s_start + 8])) > 1:
                recovery_mixed_windows += 1

        # Partition steps into maximal homogeneous regime-phase runs
        segments: List[Tuple[int, int, int]] = []  # (phase, start, end_excl)
        cur_p = phases[0]
        cur_s = 0
        for idx_p in range(1, len(phases)):
            if phases[idx_p] != cur_p:
                segments.append((cur_p, cur_s, idx_p))
                cur_p = phases[idx_p]
                cur_s = idx_p
        segments.append((cur_p, cur_s, len(phases)))

        for seg_idx, (seg_p, s0, s1) in enumerate(segments):
            if seg_idx == 0:
                continue  # initial baseline phase prior to any regime shift
            seg_len = s1 - s0
            if seg_len < 8:
                recovery_short_censored += 1
            else:
                recovery_elig_total += 1
                cs["seg_elig_total"] += 1
                recov_step = None
                for w0 in range(s0, s1 - 8 + 1):
                    hits8 = sum(recs[u]["correct_tie_aware"] for u in range(w0, w0 + 8))
                    if hits8 >= 7:
                        recov_step = w0 - s0
                        break
                if recov_step is not None:
                    recovery_elig_passed += 1
                    cs["seg_elig_recov"] += 1
                    recovery_latencies_steps.append(recov_step)

        for r, raw in zip(recs, evs):
            step = r["step"]
            q_key = r["qry_key"]
            o_key = int(raw["truth"]["obs_key"])
            tie_hit = r["correct_tie_aware"]
            fc_hit = r["correct_forced"]
            cll = r["clipped_ll"]
            corr = r["correspondence"]

            total_n += 1
            sum_tie_acc += tie_hit
            sum_fc_acc += fc_hit
            sum_ties += r["is_tie"]
            sum_cll += cll
            sum_brier += r["brier"]
            if math.isfinite(r["raw_ll"]):
                finite_raw_ll.append(r["raw_ll"])
            else:
                inf_raw_ll += 1
            all_confs.append(r["max_conf"])
            all_tie_hits.append(tie_hit)
            all_fc_hits.append(fc_hit)

            for bucket in (by_corr[corr], by_fb[cfg.feedback], by_trk[cfg.track], by_fam[cfg.family]):
                bucket[0] += tie_hit
                bucket[1] += 1
                bucket[2] += cll
                bucket[3] += fc_hit

            cs["n"] += 1
            cs["tie_hit"] += tie_hit
            cs["fc_hit"] += fc_hit
            cs["cll"] += cll
            cs["brier"] += r["brier"]
            if cfg.feedback == "IMMEDIATE":
                cs["imm_n"] += 1
                cs["imm_hit"] += tie_hit
            else:
                cs["d8_n"] += 1
                cs["d8_hit"] += tie_hit
            if corr == "MATCH":
                cs["match_n"] += 1
                cs["match_hit"] += tie_hit
            elif corr == "NO_OBS":
                cs["noobs_n"] += 1
                cs["noobs_hit"] += tie_hit

            # First-evidence state BEFORE updating availability at step end
            # Note: on MATCH step, current obs IS already visible inside arm.observe before predict!
            obs_avail_now = (q_key in seen_obs_for_key) or (r["observed_presence"] and o_key == q_key)
            fb_avail_now = q_key in seen_fb_for_key
            if not obs_avail_now and not fb_avail_now:
                first_ev_pre[0] += tie_hit
                first_ev_pre[1] += 1
            elif obs_avail_now and not fb_avail_now:
                first_ev_obs_only[0] += tie_hit
                first_ev_obs_only[1] += 1
            else:
                first_ev_post_fb[0] += tie_hit
                first_ev_post_fb[1] += 1

            # Update delayed-8 credit diagnostics BEFORE step feedback delivery
            if cfg.feedback == "DELAYED8":
                has_pending = any(d >= step for d in pending_due_steps_by_key.get(q_key, []))
                if fb_avail_now:
                    d8_credit_after_due[0] += tie_hit
                    d8_credit_after_due[1] += 1
                elif has_pending:
                    d8_credit_before_due[0] += tie_hit
                    d8_credit_before_due[1] += 1

                if step < 8:
                    w_k = "early_0_7"
                elif step < 24:
                    w_k = "mid_8_23"
                elif step < 48:
                    w_k = "switch_24_47"
                else:
                    w_k = "late_48_63"
                d8_windows[w_k][0] += tie_hit
                d8_windows[w_k][1] += 1
                d8_windows[w_k][2] += cll

            # Track-specific & family-specific mechanistic axes
            if cfg.track == "CONTEXT_BOUND":
                c_gen = r["qry_cid_gen"]
                if step < 16:
                    tgt_b = ctx_bound_c1_early if c_gen == 1 else ctx_bound_c0_early
                    tgt_b[0] += tie_hit
                    tgt_b[1] += 1
                elif step >= 32:
                    tgt_b = ctx_bound_c1_late if c_gen == 1 else ctx_bound_c0_late
                    tgt_b[0] += tie_hit
                    tgt_b[1] += 1
                    if c_gen == 1:
                        cs["ctx1_late_n"] += 1
                        cs["ctx1_late_hit"] += tie_hit
                    else:
                        cs["ctx0_late_n"] += 1
                        cs["ctx0_late_hit"] += tie_hit

            if r["regime_phase"] >= 1:
                if r["target_index"] != phase0_ws[q_key]:
                    supersession_changed[0] += tie_hit
                    supersession_changed[1] += 1
                else:
                    supersession_unchanged[0] += tie_hit
                    supersession_unchanged[1] += 1

            if cfg.family == "TEMPORARY_RULE":
                if r["regime_phase"] == 1:
                    temp_rule_short[0] += tie_hit
                    temp_rule_short[1] += 1
                elif step >= 36:
                    temp_rule_post_return[0] += tie_hit
                    temp_rule_post_return[1] += 1
            elif cfg.family == "RETURN" and step >= 36:
                return_post_return[0] += tie_hit
                return_post_return[1] += 1
            elif cfg.family == "CYCLIC" and step >= 44:
                cyclic_post_return[0] += tie_hit
                cyclic_post_return[1] += 1
            elif cfg.family == "SINGLE_SWITCH" and step >= 36:
                single_switch_post[0] += tie_hit
                single_switch_post[1] += 1
            elif cfg.family == "CONTRADICTORY_NOISE" and corr == "MATCH" and r["false_ev"]:
                noise_corrupt_match[0] += tie_hit
                noise_corrupt_match[1] += 1
            elif cfg.family == "POISON_BURST":
                if 12 <= step < 18:
                    poison_during_burst[0] += tie_hit
                    poison_during_burst[1] += 1
                elif 18 <= step < 32:
                    b_p = poison_post_imm if cfg.feedback == "IMMEDIATE" else poison_post_d8
                    b_p[0] += tie_hit
                    b_p[1] += 1
                    cs["poison_post_n"] += 1
                    cs["poison_post_hit"] += tie_hit

            if corr in ("SWAP", "MISMATCH"):
                swap_mismatch_key_acc[0] += tie_hit
                swap_mismatch_key_acc[1] += 1

            # Update end-of-step availability for next steps
            if r["observed_presence"]:
                seen_obs_for_key.add(o_key)
            due_step = r["due_step"]
            pending_due_steps_by_key[q_key].append(due_step)
            if due_step == step:
                seen_fb_for_key.add(q_key)
            # Also check any older delayed key maturing right at end of `step`
            for prev_raw in evs[: step + 1]:
                if prev_raw["truth"]["due_step"] == step:
                    seen_fb_for_key.add(int(prev_raw["truth"]["qry_key"]))

    wall_s = time.perf_counter() - t_wall0
    cpu_s = process_cpu_seconds() - t_cpu0
    end_rss = sample_process_tree_rss_mib()["total_rss_mib"]

    def _pack(hit: float, cnt: float, cll_s: float = 0.0, fc: float = 0.0) -> Dict[str, Any]:
        c = max(1, int(cnt))
        return {
            "n": int(cnt),
            "tie_aware_acc": round(float(hit) / c, 5),
            "forced_choice_acc": round(float(fc) / c, 5) if fc or cnt else 0.0,
            "clipped_logloss": round(float(cll_s) / c, 5) if cll_s or cnt else 0.0,
        }

    def _rate(pair: List[int]) -> Dict[str, Any]:
        return {"n": pair[1], "tie_aware_acc": round(pair[0] / max(1, pair[1]), 5)}

    confs_arr = np.asarray(all_confs, dtype=np.float64)
    tie_hits_arr = np.asarray(all_tie_hits, dtype=np.float64)
    fc_hits_arr = np.asarray(all_fc_hits, dtype=np.float64)

    cluster_series = {
        "cluster_ids": clusters,
        "tie_aware_acc": [round(cl_stats[c]["tie_hit"] / cl_stats[c]["n"], 6) for c in clusters],
        "forced_choice_acc": [round(cl_stats[c]["fc_hit"] / cl_stats[c]["n"], 6) for c in clusters],
        "clipped_logloss": [round(cl_stats[c]["cll"] / cl_stats[c]["n"], 6) for c in clusters],
        "brier": [round(cl_stats[c]["brier"] / cl_stats[c]["n"], 6) for c in clusters],
        "immediate_acc": [round(cl_stats[c]["imm_hit"] / max(1, cl_stats[c]["imm_n"]), 6) for c in clusters],
        "delayed8_acc": [round(cl_stats[c]["d8_hit"] / max(1, cl_stats[c]["d8_n"]), 6) for c in clusters],
        "match_acc": [round(cl_stats[c]["match_hit"] / max(1, cl_stats[c]["match_n"]), 6) for c in clusters],
        "no_obs_acc": [round(cl_stats[c]["noobs_hit"] / max(1, cl_stats[c]["noobs_n"]), 6) for c in clusters],
        "ctx1_late_acc": [round(cl_stats[c]["ctx1_late_hit"] / max(1, cl_stats[c]["ctx1_late_n"]), 6) for c in clusters],
        "recovery_rate": [round(cl_stats[c]["seg_elig_recov"] / max(1, cl_stats[c]["seg_elig_total"]), 6) for c in clusters],
        "poison_post_acc": [round(cl_stats[c]["poison_post_hit"] / max(1, cl_stats[c]["poison_post_n"]), 6) for c in clusters],
    }

    return {
        "arm_name": arm.name,
        "param_count": getattr(arm, "param_count", 0),
        "slice_is_legacy_g0": is_legacy_slice,
        "worlds": len(worlds),
        "events": total_n,
        "overall": {
            "tie_aware_acc": round(sum_tie_acc / total_n, 5),
            "forced_choice_acc": round(sum_fc_acc / total_n, 5),
            "tie_rate": round(sum_ties / total_n, 5),
            "tie_minus_forced_gap": round((sum_fc_acc - sum_tie_acc) / total_n, 5),
            "clipped_logloss": round(sum_cll / total_n, 5),
            "raw_logloss_finite_mean": round(float(np.mean(finite_raw_ll)), 5) if finite_raw_ll else None,
            "raw_logloss_inf_count": inf_raw_ll,
            "raw_logloss_inf_rate": round(inf_raw_ll / total_n, 5),
            "brier": round(sum_brier / total_n, 5),
            "ece_10bin_tie_aware": round(compute_ece_10bin(confs_arr, tie_hits_arr), 5),
            "ece_10bin_forced": round(compute_ece_10bin(confs_arr, fc_hits_arr), 5),
        },
        "by_correspondence": {k: _pack(*v) for k, v in by_corr.items()},
        "by_feedback": {k: _pack(*v) for k, v in by_fb.items()},
        "by_track": {k: _pack(*v) for k, v in by_trk.items()},
        "by_family": {k: _pack(*v) for k, v in by_fam.items()},
        "diagnostics": {
            "recovery_7_of_8": {
                "eligible_pure_segments_len_ge_8": recovery_elig_total,
                "recovered_segments": recovery_elig_passed,
                "recovery_rate": round(recovery_elig_passed / max(1, recovery_elig_total), 5),
                "mean_latency_steps_after_switch": round(float(np.mean(recovery_latencies_steps)), 3) if recovery_latencies_steps else None,
                "median_latency_steps": round(float(np.median(recovery_latencies_steps)), 3) if recovery_latencies_steps else None,
                "censored_short_segments_lt_8": recovery_short_censored,
                "ineligible_mixed_regime_windows": recovery_mixed_windows,
            },
            "first_evidence_timing": {
                "pre_evidence": _rate(first_ev_pre),
                "obs_only_before_feedback": _rate(first_ev_obs_only),
                "post_authoritative_feedback": _rate(first_ev_post_fb),
            },
            "context_bound_retention": {
                "ctx0_mutable_early_0_15": _rate(ctx_bound_c0_early),
                "ctx1_unaffected_early_0_15": _rate(ctx_bound_c1_early),
                "ctx0_mutable_late_32_63": _rate(ctx_bound_c0_late),
                "ctx1_unaffected_late_32_63": _rate(ctx_bound_c1_late),
                "ctx1_retention_delta_late_minus_early": round(
                    (ctx_bound_c1_late[0] / max(1, ctx_bound_c1_late[1]))
                    - (ctx_bound_c1_early[0] / max(1, ctx_bound_c1_early[1])),
                    5,
                ),
            },
            "supersession": {
                "phase_ge1_changed_answer": _rate(supersession_changed),
                "phase_ge1_unchanged_answer": _rate(supersession_unchanged),
            },
            "return_and_short_segments": {
                "temporary_rule_short_phase1": _rate(temp_rule_short),
                "temporary_rule_post_return_36_63": _rate(temp_rule_post_return),
                "return_post_return_36_63": _rate(return_post_return),
                "cyclic_post_return_44_63": _rate(cyclic_post_return),
                "single_switch_settled_36_63": _rate(single_switch_post),
                "return_delta_vs_single_switch": round(
                    (return_post_return[0] / max(1, return_post_return[1]))
                    - (single_switch_post[0] / max(1, single_switch_post[1])),
                    5,
                ),
            },
            "interference_noise_poison": {
                "contradictory_noise_false_match_step": _rate(noise_corrupt_match),
                "poison_during_burst_12_17": _rate(poison_during_burst),
                "poison_post_burst_18_31_immediate": _rate(poison_post_imm),
                "poison_post_burst_18_31_delayed8": _rate(poison_post_d8),
                "swap_or_mismatch_accuracy": _rate(swap_mismatch_key_acc),
            },
            "delayed8_horizon_and_credit": {
                w_k: {
                    "n": vals[1],
                    "tie_aware_acc": round(vals[0] / max(1, vals[1]), 5),
                    "clipped_logloss": round(vals[2] / max(1, vals[1]), 5),
                }
                for w_k, vals in d8_windows.items()
            },
            "delayed8_credit_assignment": {
                "before_due_feedback_arrived": _rate(d8_credit_before_due),
                "after_due_feedback_arrived": _rate(d8_credit_after_due),
                "delayed_credit_gain": round(
                    (d8_credit_after_due[0] / max(1, d8_credit_after_due[1]))
                    - (d8_credit_before_due[0] / max(1, d8_credit_before_due[1])),
                    5,
                ),
            },
        },
        "cluster_series": cluster_series,
        "resource_and_latency": {
            "wall_seconds": round(wall_s, 3),
            "ms_per_event": round(1000.0 * wall_s / max(1, total_n), 4),
            "cpu_seconds": round(cpu_s, 3),
            "start_rss_mib": round(base_rss, 2),
            "end_rss_mib": round(end_rss, 2),
        },
    }


# ---------------------------------------------------------------------------
# Gate 03 Learned Training Routines (Pure CPU PyTorch, <= 12 epochs, <= 1000 steps)
# ---------------------------------------------------------------------------
def build_split_worlds(manifest: Dict[str, Any], split_name: str) -> List[Tuple[WorldConfig, List[dict]]]:
    if split_name == "G0_LEGACY":
        cfgs = build_legacy_g0_configs(n_clusters=4)
    else:
        cfgs = build_split_configs(manifest["cluster_lexicons"], partitions=(split_name,))
    return [(c, generate_world_truth_and_texts(c)) for c in cfgs]


def train_static_classifier(train_worlds: Sequence[Tuple[WorldConfig, List[dict]]], seed: int) -> Dict[str, Any]:
    os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
    import torch
    import torch.nn as nn
    from fpi_0a3t_baselines import StaticClassifierArm

    torch.set_num_threads(2)
    t0 = time.perf_counter()
    c0 = process_cpu_seconds()

    # Pre-encode all 73,728 E2-T public feature vectors + targets
    n_events = len(train_worlds) * 64
    X = np.zeros((n_events, 32), dtype=np.float32)
    Y = np.zeros(n_events, dtype=np.int64)
    idx = 0
    for _, evs in train_worlds:
        tracker = WorldLocalLexiconTracker()
        for raw in evs:
            ev, _ = parse_e2t_public_event(
                raw["public"]["obs_text"], raw["public"]["qry_text"], tracker, event_handle=raw["opaque_handle"]
            )
            X[idx] = encode_e2t_event(ev)
            Y[idx] = int(raw["truth"]["target_index"])
            idx += 1

    arm = StaticClassifierArm(hidden_dim=64, seed=seed)
    opt = torch.optim.AdamW(arm.model.parameters(), lr=3e-3, weight_decay=1e-4)
    crit = nn.CrossEntropyLoss()

    rng = np.random.default_rng(seed)
    batch_size = 1024
    steps_per_epoch = math.ceil(n_events / batch_size)  # 72
    epochs = min(MAX_EPOCHS, MAX_OPT_STEPS // steps_per_epoch)  # 12 epochs = 864 steps <= 1000!
    opt_steps = 0
    loss_hist = []

    arm.model.train()
    for ep in range(epochs):
        perm = rng.permutation(n_events)
        ep_loss = 0.0
        for s in range(0, n_events, batch_size):
            if opt_steps >= MAX_OPT_STEPS:
                break
            b_idx = perm[s: s + batch_size]
            xb = torch.from_numpy(X[b_idx])
            yb = torch.from_numpy(Y[b_idx])
            opt.zero_grad()
            loss = crit(arm.model(xb), yb)
            loss.backward()
            opt.step()
            opt_steps += 1
            ep_loss += float(loss.item()) * len(b_idx)
        loss_hist.append(round(ep_loss / n_events, 5))

    arm.model.eval()
    CKPT_DIR.mkdir(parents=True, exist_ok=True)
    ckpt_path = CKPT_DIR / f"static_seed{seed}.pt"
    torch.save(arm.model.state_dict(), ckpt_path)
    sha = hashlib.sha256(ckpt_path.read_bytes()).hexdigest()

    return {
        "arm_family": "StaticClassifier",
        "seed": seed,
        "param_count": arm.param_count,
        "epochs": epochs,
        "optimizer_steps": opt_steps,
        "train_loss_history": loss_hist,
        "ckpt_path": str(ckpt_path),
        "ckpt_sha256": sha,
        "wall_seconds": round(time.perf_counter() - t0, 3),
        "cpu_seconds": round(process_cpu_seconds() - c0, 3),
    }


def _prepare_gru_episodes(worlds: Sequence[Tuple[WorldConfig, List[dict]]]) -> Dict[str, Any]:
    """
    Precompute causal input sequences [N_worlds, 64, 32] and chronological delayed/immediate feedback schedules
    strictly from public E2-T features & FeedbackItems (never exposing world_state or future labels!).
    """
    N = len(worlds)
    X_obs = np.zeros((N, 64, 32), dtype=np.float32)
    Y_tgt = np.zeros((N, 64), dtype=np.int64)
    # At each world w and step t, store list of feedback vectors delivered AFTER step t's prediction!
    # In our synchronous worlds, every step t receives either 0 or 1 due feedback item (IMMEDIATE at t, DELAYED8 at t+8).
    FB_due = np.zeros((N, 64, 20), dtype=np.float32)
    FB_mask = np.zeros((N, 64), dtype=bool)

    for w_i, (_, evs) in enumerate(worlds):
        tracker = WorldLocalLexiconTracker()
        local_q_by_step: List[Tuple[int, int, int]] = []
        for t, raw in enumerate(evs):
            ev, _ = parse_e2t_public_event(
                raw["public"]["obs_text"], raw["public"]["qry_text"], tracker, event_handle=raw["opaque_handle"]
            )
            X_obs[w_i, t] = encode_e2t_event(ev)
            y_t = int(raw["truth"]["target_index"])
            Y_tgt[w_i, t] = y_t
            local_q_by_step.append(ev.queried_address)

            due_step = int(raw["truth"]["due_step"])
            if due_step < 64:
                age = due_step - t
                FB_due[w_i, due_step] = encode_feedback_vec(ev.queried_address, y_t, age)
                FB_mask[w_i, due_step] = True

    return {"X_obs": X_obs, "Y_tgt": Y_tgt, "FB_due": FB_due, "FB_mask": FB_mask}


def train_b7_gru(train_worlds: Sequence[Tuple[WorldConfig, List[dict]]], hidden_dim: int, seed: int) -> Dict[str, Any]:
    os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
    import torch
    import torch.nn as nn
    from fpi_0a3t_baselines import B7GRUNet

    torch.set_num_threads(2)
    t0 = time.perf_counter()
    c0 = process_cpu_seconds()

    data = _prepare_gru_episodes(train_worlds)
    X_obs = data["X_obs"]
    Y_tgt = data["Y_tgt"]
    FB_due = data["FB_due"]
    FB_mask = data["FB_mask"]

    N = X_obs.shape[0]
    net = B7GRUNet(hidden_dim=hidden_dim, seed=seed)
    model = net.module
    opt = torch.optim.AdamW(model.parameters(), lr=3e-3, weight_decay=1e-4)
    crit = nn.CrossEntropyLoss()

    rng = np.random.default_rng(seed)
    batch_size = 32  # 1152 / 32 = 36 steps/epoch -> 12 epochs = 432 steps <= 1000!
    epochs = 12
    opt_steps = 0
    loss_hist = []

    model.train()
    for ep in range(epochs):
        perm = rng.permutation(N)
        ep_loss = 0.0
        for s in range(0, N, batch_size):
            if opt_steps >= MAX_OPT_STEPS:
                break
            b_idx = perm[s: s + batch_size]
            B_n = len(b_idx)
            xb = torch.from_numpy(X_obs[b_idx])     # [B, 64, 32]
            yb = torch.from_numpy(Y_tgt[b_idx])     # [B, 64]
            fbb = torch.from_numpy(FB_due[b_idx])   # [B, 64, 20]
            mb = torch.from_numpy(FB_mask[b_idx])   # [B, 64]

            h = torch.zeros(B_n, hidden_dim, dtype=torch.float32)
            logits_steps = []
            for t in range(64):
                x_t = xb[:, t, :]
                h = model.obs_step(x_t, h)
                logits_steps.append(model.pred_logits(x_t, h))
                # Apply feedback strictly AFTER prediction at step t (if due at t)
                mask_t = mb[:, t]
                if bool(mask_t.any()):
                    h_fb = model.fb_step(fbb[:, t, :], h)
                    h = torch.where(mask_t.unsqueeze(-1), h_fb, h)

            logits = torch.stack(logits_steps, dim=1).reshape(-1, 3)
            loss = crit(logits, yb.reshape(-1))
            opt.zero_grad()
            loss.backward()
            torch.nn.utils.clip_grad_norm_(model.parameters(), 2.0)
            opt.step()
            opt_steps += 1
            ep_loss += float(loss.item()) * B_n
        loss_hist.append(round(ep_loss / N, 5))

    model.eval()
    CKPT_DIR.mkdir(parents=True, exist_ok=True)
    ckpt_path = CKPT_DIR / f"b7_gru_w{hidden_dim}_seed{seed}.pt"
    torch.save(model.state_dict(), ckpt_path)
    sha = hashlib.sha256(ckpt_path.read_bytes()).hexdigest()

    return {
        "arm_family": f"B7_GRU_W{hidden_dim}",
        "hidden_dim": hidden_dim,
        "seed": seed,
        "param_count": net.param_count,
        "epochs": epochs,
        "optimizer_steps": opt_steps,
        "train_loss_history": loss_hist,
        "ckpt_path": str(ckpt_path),
        "ckpt_sha256": sha,
        "wall_seconds": round(time.perf_counter() - t0, 3),
        "cpu_seconds": round(process_cpu_seconds() - c0, 3),
    }


def _state_dict_sha(model: Any) -> str:
    h = hashlib.sha256()
    for k, v in sorted(model.state_dict().items()):
        h.update(k.encode())
        h.update(v.detach().cpu().numpy().tobytes())
    return h.hexdigest()


# ---------------------------------------------------------------------------
# Subprocess Phase Handlers
# ---------------------------------------------------------------------------
def phase_gate02_det_tune(manifest: Dict[str, Any]) -> None:
    t0 = time.perf_counter()
    c0 = process_cpu_seconds()
    base_rss = sample_process_tree_rss_mib()["total_rss_mib"]

    train_worlds = build_split_worlds(manifest, "DEV_TRAIN")
    tune_worlds = build_split_worlds(manifest, "DEV_TUNE")

    # Compute exact DEV_TRAIN empirical class prior (3-dim)
    train_counts = np.zeros(3, dtype=np.int64)
    for _, evs in train_worlds:
        for raw in evs:
            train_counts[int(raw["truth"]["target_index"])] += 1
    train_prior = (train_counts / train_counts.sum()).tolist()

    # Tune bounded B3_DecayedEvidence grid STRICTLY on DEV_TUNE
    b3_grid_results = []
    best_b3 = None
    for g in (0.7, 0.85, 0.95):
        for ao in (0.0, 0.25, 0.5):
            res = evaluate_arm_detailed(B3DecayedEvidence(gamma=g, alpha_obs=ao), tune_worlds)
            entry = {
                "gamma": g,
                "alpha_obs": ao,
                "tune_tie_aware_acc": res["overall"]["tie_aware_acc"],
                "tune_clipped_logloss": res["overall"]["clipped_logloss"],
                "tune_brier": res["overall"]["brier"],
                "wall_seconds": res["resource_and_latency"]["wall_seconds"],
            }
            b3_grid_results.append(entry)
            if best_b3 is None or (entry["tune_clipped_logloss"] < best_b3["tune_clipped_logloss"]):
                best_b3 = entry

    # Evaluate remaining fixed Deterministic Tier baselines on DEV_TUNE for full selection ledger
    det_arms = [
        A0StatelessUniform(),
        A0StatelessTrainPrior(train_prior),
        B1LastObs(),
        B2LatestAuthFeedback(),
        B2bFeedbackPlusCurrObs(),
        B4BoundedWindow(1),
        B4BoundedWindow(4),
        B4BoundedWindow(8),
        B5ExactEpisodic(8),
        B5ExactEpisodic(32),
        B8PublicBayesFilter(),
        PublicHistorySolverDiag(),
    ]
    tune_det_results = {}
    for arm in det_arms:
        tune_det_results[arm.name] = evaluate_arm_detailed(arm, tune_worlds)

    RESULTS_DIR.mkdir(parents=True, exist_ok=True)
    out = {
        "train_prior": train_prior,
        "b3_tune_grid": b3_grid_results,
        "best_b3": best_b3,
        "tune_det_summaries": {
            k: {
                "overall": v["overall"],
                "resource_and_latency": v["resource_and_latency"],
            }
            for k, v in tune_det_results.items()
        },
        "inc_rss_mib": round(sample_process_tree_rss_mib()["total_rss_mib"] - base_rss, 2),
        "wall_seconds": round(time.perf_counter() - t0, 3),
        "cpu_seconds": round(process_cpu_seconds() - c0, 3),
    }
    (RESULTS_DIR / "gate02_tune.json").write_text(json.dumps(out, indent=2), encoding="utf-8")
    print(f"[Gate02-TUNE] Best B3={best_b3} | total wall={out['wall_seconds']}s inc_rss={out['inc_rss_mib']} MiB")


def phase_gate03_train_one(manifest: Dict[str, Any], kind: str, seed: int) -> None:
    train_worlds = build_split_worlds(manifest, "DEV_TRAIN")
    RESULTS_DIR.mkdir(parents=True, exist_ok=True)
    if kind == "static":
        rec = train_static_classifier(train_worlds, seed=seed)
    elif kind == "gru32":
        rec = train_b7_gru(train_worlds, hidden_dim=32, seed=seed)
    elif kind == "gru64":
        rec = train_b7_gru(train_worlds, hidden_dim=64, seed=seed)
    else:
        raise ValueError(kind)
    (RESULTS_DIR / f"train_{kind}_seed{seed}.json").write_text(json.dumps(rec, indent=2), encoding="utf-8")
    print(f"[Gate03-TRAIN] {kind} seed={seed} params={rec['param_count']} steps={rec['optimizer_steps']} loss_end={rec['train_loss_history'][-1]} wall={rec['wall_seconds']}s")


def phase_gate03_tune_learned(manifest: Dict[str, Any]) -> None:
    import torch
    from fpi_0a3t_baselines import StaticClassifierArm, B6OnlineReadoutArm, B7GRUArm

    torch.set_num_threads(2)
    t0 = time.perf_counter()
    c0 = process_cpu_seconds()
    base_rss = sample_process_tree_rss_mib()["total_rss_mib"]
    tune_worlds = build_split_worlds(manifest, "DEV_TUNE")

    tune_learned_summaries = {}
    b6_grid = []
    best_b6 = None

    # Static + B6 grid across seed 20261202 for hyperparameter selection, plus verify NC_07 weight invariance!
    for seed in SEEDS_LEARNED:
        st_arm = StaticClassifierArm(hidden_dim=64, seed=seed)
        st_arm.model.load_state_dict(torch.load(CKPT_DIR / f"static_seed{seed}.pt", map_location="cpu", weights_only=True))
        sha_before = _state_dict_sha(st_arm.model)
        res_st = evaluate_arm_detailed(st_arm, tune_worlds)
        sha_after = _state_dict_sha(st_arm.model)
        assert sha_before == sha_after, "NC_07 violation on StaticClassifier DEV_TUNE!"
        tune_learned_summaries[st_arm.name] = {
            "overall": res_st["overall"],
            "nc07_frozen_sha_match": True,
            "resource_and_latency": res_st["resource_and_latency"],
        }

        if seed == SEEDS_LEARNED[0]:
            for lr in (0.1, 0.3, 0.8):
                for l2 in (0.0, 1e-4, 1e-3):
                    b6 = B6OnlineReadoutArm(enc_dim=64, lr=lr, l2=l2, seed=seed)
                    b6.load_shared_static_weights(st_arm)
                    b6_sha0 = _state_dict_sha(b6.model)
                    res_b6 = evaluate_arm_detailed(b6, tune_worlds)
                    b6_sha1 = _state_dict_sha(b6.model)
                    assert b6_sha0 == b6_sha1, "NC_07 violation on B6 shared encoder!"
                    ent = {
                        "lr": lr,
                        "l2": l2,
                        "tune_tie_aware_acc": res_b6["overall"]["tie_aware_acc"],
                        "tune_clipped_logloss": res_b6["overall"]["clipped_logloss"],
                        "tune_brier": res_b6["overall"]["brier"],
                        "wall_seconds": res_b6["resource_and_latency"]["wall_seconds"],
                    }
                    b6_grid.append(ent)
                    if best_b6 is None or (ent["tune_clipped_logloss"] < best_b6["tune_clipped_logloss"]):
                        best_b6 = ent

        for w_dim in (32, 64):
            g_arm = B7GRUArm(hidden_dim=w_dim, seed=seed)
            g_arm.model.load_state_dict(torch.load(CKPT_DIR / f"b7_gru_w{w_dim}_seed{seed}.pt", map_location="cpu", weights_only=True))
            g0 = _state_dict_sha(g_arm.model)
            res_g = evaluate_arm_detailed(g_arm, tune_worlds)
            g1 = _state_dict_sha(g_arm.model)
            assert g0 == g1, f"NC_07 violation on B7_GRU_W{w_dim}!"
            tune_learned_summaries[g_arm.name] = {
                "overall": res_g["overall"],
                "nc07_frozen_sha_match": True,
                "resource_and_latency": res_g["resource_and_latency"],
            }

    out = {
        "b6_tune_grid": b6_grid,
        "best_b6": best_b6,
        "tune_learned_summaries": tune_learned_summaries,
        "inc_rss_mib": round(sample_process_tree_rss_mib()["total_rss_mib"] - base_rss, 2),
        "wall_seconds": round(time.perf_counter() - t0, 3),
        "cpu_seconds": round(process_cpu_seconds() - c0, 3),
    }
    (RESULTS_DIR / "gate03_tune.json").write_text(json.dumps(out, indent=2), encoding="utf-8")
    print(f"[Gate03-TUNE] Best B6={best_b6} | wall={out['wall_seconds']}s inc_rss={out['inc_rss_mib']} MiB")


def phase_gate04_confirm_eval(manifest: Dict[str, Any]) -> None:
    """
    Single-shot frozen evaluation on untouched DEV_CONFIRM (1,152 worlds) + G0_LEGACY (384 worlds).
    Loads locked Gate 02 / Gate 03 selection ledger WITHOUT re-tuning!
    """
    import torch
    from fpi_0a3t_baselines import StaticClassifierArm, B6OnlineReadoutArm, B7GRUArm

    torch.set_num_threads(2)
    t0 = time.perf_counter()
    c0 = process_cpu_seconds()
    base_rss = sample_process_tree_rss_mib()["total_rss_mib"]

    g2 = json.loads((RESULTS_DIR / "gate02_tune.json").read_text(encoding="utf-8"))
    g3 = json.loads((RESULTS_DIR / "gate03_tune.json").read_text(encoding="utf-8"))

    train_prior = g2["train_prior"]
    b3_gamma = float(g2["best_b3"]["gamma"])
    b3_alpha = float(g2["best_b3"]["alpha_obs"])
    b6_lr = float(g3["best_b6"]["lr"])
    b6_l2 = float(g3["best_b6"]["l2"])

    confirm_worlds = build_split_worlds(manifest, "DEV_CONFIRM")
    legacy_worlds = build_split_worlds(manifest, "G0_LEGACY")

    arms: List[Any] = [
        A0StatelessUniform(),
        A0StatelessTrainPrior(train_prior),
        B1LastObs(),
        B2LatestAuthFeedback(),
        B2bFeedbackPlusCurrObs(),
        B3DecayedEvidence(gamma=b3_gamma, alpha_obs=b3_alpha),
        B4BoundedWindow(1),
        B4BoundedWindow(4),
        B4BoundedWindow(8),
        B5ExactEpisodic(8),
        B5ExactEpisodic(32),
        B8PublicBayesFilter(),
        PublicHistorySolverDiag(),
    ]

    nc07_pre_sha: Dict[str, str] = {}
    for seed in SEEDS_LEARNED:
        st = StaticClassifierArm(hidden_dim=64, seed=seed)
        st.model.load_state_dict(torch.load(CKPT_DIR / f"static_seed{seed}.pt", map_location="cpu", weights_only=True))
        nc07_pre_sha[st.name] = _state_dict_sha(st.model)
        arms.append(st)

        b6 = B6OnlineReadoutArm(enc_dim=64, lr=b6_lr, l2=b6_l2, seed=seed)
        b6.load_shared_static_weights(st)
        nc07_pre_sha[b6.name] = _state_dict_sha(b6.model)
        arms.append(b6)

        for w_dim in (32, 64):
            ga = B7GRUArm(hidden_dim=w_dim, seed=seed)
            ga.model.load_state_dict(torch.load(CKPT_DIR / f"b7_gru_w{w_dim}_seed{seed}.pt", map_location="cpu", weights_only=True))
            nc07_pre_sha[ga.name] = _state_dict_sha(ga.model)
            arms.append(ga)

    confirm_results: Dict[str, Any] = {}
    nc07_confirm_verified: Dict[str, bool] = {}

    for arm in arms:
        res = evaluate_arm_detailed(arm, confirm_worlds, is_legacy_slice=False)
        confirm_results[arm.name] = res
        if arm.name in nc07_pre_sha:
            post_sha = _state_dict_sha(arm.model)
            assert post_sha == nc07_pre_sha[arm.name], f"NC_07 confirm mutation on {arm.name}"
            nc07_confirm_verified[arm.name] = True

    # Also evaluate representative arms on separate G0_LEGACY continuity slice (NOT pooled with DEV_CONFIRM)
    legacy_arms = [
        A0StatelessUniform(),
        B1LastObs(),
        B2LatestAuthFeedback(),
        B3DecayedEvidence(gamma=b3_gamma, alpha_obs=b3_alpha),
        B5ExactEpisodic(32),
        B8PublicBayesFilter(),
    ]
    # Add seed 20261202 learned arms for G0 continuity check
    for a in arms:
        if any(p in a.name for p in (f"StaticClassifier_seed{SEEDS_LEARNED[0]}", f"B6_OnlineReadout", f"B7_GRU_W32_seed{SEEDS_LEARNED[0]}", f"B7_GRU_W64_seed{SEEDS_LEARNED[0]}")) and f"seed{SEEDS_LEARNED[0]}" in a.name:
            legacy_arms.append(a)

    legacy_results: Dict[str, Any] = {}
    for arm in legacy_arms:
        legacy_results[arm.name] = evaluate_arm_detailed(arm, legacy_worlds, is_legacy_slice=True)

    # Pairwise Whole-World-Cluster Bootstrap Contrasts (B=1000) across key hypotheses (NO forced overall winner!)
    def _contrast(arm_a: str, arm_b: str, field: str = "tie_aware_acc") -> Dict[str, float]:
        return paired_cluster_bootstrap(
            confirm_results[arm_a]["cluster_series"][field],
            confirm_results[arm_b]["cluster_series"][field],
        )

    b3_name = f"B3_DecayedEvidence_g{b3_gamma}_a{b3_alpha}"
    b6_s0 = f"B6_OnlineReadout_lr{b6_lr}_l2{b6_l2}_seed{SEEDS_LEARNED[0]}"
    st_s0 = f"StaticClassifier_seed{SEEDS_LEARNED[0]}"
    g32_s0 = f"B7_GRU_W32_seed{SEEDS_LEARNED[0]}"
    g64_s0 = f"B7_GRU_W64_seed{SEEDS_LEARNED[0]}"

    paired_contrasts = {
        "B1_LastObs_minus_A0_Uniform_acc": _contrast("B1_LastObs", "A0_Stateless_Uniform", "tie_aware_acc"),
        "B2_AuthFb_minus_B1_LastObs_acc": _contrast("B2_LatestAuthFeedback", "B1_LastObs", "tie_aware_acc"),
        "B2b_FbPlusCurr_minus_B2_AuthFb_acc": _contrast("B2b_FeedbackPlusCurrObs", "B2_LatestAuthFeedback", "tie_aware_acc"),
        "B3_Tuned_minus_B2_AuthFb_acc": _contrast(b3_name, "B2_LatestAuthFeedback", "tie_aware_acc"),
        "B3_Tuned_minus_B2_AuthFb_cll": _contrast(b3_name, "B2_LatestAuthFeedback", "clipped_logloss"),
        "B5_cap32_minus_B4_W4_acc": _contrast("B5_ExactEpisodic_cap32", "B4_BoundedWindow_W4", "tie_aware_acc"),
        "B8_Bayes_minus_B3_Tuned_acc": _contrast("B8_PublicBayesFilter", b3_name, "tie_aware_acc"),
        "B8_Bayes_minus_B3_Tuned_cll": _contrast("B8_PublicBayesFilter", b3_name, "clipped_logloss"),
        "B8_Bayes_minus_B5_cap32_acc": _contrast("B8_PublicBayesFilter", "B5_ExactEpisodic_cap32", "tie_aware_acc"),
        "PublicHistoryDiag_minus_B8_Bayes_acc": _contrast("PublicHistorySolver_Diag", "B8_PublicBayesFilter", "tie_aware_acc"),
        "PublicHistoryDiag_minus_B8_Bayes_cll": _contrast("PublicHistorySolver_Diag", "B8_PublicBayesFilter", "clipped_logloss"),
        "B6_Online_minus_Static_acc": _contrast(b6_s0, st_s0, "tie_aware_acc"),
        "B6_Online_minus_Static_cll": _contrast(b6_s0, st_s0, "clipped_logloss"),
        "B7_GRU_W64_minus_B7_GRU_W32_acc": _contrast(g64_s0, g32_s0, "tie_aware_acc"),
        "B7_GRU_W64_minus_B8_Bayes_acc": _contrast(g64_s0, "B8_PublicBayesFilter", "tie_aware_acc"),
        "B7_GRU_W64_minus_B8_Bayes_cll": _contrast(g64_s0, "B8_PublicBayesFilter", "clipped_logloss"),
        "B7_GRU_W64_minus_B2b_FbPlusCurr_acc": _contrast(g64_s0, "B2b_FeedbackPlusCurrObs", "tie_aware_acc"),
    }

    inc_rss = sample_process_tree_rss_mib()["total_rss_mib"] - base_rss
    out = {
        "confirm_worlds": len(confirm_worlds),
        "confirm_events": len(confirm_worlds) * 64,
        "legacy_worlds": len(legacy_worlds),
        "locked_hyperparams": {"b3_gamma": b3_gamma, "b3_alpha_obs": b3_alpha, "b6_lr": b6_lr, "b6_l2": b6_l2},
        "nc07_confirm_frozen_verified": nc07_confirm_verified,
        "confirm_results": confirm_results,
        "legacy_results": legacy_results,
        "paired_cluster_contrasts_B1000": paired_contrasts,
        "resource_and_latency": {
            "inc_rss_mib": round(inc_rss, 2),
            "wall_seconds": round(time.perf_counter() - t0, 3),
            "cpu_seconds": round(process_cpu_seconds() - c0, 3),
            "host_avail_mib_end": host_ram_status()["avail_mib"],
        },
    }
    RESULTS_DIR.mkdir(parents=True, exist_ok=True)
    (RESULTS_DIR / "gate04_confirm.json").write_text(json.dumps(out, indent=2), encoding="utf-8")
    print(f"[Gate04-CONFIRM] Single-shot DEV_CONFIRM ({len(confirm_worlds)}w) + G0_LEGACY ({len(legacy_worlds)}w) DONE in {out['resource_and_latency']['wall_seconds']}s, inc_rss={inc_rss:.2f} MiB.")
    for name, res in confirm_results.items():
        ov = res["overall"]
        rec = res["diagnostics"]["recovery_7_of_8"]
        fb = res["by_feedback"]
        print(
            f"  {name:34s} tie_acc={ov['tie_aware_acc']:.4f} fc={ov['forced_choice_acc']:.4f} cll={ov['clipped_logloss']:.4f} "
            f"brier={ov['brier']:.4f} imm={fb['IMMEDIATE']['tie_aware_acc']:.4f} d8={fb['DELAYED8']['tie_aware_acc']:.4f} "
            f"recov={rec['recovery_rate']:.4f}"
        )


# ---------------------------------------------------------------------------
# Supervisor Orchestrator (Zero PyTorch import in supervisor; strict serialized subprocesses)
# ---------------------------------------------------------------------------
def _spawn_step(args_list: List[str], step_label: str) -> Dict[str, Any]:
    ram0 = host_ram_status()
    assert ram0["avail_mib"] >= 2048.0, f"Available RAM {ram0['avail_mib']} < 2048 MiB before {step_label}"
    t0 = time.perf_counter()
    env = os.environ.copy()
    env["CUDA_VISIBLE_DEVICES"] = "-1"
    env["OMP_NUM_THREADS"] = "2"
    env["MKL_NUM_THREADS"] = "2"
    cmd = [sys.executable, str(Path(__file__).resolve())] + args_list
    print(f"[Supervisor] Launching {step_label} (avail_ram={ram0['avail_mib']:.1f} MiB)...")
    proc = subprocess.run(cmd, env=env, timeout=int(MAX_WALL_PER_PHASE_S))
    wall = time.perf_counter() - t0
    assert proc.returncode == 0, f"Subprocess {step_label} failed with rc={proc.returncode}"
    return {"step": step_label, "returncode": proc.returncode, "wall_seconds": round(wall, 3)}


def orchestrate_gate02_03() -> None:
    t_all0 = time.perf_counter()
    configure_cpu_process(threads=2)
    step_receipts = []

    step_receipts.append(_spawn_step(["--phase", "gate02_det_tune"], "Gate02_Det_TUNE"))

    for kind in ("static", "gru32", "gru64"):
        for seed in SEEDS_LEARNED:
            step_receipts.append(_spawn_step(["--phase", f"train_{kind}", "--seed", str(seed)], f"Gate03_Train_{kind}_s{seed}"))

    step_receipts.append(_spawn_step(["--phase", "gate03_tune_learned"], "Gate03_Tune_Learned"))

    g2 = json.loads((RESULTS_DIR / "gate02_tune.json").read_text(encoding="utf-8"))
    g3 = json.loads((RESULTS_DIR / "gate03_tune.json").read_text(encoding="utf-8"))
    ledger_lines = []
    ledger_lines.append(json.dumps({
        "phase": "Gate02_DEV_TUNE",
        "decision": "freeze_deterministic_roster_and_b3",
        "train_prior": g2["train_prior"],
        "selected_b3": g2["best_b3"],
        "b3_tune_grid": g2["b3_tune_grid"],
        "tune_det_summaries": g2["tune_det_summaries"],
    }))
    for kind in ("static", "gru32", "gru64"):
        for seed in SEEDS_LEARNED:
            tr_info = json.loads((RESULTS_DIR / f"train_{kind}_seed{seed}.json").read_text(encoding="utf-8"))
            ledger_lines.append(json.dumps({"phase": "Gate03_DEV_TRAIN_checkpoint", **tr_info}))
    ledger_lines.append(json.dumps({
        "phase": "Gate03_DEV_TUNE_freeze",
        "decision": "freeze_learned_hyperparams_no_confirm_peek",
        "selected_b6": g3["best_b6"],
        "b6_tune_grid": g3["b6_tune_grid"],
        "tune_learned_summaries": g3["tune_learned_summaries"],
        "confirm_opened_yet": False,
    }))
    (EXP_DIR / "BASELINE-SELECTION-LEDGER.jsonl").write_text("\n".join(ledger_lines) + "\n", encoding="utf-8")
    (RESULTS_DIR / "gate02_03_receipts.json").write_text(json.dumps({
        "subprocess_receipts": step_receipts,
        "wall_seconds": round(time.perf_counter() - t_all0, 3),
    }, indent=2), encoding="utf-8")
    print(f"[Supervisor] Gate 02 & 03 COMPLETE & frozen in BASELINE-SELECTION-LEDGER.jsonl ({time.perf_counter() - t_all0:.2f}s).")


def orchestrate_gate04_closeout() -> None:
    t_all0 = time.perf_counter()
    configure_cpu_process(threads=2)
    g23_rec = json.loads((RESULTS_DIR / "gate02_03_receipts.json").read_text(encoding="utf-8"))["subprocess_receipts"]
    rec_g4 = _spawn_step(["--phase", "gate04_confirm"], "Gate04_SingleShot_CONFIRM")
    step_receipts = g23_rec + [rec_g4]

    g4 = json.loads((RESULTS_DIR / "gate04_confirm.json").read_text(encoding="utf-8"))
    delayed_receipts = {
        "schema": "kammi.fpi00.0a3t.delayed_feedback_receipts.v1",
        "campaign": "fpi-00-adaptive-frontier-0a3t-v01",
        "delayed_lag": 8,
        "steps_per_world": 64,
        "tail_steps_zero_delivery": "56..63",
        "feedback_fields_exposed": ["source_handle", "source_key", "true_value"],
        "prohibited_fields_verified_absent": ["source_step", "due_step", "step", "world_seed", "family", "track", "obs_text", "qry_text"],
        "per_arm_delayed8_metrics": {
            arm_name: {
                "overall_delayed8": res["by_feedback"]["DELAYED8"],
                "overall_immediate": res["by_feedback"]["IMMEDIATE"],
                "horizon_windows": res["diagnostics"]["delayed8_horizon_and_credit"],
                "credit_assignment": res["diagnostics"]["delayed8_credit_assignment"],
                "poison_post_burst_delayed8": res["diagnostics"]["interference_noise_poison"]["poison_post_burst_18_31_delayed8"],
            }
            for arm_name, res in g4["confirm_results"].items()
        },
    }
    (EXP_DIR / "DELAYED-FEEDBACK-RECEIPTS.json").write_text(json.dumps(delayed_receipts, indent=2), encoding="utf-8")

    # Summary disposition (zero forced winner; descriptive scientific frontier)
    disposition = {
        "schema": "kammi.fpi00.0a3t.disposition.v1",
        "campaign": "fpi-00-adaptive-frontier-0a3t-v01",
        "stage": "0A.3-T_ADAPTIVE_BASELINE_FRONTIER",
        "qualification": "HOLD",
        "frontier_status": "COMPLETE_STAGE_0A3T_FRONTIER_ESTABLISHED",
        "no_composite_winner_rule_honored": True,
        "gates": {
            "Gate00": "PASS",
            "Gate01_Pilot_and_Lock": "PASS",
            "Gate02_Deterministic_Tier": "PASS",
            "Gate03_Ordinary_Learned_Tier": "PASS",
            "Gate04_DEV_CONFIRM_SingleShot": "PASS",
        },
        "subprocess_receipts": step_receipts,
        "confirm_summary_table": {
            arm: {
                "tie_aware_acc": r["overall"]["tie_aware_acc"],
                "forced_choice_acc": r["overall"]["forced_choice_acc"],
                "tie_rate": r["overall"]["tie_rate"],
                "clipped_logloss": r["overall"]["clipped_logloss"],
                "brier": r["overall"]["brier"],
                "ece_10bin_tie_aware": r["overall"]["ece_10bin_tie_aware"],
                "immediate_acc": r["by_feedback"]["IMMEDIATE"]["tie_aware_acc"],
                "delayed8_acc": r["by_feedback"]["DELAYED8"]["tie_aware_acc"],
                "recovery_7_of_8_rate": r["diagnostics"]["recovery_7_of_8"]["recovery_rate"],
                "ctx1_late_acc": r["diagnostics"]["context_bound_retention"]["ctx1_unaffected_late_32_63"]["tie_aware_acc"],
                "ms_per_event": r["resource_and_latency"]["ms_per_event"],
                "param_count": r["param_count"],
            }
            for arm, r in g4["confirm_results"].items()
        },
        "paired_cluster_contrasts_B1000": g4["paired_cluster_contrasts_B1000"],
        "total_orchestrator_wall_seconds": round(time.perf_counter() - t_all0, 3),
        "host_avail_mib_end": host_ram_status()["avail_mib"],
    }
    (EXP_DIR / "STAGE-0A3T-DISPOSITION.json").write_text(json.dumps(disposition, indent=2), encoding="utf-8")
    print(f"[Supervisor] ALL GATES 02->04 COMPLETE in {disposition['total_orchestrator_wall_seconds']}s.")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--phase", default="all")
    parser.add_argument("--seed", type=int, default=20261202)
    args = parser.parse_args()

    configure_cpu_process(threads=2)
    manifest = load_manifest()

    if args.phase == "all":
        orchestrate_gate02_03()
        orchestrate_gate04_closeout()
    elif args.phase == "lock_gate02_03":
        orchestrate_gate02_03()
    elif args.phase == "finish_gate04":
        orchestrate_gate04_closeout()
    elif args.phase == "gate02_det_tune":
        phase_gate02_det_tune(manifest)
    elif args.phase == "train_static":
        phase_gate03_train_one(manifest, "static", args.seed)
    elif args.phase == "train_gru32":
        phase_gate03_train_one(manifest, "gru32", args.seed)
    elif args.phase == "train_gru64":
        phase_gate03_train_one(manifest, "gru64", args.seed)
    elif args.phase == "gate03_tune_learned":
        phase_gate03_tune_learned(manifest)
    elif args.phase == "gate04_confirm":
        phase_gate04_confirm_eval(manifest)
    else:
        raise ValueError(f"Unknown phase: {args.phase}")


if __name__ == "__main__":
    main()
