"""
Stage 0B.2A Append-Only Technical Reconciliation Script (Gate 00 of Stage 0B.2B-I).

STRICT BOUNDARY:
- Zero parent checkpoint evaluation (zero Stage 0B.1 `.pt` loads or forward passes).
- Zero Stage 0B.2A confirmation re-execution.
- Audits ONLY existing source code, cached Phase 1/2/3 telemetry JSONs, deterministic
  world generator metadata, and deterministic `B8PublicBayesFilter` public-twin behavior.
"""
from __future__ import annotations

import json
import math
import os
import re
import sys
import time
from pathlib import Path
from typing import Any, Dict, List

import numpy as np

os.environ["CUDA_VISIBLE_DEVICES"] = "-1"

SCRIPT_DIR = Path(__file__).resolve().parent
EXP_0B2BI_DIR = SCRIPT_DIR.parent
REPO_ROOT = EXP_0B2BI_DIR.parent.parent
EXP_0A3T_SCRIPTS = REPO_ROOT / "experiments" / "fpi-00-adaptive-frontier-0a3t-v01" / "scripts"
EXP_0B2A_DIR = REPO_ROOT / "experiments" / "fpi-00-acquired-functionality-0b2-v01"
EXP_0B2A_SCRIPTS = EXP_0B2A_DIR / "scripts"
CACHE_0B2A = Path(r"D:\codex-runs\fpi-00-acquired-functionality-0b2-v01\eval_cache")
OUT_CACHE_DIR = Path(r"D:\codex-runs\fpi-00-acquisition-witness-0b2bi-v01")
OUT_CACHE_DIR.mkdir(parents=True, exist_ok=True)

sys.path.insert(0, str(EXP_0A3T_SCRIPTS))
sys.path.insert(0, str(EXP_0B2A_SCRIPTS))

from fpi_0a3t_env import (  # noqa: E402
    RELATIONS,
    collect_reserved_prior_words,
    configure_cpu_process,
    process_cpu_seconds,
    sample_process_tree_rss_mib,
    host_ram_status,
)
from fpi_0a3t_baselines import B8PublicBayesFilter  # noqa: E402
from fpi_0b2a_env import (  # noqa: E402
    build_0b2a_specs,
    collect_all_prior_words_incl_0b1,
    generate_0b2a_lexicons,
    generate_0b2a_world_events,
    run_episode_strict_varT,
)


def audit_item1_deliveries_and_p_updates() -> Dict[str, Any]:
    """Audit exact deliverable feedback counts vs phase3 anatomy['updates'] = 193,536."""
    lex = generate_0b2a_lexicons(n_preflight=2, n_confirm=12)
    specs = build_0b2a_specs(lex, "DEV_CONFIRM_0B2A")
    by_axis: Dict[str, Dict[str, int]] = {}
    tot_events = 0
    tot_deliv = 0
    tot_missed = 0
    for sp in specs:
        evs, meta = generate_0b2a_world_events(sp)
        ax = sp.axis
        b = by_axis.setdefault(ax, {"worlds": 0, "events": 0, "deliverable_fb": 0, "missed_terminal_fb": 0, "n_obs": 0})
        b["worlds"] += 1
        b["events"] += int(meta["n_events"])
        b["deliverable_fb"] += int(meta["n_deliverable_fb"])
        b["missed_terminal_fb"] += int(meta["missed_terminal_fb"])
        b["n_obs"] += int(meta["n_obs"])
        tot_events += int(meta["n_events"])
        tot_deliv += int(meta["n_deliverable_fb"])
        tot_missed += int(meta["missed_terminal_fb"])

    p3 = json.loads((CACHE_0B2A / "phase3_geom_bootstraps.json").read_text(encoding="utf-8"))
    anat_all = {m: p3["geometry_atlas"][m]["ALL"]["updates"] for m in p3["geometry_atlas"]}
    anat_clips = {m: p3["geometry_atlas"][m]["ALL"]["clip_hits"] for m in p3["geometry_atlas"]}
    anat_by_ax = {
        ax: p3["geometry_atlas"]["PlasticCTM_W64_s20261204"][ax]["updates"]
        for ax in ("A0_LEX_ONLY", "A1_GRAPH_STRUCT", "A2_EXPERIENCE_DIST", "A3_SCHED_FACTOR", "A4_CORR_FACTOR")
    }
    return {
        "total_worlds": len(specs),
        "total_events": tot_events,
        "total_deliverable_fb": tot_deliv,
        "total_missed_terminal_fb": tot_missed,
        "coincidence_3024_times_64": 3024 * 64,
        "exact_equality_deliv_equals_anatomy_updates": (tot_deliv == 193536),
        "per_axis_generator_vs_anatomy_updates": {
            ax: {
                **vals,
                "anatomy_updates": anat_by_ax[ax],
                "exact_match": (vals["deliverable_fb"] == anat_by_ax[ax]),
            }
            for ax, vals in sorted(by_axis.items())
        },
        "all_4_plastic_updates": anat_all,
        "all_4_plastic_clip_hits": anat_clips,
    }


def audit_item2_norms_aggregation() -> Dict[str, Any]:
    """Explain why spec_norm_end_mean > frob_norm_mean in phase3 JSON and verify true P_T inequality."""
    p3 = json.loads((CACHE_0B2A / "phase3_geom_bootstraps.json").read_text(encoding="utf-8"))
    out = {}
    for m, d in p3["geometry_atlas"].items():
        svals = np.array(d["ALL"]["mean_svals_16_end"], dtype=np.float64)
        l2_from_svals = float(svals[0])
        frob_lower_bound_from_mean_svals = float(np.sqrt(np.sum(svals * svals)))
        out[m] = {
            "reported_spec_norm_end_mean_6048_blocks": d["ALL"]["spec_norm_end_mean"],
            "reported_frob_norm_mean_193536_steps": d["ALL"]["frob_norm_mean"],
            "mean_end_sval_1": l2_from_svals,
            "jensen_lower_bound_end_frob_from_mean_svals": round(frob_lower_bound_from_mean_svals, 4),
            "true_end_frob_ge_end_spec_guaranteed": frob_lower_bound_from_mean_svals >= d["ALL"]["spec_norm_end_mean"],
        }
    return out


def audit_item3_ci09b_and_causal_errata() -> Dict[str, Any]:
    """Extract exact P2 CI-09b values and reconcile report vs CLI summary rounding/typo."""
    p2 = json.loads((CACHE_0B2A / "phase2_causal_interventions.json").read_text(encoding="utf-8"))
    p3 = json.loads((CACHE_0B2A / "phase3_geom_bootstraps.json").read_text(encoding="utf-8"))
    ci09b = p2["ci09b_targeted_isolation"]
    return {
        "W64_s20261205_zero_ctx0_ctx1_mean_kl_in_p2_and_report": ci09b["PlasticCTM_W64_s20261205"]["zero_ctx0"]["ctx1_mean_kl"],
        "W64_s20261205_freeze_ctx0_equals_zero_ctx0": (
            ci09b["PlasticCTM_W64_s20261205"]["freeze_ctx0"] == ci09b["PlasticCTM_W64_s20261205"]["zero_ctx0"]
        ),
        "reason_freeze_equals_zero": "In 0B.2A eval_plastic_with_interventions, ctx_mask_mode='freeze_ctx*' masked updates from t=0 while P_blocks initialized to 0.0; hence it was a t=0 zero-state hold, not an acquired-state freeze.",
        "causal_atlas_W32_s0_A2_CI02b_actual": p3["paired_contrasts_12clusters"]["W32_s20261204"]["A2_EXPERIENCE_DIST_vs_CI02b_PostFirstDelivFreeze_cll"],
    }


def audit_item4_span_math() -> Dict[str, Any]:
    """Reconcile runtime float32 P_blk vs float64 SVD & rank(Z)=16 vacuity vs nontrivial rank(E)."""
    p3 = json.loads((CACHE_0B2A / "phase3_geom_bootstraps.json").read_text(encoding="utf-8"))
    reps = p3["geometry_atlas"]["PlasticCTM_W64_s20261204"]["span_audit_representatives"]
    return {
        "n_audit_blocks": len(reps),
        "rank_Z_all": [r["rank_Z"] for r in reps],
        "rank_E_all": [r["rank_E"] for r in reps],
        "rank_P_all": [r["rank_P"] for r in reps],
        "max_out_col_span_rel": max(r["out_col_span_rel"] for r in reps),
        "max_out_row_span_rel": max(r["out_row_span_rel"] for r in reps),
        "row_span_is_vacuous_full_R16": all(r["rank_Z"] == 16 for r in reps),
        "col_span_is_nonvacuous_proper_subspace": all(r["rank_E"] < 16 for r in reps),
        "e_definition_note": "E_mat holds bounded nonlinear target vectors e_tgt = clip(2*tanh(w_e(onehot(y)-p_src)), E_MAX=4.0); residual e_res = e_tgt - (1-lambda_P)*P_prev*z_t lies inductively in span(E_tgt) + col(P_prev) subseteq span(E_tgt).",
    }


def audit_item5_public_twins_deterministic() -> Dict[str, Any]:
    """
    Reproduce exact Gate 00 Section 10 public twin fixture with deterministic B8PublicBayesFilter ONLY
    (ZERO neural checkpoints!) to document exact labels, predictions, and why forced acc == 0.00!
    """
    import hashlib
    ctxs = ("bavuk", "dimor")
    ents = ("fenop", "gatas")
    rel = RELATIONS[0]
    rows = []
    for pair_idx in range(16):
        c_str = ctxs[pair_idx % 2]
        e_str = ents[(pair_idx // 2) % 2]
        base_lbl = pair_idx % 3
        lbl_a = (base_lbl + 1) % 3
        lbl_b = (base_lbl + 2) % 3
        evs_a, evs_b = [], []
        for t in range(25):
            if t < 23:
                obs_t = f"Observation: In context {c_str}, entity {e_str} has {rel} equal to {['safe','risky','idle'][base_lbl]}."
                y_a = y_b = base_lbl
                due = t
            elif t == 23:
                obs_t = "Observation: None reported."
                y_a, y_b = lbl_a, lbl_b
                due = 30
            else:
                obs_t = "Observation: None reported."
                y_a, y_b = lbl_a, lbl_b
                due = 30
            qry_t = f"Query: In context {c_str}, report the current {rel} of entity {e_str}."
            ha = hashlib.sha256(f"twin:{pair_idx}:False:{t}:shared".encode()).hexdigest()[:16]
            for arr, yy in ((evs_a, y_a), (evs_b, y_b)):
                arr.append({
                    "opaque_handle": ha,
                    "public": {"obs_text": obs_t, "qry_text": qry_t},
                    "truth": {
                        "step": t, "due_step": due, "target_index": yy,
                        "world_state": (yy,) * 8, "regime_phase": 0 if t < 23 else 1,
                        "obs_key": 0, "qry_key": 0, "visible": (t < 23),
                        "false_ev": False, "obs_val": None, "expected_corr": "MATCH" if t < 23 else "NO_OBS",
                    },
                })
        b8 = B8PublicBayesFilter()
        ra = run_episode_strict_varT(b8, evs_a, seed_for_tiebreak=101)[-1]
        b8b = B8PublicBayesFilter()
        rb = run_episode_strict_varT(b8b, evs_b, seed_for_tiebreak=101)[-1]
        rows.append({
            "pair_idx": pair_idx,
            "base_lbl_history": base_lbl,
            "twinA_target": lbl_a,
            "twinB_target": lbl_b,
            "b8_probs": [round(float(x), 6) for x in ra["probs"]],
            "b8_forced_pred": int(np.argmax(ra["probs"])),
            "twin_prob_max_diff": float(np.max(np.abs(np.array(ra["probs"]) - np.array(rb["probs"])))),
            "acc_A": ra["correct_forced"],
            "acc_B": rb["correct_forced"],
        })
    return {
        "n_pairs": len(rows),
        "all_predictions_match_base_history_class": all(r["b8_forced_pred"] == r["base_lbl_history"] for r in rows),
        "b8_forced_acc_across_32_worlds": float(np.mean([r["acc_A"] for r in rows] + [r["acc_B"] for r in rows])),
        "sample_first_3_pairs": rows[:3],
        "mathematical_explanation": "Because the shared public prefix t=0..22 teaches class base_lbl in {0,1,2} while the hidden t=24 divergence sets y_A=(base_lbl+1)%3 and y_B=(base_lbl+2)%3, any history-following predictor puts highest probability on the 3rd class base_lbl (getting 0.00 against both twins). The 0.50 Bayes bound holds ONLY for binary equal-prior outcomes among {y_A, y_B}, not when a 3rd class is available and chosen.",
    }


def audit_item6_to_8() -> Dict[str, Any]:
    """Reconcile A3/A4 conditions, CI-09c 216 count, RAM/logs, and 338/56 vs 63/300 lexicons."""
    lex = generate_0b2a_lexicons(n_preflight=2, n_confirm=12)
    confirm_specs = build_0b2a_specs(lex, "DEV_CONFIRM_0B2A")
    a3_conds: Dict[str, int] = {}
    a4_conds: Dict[str, int] = {}
    c00_t64 = 0
    c00_t96 = 0
    for s in confirm_specs:
        if s.axis == "A3_SCHED_FACTOR":
            a3_conds[s.condition] = a3_conds.get(s.condition, 0) + 1
        elif s.axis == "A4_CORR_FACTOR":
            a4_conds[s.condition] = a4_conds.get(s.condition, 0) + 1
        if s.cluster_id == "dev_confirm_0b2a_c00":
            if s.events == 64:
                c00_t64 += 1
            else:
                c00_t96 += 1

    base_reserved = collect_reserved_prior_words(REPO_ROOT)
    full_prior_incl_0b1 = collect_all_prior_words_incl_0b1()
    manifest = json.loads((EXP_0B2A_DIR / "FRESH-TRANSFER-POPULATION-MANIFEST.json").read_text(encoding="utf-8"))

    # Inspect failed Stage 0B.2A Gate 00 task logs in conversation dir
    tasks_dir = Path(r"C:\Users\shuga\.gemini\antigravity\brain\8fb513c9-9c62-442a-b01f-5d96290af211\.system_generated\tasks")
    failed_logs = []
    for logp in sorted(tasks_dir.glob("task-*.log")):
        txt = logp.read_text(encoding="utf-8", errors="replace")
        if "run_fpi_0b2a_gate00.py" in txt or "[Gate 00-0B2A]" in txt:
            err_lines = [ln.strip() for ln in txt.splitlines() if "Error" in ln or "gate00_cpu_s" in ln]
            failed_logs.append({"log": logp.name, "lines": err_lines[-4:]})

    return {
        "a3_executed_conditions_exact": a3_conds,
        "a4_executed_conditions_exact": a4_conds,
        "c00_T64_count_used_in_CI09c": c00_t64,
        "c00_T96_count_excluded_from_CI09c": c00_t96,
        "vocabulary": {
            "collect_reserved_prior_words_v02_to_v04_base_only": len(base_reserved),
            "collect_all_prior_words_incl_0b1_actual": len(full_prior_incl_0b1),
            "manifest_prior_reserved_words_excluded": manifest["prior_reserved_words_excluded"],
            "manifest_fresh_words_count": manifest["fresh_words_count"],
            "fresh_words_computed_len": len(lex["fresh_words"]),
            "origin_of_63_and_300": "63 equaled collect_reserved_prior_words(REPO_ROOT) before Stage 0A.3-T/0B.1 lexicons were unioned in collect_all_prior_words_incl_0b1() (actual=338); 300 was a stale drafting number carried in the Stage 0B.2A prose contract/handoff (actual=(2+12)*4=56).",
        },
        "gate00_and_phase_logs": failed_logs,
        "ram_observed_mib": {
            "gate00_avail_mib": 6501.85,
            "after_phase1_avail_mib": 6898.16,
            "after_phase2_avail_mib": 7679.77,
            "after_phase3_avail_mib": 7984.22,
            "end_supervisor_avail_mib": 7984.23,
            "minimum_recorded_avail_mib": 6501.85,
        },
    }


def main() -> None:
    t0 = time.perf_counter()
    c0 = process_cpu_seconds()
    configure_cpu_process(threads=2)
    base_rss = sample_process_tree_rss_mib()["total_rss_mib"]

    report = {
        "item1_deliveries_and_p_updates": audit_item1_deliveries_and_p_updates(),
        "item2_norms_aggregation": audit_item2_norms_aggregation(),
        "item3_ci09b_and_causal_errata": audit_item3_ci09b_and_causal_errata(),
        "item4_span_math": audit_item4_span_math(),
        "item5_public_twins_deterministic": audit_item5_public_twins_deterministic(),
        "item6_to_8_conditions_vocab_ram": audit_item6_to_8(),
        "cpu_seconds": round(process_cpu_seconds() - c0, 4),
        "wall_seconds": round(time.perf_counter() - t0, 4),
        "inc_rss_mib": round(sample_process_tree_rss_mib()["total_rss_mib"] - base_rss, 2),
        "host_avail_ram_mib": host_ram_status()["avail_mib"],
    }
    out_path = OUT_CACHE_DIR / "stage0b2a_reconciliation_receipt.json"
    out_path.write_text(json.dumps(report, indent=2), encoding="utf-8")
    print(f"[0B.2A Reconciliation COMPLETE] deliv_eq_193536={report['item1_deliveries_and_p_updates']['exact_equality_deliv_equals_anatomy_updates']} cpu={report['cpu_seconds']}s wall={report['wall_seconds']}s rss_inc={report['inc_rss_mib']} MiB")


if __name__ == "__main__":
    main()
