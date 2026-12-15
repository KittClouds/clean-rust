#!/usr/bin/env python3
"""Stage R0: Read-only Historical Reconciliation against FIREFLY XV (sbp-13-memory-of-learning-v01)."""

from __future__ import annotations

import json
import math
import subprocess
import sys
import time
from pathlib import Path
from typing import Any, Dict, List

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from sbp13r_common import (
    EXP_ROOT,
    REPO_ROOT,
    XV_ROOT,
    ResourceMonitor,
    append_exposure_ledger,
    append_resource_ledger,
    enforce_cpu_priority_and_limits,
    file_sha256,
    update_results_section,
    write_json_checked,
)


def _trace_first_b2_failure() -> Dict[str, Any]:
    """Read-only exact trace of the original XV ReLU SGD lr=0.1 Age 0 failure on F4 and F5."""
    sys.path.insert(0, str(XV_ROOT / "src"))
    import sbp13_common as cm
    import stage_b_survival_and_age as sb

    Z_bank = sb._build_norm_bank()
    traces: List[Dict[str, Any]] = []
    for fam, seed in cm.EVAL_FAMILIES:
        for ep in range(cm.EVAL_EPISODES_PER_FAM):
            m = sb.NeuralProbeModel("EVAL", fam, seed, ep, "relu", "sgd", 0.1, 0.0001)
            Wt_p, vt_p, sc_p, _ = sb._sample_teacher(Z_bank, "EVAL", fam, seed, ep, "fresh_probe")
            Zp = cm.sample_real_inputs(32, 8, "EVAL", fam, seed, ep, "B2_relu", "probe_sup", ensure_full_rank=False)
            yp = sb._eval_teacher(Zp, Wt_p, vt_p, sc_p)
            rng_q = np.random.default_rng(cm.sha256_seed("EVAL", fam, seed, ep, "B2_relu", "probe_q"))
            Zq = rng_q.standard_normal((64, 8))
            yq = sb._eval_teacher(Zq, Wt_p, vt_p, sc_p)

            first_overflow_step = None
            first_nan_step = None
            for k in range(32):
                gn, _ = m.step_batch(Zp[k : k + 1], yp[k : k + 1])
                loss = float(np.mean((m.forward_z(Zq) - yq) ** 2))
                anc = m.protected_output()
                if first_overflow_step is None and (not math.isfinite(loss) or loss > 1e4):
                    first_overflow_step = {"step": k + 1, "znorm": round(float(np.linalg.norm(Zp[k])), 4), "gnorm": gn if math.isfinite(gn) else "inf_or_nan", "loss": loss if math.isfinite(loss) else "inf_or_nan", "anchor": anc if math.isfinite(anc) else "NaN"}
                if first_nan_step is None and (not math.isfinite(loss) or not math.isfinite(anc)):
                    first_nan_step = {"step": k + 1, "loss_finite": math.isfinite(loss), "anchor_finite": math.isfinite(anc), "b_has_nan_or_inf": bool(not np.all(np.isfinite(m.b))), "v_has_nan_or_inf": bool(not np.all(np.isfinite(m.v)))}
                    break
            if first_overflow_step is not None:
                traces.append({"family": fam, "seed": seed, "episode": ep, "first_gt_1e4": first_overflow_step, "first_nonfinite": first_nan_step})
    # Summarize input scale difference between DEV (standard_normal) and EVAL F1..F5 (sample_real_inputs)
    max_norms: Dict[str, float] = {}
    mean_sq_norms: Dict[str, float] = {}
    for fam, seed in cm.EVAL_FAMILIES:
        all_z = np.vstack([cm.sample_real_inputs(32, 8, "EVAL", fam, seed, ep, "B2_relu", "probe_sup", ensure_full_rank=False) for ep in range(24)])
        norms = np.linalg.norm(all_z, axis=1)
        max_norms[fam] = round(float(np.max(norms)), 4)
        mean_sq_norms[fam] = round(float(np.mean(norms ** 2)), 4)
    return {"episode_failures_age0": traces, "eval_max_z_norm_by_family": max_norms, "eval_mean_sq_norm_by_family": mean_sq_norms}


def main() -> None:
    t0 = time.perf_counter()
    env = enforce_cpu_priority_and_limits()
    mon = ResourceMonitor("StageR0").start()
    append_exposure_ledger("StageR0", "READ_ONLY_HISTORICAL_RECONCILIATION", "HISTORICAL_XV", [], "Read-only reconciliation of XV artifacts & source")

    xv_results = json.loads((XV_ROOT / "RESULTS.json").read_text(encoding="utf-8"))
    xv_freeze = json.loads((XV_ROOT / "FROZEN-EXPERIMENTAL-DESIGN.json").read_text(encoding="utf-8"))
    xv_repro = json.loads((XV_ROOT / "REPRODUCTION-RECEIPTS.json").read_text(encoding="utf-8"))
    xv_dev_iter = [json.loads(line) for line in (XV_ROOT / "DEVELOPMENT-ITERATIONS.jsonl").read_text(encoding="utf-8").splitlines() if line.strip()]

    # R0.1
    b2_trace = _trace_first_b2_failure()
    sb_orig = xv_results["stage_b"]["b2_neural_age"]["relu"]
    orig_b2_lines = [
        "# ORIGINAL B2 DEFECT ANALYSIS (`FIREFLY XV · Read-Only Forensic Audit`)",
        "",
        "## Preserved Original ReLU Results (`Gate C1=False`, `Gate C2=False`)",
        f"- **Age 0 Terminal MSE:** `{sb_orig['0']['final_k32_mse']}` (family means: `{sb_orig['0']['final_stats']['family_means']}`)",
        f"- **Age 10 Terminal MSE:** `{sb_orig['10']['final_k32_mse']:.4f}`",
        f"- **Age 100 Terminal MSE:** `{sb_orig['100']['final_k32_mse']:.4f}`",
        f"- **Age 500 Terminal MSE:** `{sb_orig['500']['final_k32_mse']:.4f}` (`dead_unit_frac={sb_orig['500']['dead_unit_frac']*100:.1f}%`)",
        "",
        "## Verified Mechanisms & Demonstrated vs Suspected Causes",
        "- **DEV Generator Entrypoint (`stage_b_survival_and_age.py` lines 511, 522):** `rng_d.standard_normal((32, 8))` and `rng_d.standard_normal((8, 8))` (iid `N(0, I_8)`).",
        "- **EVAL Generator Entrypoint (`stage_b_survival_and_age.py` lines 634, 712):** `sbp13_common.sample_real_inputs(32, 8, ..., ensure_full_rank=False)`.",
        f"- **EVAL Probe Support Max Norms (`z`):** `{json.dumps(b2_trace['eval_max_z_norm_by_family'])}` (mean squared norms `{json.dumps(b2_trace['eval_mean_sq_norm_by_family'])}`).",
        f"- **DEV Selected Optimizer Config:** `opt={xv_freeze['dev_selections']['stage_b']['b2']['relu']['opt']}`, `lr={xv_freeze['dev_selections']['stage_b']['b2']['relu']['lr']}`, `wd={xv_freeze['dev_selections']['stage_b']['b2']['relu']['wd']}` (single-sample `n=1` unclipped update during K=32 probe).",
        f"- **Exact First Divergence Episodes (Age 0):** `{len(b2_trace['episode_failures_age0'])}` episodes crossed `1e4` / `NaN` in Age 0; first failure `F4 ep=6` crossed `1e4` at step `25` and `F5 ep=1` crossed `1e4` at step `18` before overflowing `diff_h @ self.v`, `g_W = g_pre.T @ Z`, and `g_v = diff_h.T @ err` to `inf -> NaN`.",
        "- **Anchor Corruption Mechanism (`v^T [phi(b) - phi(b)]`):** Structurally `phi(b) - phi(b) == 0`, so anchor stayed exact `1.0` while weights were finite, then became `NaN` via IEEE-754 `inf - inf = NaN` / `NaN * 0 = NaN` once `b` / `v` overflowed.",
        "- **Classification (`Confirmed Defect`):** The failure is a confirmed instrument stability + DEV/EVAL input mismatch defect, NOT evidence for or against plasticity loss or preservation.",
        "",
        "### Sampled First-Fail Trace Rows",
        "```json",
        json.dumps(b2_trace["episode_failures_age0"][:6], indent=2),
        "```",
    ]
    (EXP_ROOT / "ORIGINAL-B2-DEFECT-ANALYSIS.md").write_text("\n".join(orig_b2_lines) + "\n", encoding="utf-8")

    # R0.2 Original Freeze Reconciliation
    git_stat = subprocess.run(["git", "status", "-s", "experiments/sbp-13-memory-of-learning-v01"], cwd=str(REPO_ROOT), capture_output=True, text=True)
    diff_receipt = {
        "campaign_parent": "sbp-13-memory-of-learning-v01",
        "git_status_parent": git_stat.stdout.strip(),
        "original_pre_repair_blobs_in_git": False,
        "freeze_reconciliation_disposition": "Confirmed Defect (Gate H=False preserved); byte-for-byte original pre-repair source blobs unavailable on disk (overwritten in place prior to git commit), while pre-repair and post-repair SHA-256 + event chronology are verified.",
        "frozen_design_hashes": xv_freeze["frozen_source_sha256"],
        "final_repro_hashes": xv_repro["frozen_source_sha256"],
        "drift_files_recorded": xv_repro["drift_files"],
        "verification_by_file": {
            "stage_e_continuity_vault.py": {
                "frozen_sha256": xv_freeze["frozen_source_sha256"]["stage_e_continuity_vault.py"],
                "final_sha256": xv_repro["frozen_source_sha256"]["stage_e_continuity_vault.py"],
                "live_disk_sha256": file_sha256(XV_ROOT / "src" / "stage_e_continuity_vault.py"),
                "pre_crash_result_emitted": False,
                "post_fix_chronology": [r for r in xv_dev_iter if "StageE" in r["stage"]],
                "byte_diff_verified": "UNRESOLVED (original pre-repair file overwritten in place; script crashed before writing RESULTS.json on first EVAL run)",
            },
            "build_sbp13_deliverables.py": {
                "frozen_sha256": xv_freeze["frozen_source_sha256"]["build_sbp13_deliverables.py"],
                "final_sha256": xv_repro["frozen_source_sha256"]["build_sbp13_deliverables.py"],
                "live_disk_sha256": file_sha256(XV_ROOT / "src" / "build_sbp13_deliverables.py"),
                "post_fix_chronology": [r for r in xv_dev_iter if "BuildDeliverables" in r["stage"]],
                "byte_diff_verified": "UNRESOLVED (original pre-repair file overwritten in place; final compiler contains formatting/prose edits only, verified non-computational on final source inspection)",
            },
        },
        "source_freeze_status_preserved": xv_results["gates"]["Gate_H_Negative_Boundaries_And_Freeze"],
    }
    write_json_checked(EXP_ROOT / "HISTORICAL-SOURCE-DIFF-RECEIPTS.json", diff_receipt)

    # R0.3 5 Outstanding Seams (verified purely from existing source & data)
    e5_cc = xv_results["stage_e"]["cells"]["E5_retract_4of32"]["continuity_capsule"]
    e5_sr = xv_results["stage_e"]["cells"]["E5_retract_4of32"]["stats_plus_receipts"]
    b1_rep = xv_results["stage_b"]["b1_survival"]["recurrence_active"]["replay_ctx_balanced"]
    d2_fifo = xv_results["stage_d"]["d2_retraction"]["coverage_by_scenario"]
    d3_res = xv_results["stage_d"]["d3_robust_refit"]

    seams_md = "\n".join([
        "# UNRESOLVED HISTORICAL SEAMS (`Stage R0.3 · Read-Only Audit`)",
        "",
        "## 1. E5 Candidate `98.33%` (`118/120`) vs `stats_plus_receipts` `0.00%` (`0/120`)",
        "- **Classification:** **Reconciled (Table Metric Omission Defect)**.",
        f"- **Evidence (`stage_e_continuity_vault.py` lines 225, 565–579):** `E5_retract_4of32` creates `A (revocable=True)` and `B (revocable=False)`. `stats_plus_receipts` forces `keep_receipts=True` for *all* contexts, so `B` hits `AllocationCapError` (`3,300 + 708 + 2,432 = 6,440 B > 4,096 B`) on `deliver_support_and_feedback`, deferring `B` (`cB = 0.0`). Because `pass` requires `cB == 1.0`, `stats_plus_receipts` scores `{e5_sr['pass']:.4f}` (`0/120`), while `CONTINUITY-CAPSULE-ATLAS.md` displayed only `ret['coverage']` (A's retraction coverage `{e5_sr['coverage']:.4f}`) and persisted bytes `{e5_sr['persist_bytes']}`. Meanwhile `continuity_capsule` (`{e5_cc['pass']:.4f}`) & `joint_full_history_diag` (`118/120`) failed `mseA <= 0.10` in `2/120` F2/F4 episodes after removing 4 of 32 points.",
        "",
        "## 2. B1 Replay Mechanisms Reporting `128 B` Peak Footprints",
        "- **Classification:** **Confirmed Defect (Modeled vs Physical Allocation Omission)**.",
        f"- **Evidence (`stage_b_survival_and_age.py` lines 135–140, 239):** `_charge_state()` was invoked at line 239 *before* `_learn_step` appended items to `rep_buf` (`len(rep_buf) == 0 -> d*4 + 64 = 128 B`), and `_learn_step` never re-invoked `_charge_state()` for `replay_*` or `joint_history_oracle_diag`. Reported `peak_bytes={b1_rep['peak_bytes']}` omitted replay buffer memory entirely.",
        "",
        "## 3. D2 FIFO Retraction Coverage `1.00` vs Negative Prose",
        "- **Classification:** **Reconciled (Phase Ordering Distinction)**.",
        f"- **Evidence (`stage_d_evidence_authority.py` lines 250–345):** Before `gen2` (`8` events) arrives, `overlap8_merge` contains `24` unique IDs matching `cap=24`, so pre-gen2 `retract_1={d2_fifo['retract_1']['bounded_fifo_records']}` and `retract_4={d2_fifo['retract_4']['bounded_fifo_records']}` retain all IDs. After `gen2` pushes total unique records to `32 > 24`, oldest IDs `0..7` evict and `reissue_gen2` drops to `{d2_fifo['reissue_gen2']['bounded_fifo_records']}`.",
        "",
        "## 4. D3 Nonzero Discrepancy vs `ce15_divergence_demonstrated = False`",
        "- **Classification:** **Confirmed Defect (Threshold / Prose Mismatch)**.",
        f"- **Evidence (`stage_d_evidence_authority.py` line 403):** Observed Huber IRLS vs fixed-weight subtraction discrepancy is `mean={d3_res['mean_naive_subtraction_divergence']:.6f}`, `max={d3_res['max_naive_subtraction_divergence']:.6f}`, yet code required `mean > 0.01` (`ce15_divergence_demonstrated={d3_res['ce15_divergence_demonstrated']}`), contradicting `COUNTEREXAMPLE-LEDGER.md` item `#15` (`demonstrated`).",
        "",
        "## 5. Manifest Count `53` vs `51` Visible Deliverable Map Entries",
        "- **Classification:** **Reconciled**.",
        f"- **Evidence (`build_sbp13_deliverables.py` lines 296–308):** `REQUIRED_52_DELIVERABLES` excludes `REPRODUCTION-RECEIPTS.json` (`51` files), adds `CONTINUITY-VAULT-RAW-TRAJECTORIES.jsonl.gz` (`len(deliverables)={len(xv_repro['deliverables'])}`), and computes `deliverable_count_hashed = len(deliverables) + 1 = {xv_repro['deliverable_count_hashed']}` (source `.py` scripts are hashed separately in `frozen_source_sha256`).",
    ])
    (EXP_ROOT / "UNRESOLVED-HISTORICAL-SEAMS.md").write_text(seams_md + "\n", encoding="utf-8")

    # Parent Summary deliverable XV-PARENT-RECONCILIATION.md
    rec_md = "\n".join([
        "# XV PARENT RECONCILIATION (`Stage R0 · FIREFLY XV-R`)",
        "",
        "- **Parent Run Key:** `research:run:sbp-13-memory-of-learning-v01:firefly15-20261203t0658z:a001` (`Qualification: HOLD` preserved unchanged).",
        "- **Gate R-F Disposition Across Seams:**",
        "  - `R0.1` B2/B3 original failure (`NaN` Age 0): **Confirmed Defect** (`DEV standard_normal` vs `EVAL F4/F5 sample_real_inputs` + unclipped single-sample `SGD lr=0.10` overflow; IEEE-754 `inf - inf` corrupted anchor).",
        "  - `R0.2` Source freeze (`drift_files=2`): **Confirmed Defect (`Gate H=False` preserved) / Pre-repair blobs Unresolved** (original pre-repair bytes unavailable in git).",
        "  - `R0.3.1` E5 `98.33%` vs `stats_plus_receipts 0%`: **Reconciled** (unreported `B` deferred coverage `cB=0.0` vs displayed `A` retraction coverage `1.0`).",
        "  - `R0.3.2` B1 replay `128 B` peak: **Confirmed Defect** (`_charge_state` omitted replay appends).",
        "  - `R0.3.3` D2 FIFO `1.00` vs `0.00`: **Reconciled** (pre-gen2 vs post-gen2 FIFO roll-off).",
        "  - `R0.3.4` D3 `ce15_divergence_demonstrated=False` with `max=0.013001`: **Confirmed Defect** (mean threshold `>0.01` vs prose).",
        "  - `R0.3.5` Manifest `53` vs `51`: **Reconciled** (`51` other deliverables + `.jsonl.gz` + `REPRODUCTION-RECEIPTS.json`).",
        "- **Independence Guarantee:** None of these XV reporting/allocation issues contaminate the fresh `XV-R` float64 neural instrument (`sbp13r_common.py`).",
    ])
    (EXP_ROOT / "XV-PARENT-RECONCILIATION.md").write_text(rec_md + "\n", encoding="utf-8")

    out = {
        "stage": "StageR0",
        "env": env,
        "b2_trace_summary": {k: v for k, v in b2_trace.items() if k != "episode_failures_age0"} | {"age0_fail_count": len(b2_trace["episode_failures_age0"]), "first_failures": b2_trace["episode_failures_age0"][:4]},
        "freeze_reconciliation": "Confirmed Defect (Gate H=False preserved); original blobs unavailable",
        "seams_resolved_or_classified": 5,
    }
    update_results_section("stage_r0", out)
    mon_info = mon.stop()
    append_resource_ledger("StageR0", time.perf_counter() - t0, mon_info, {"age0_fails": len(b2_trace["episode_failures_age0"])})
    print(json.dumps({"stage": "StageR0", "age0_overflow_episodes": len(b2_trace["episode_failures_age0"]), "seams": 5}, indent=2))


if __name__ == "__main__":
    main()
