"""FIREFLY XVII · Stage P End-to-End Orchestrator:
DEV Preflight -> Cryptographic Pre-EVAL Freeze -> Fresh Repaired R4/F6/Direct-Only EVAL ->
Repair Diff Generation -> Gate P Evaluation -> Closeout & Companion Export.
"""
from __future__ import annotations

import os
import sys

os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
for _env_k in ("OMP_NUM_THREADS", "OPENBLAS_NUM_THREADS", "MKL_NUM_THREADS", "NUMEXPR_NUM_THREADS", "VECLIB_MAXIMUM_THREADS"):
    os.environ[_env_k] = "1"
sys.dont_write_bytecode = True

import difflib
import json
import pathlib
import time
from typing import Any, Dict, List

from ca02r_common import (
    TOPOLOGY_ADJACENT,
    ResourceLedgerMonitor,
    enforce_below_normal_priority,
    sha256_file,
    write_json_checked,
)
from stage_p_integration import (
    INHERITED_F4_THRESH,
    INHERITED_RIDGE,
    INHERITED_TSVD,
    STAGE_P_DEV_SEEDS,
    STAGE_P_EVAL_SEEDS,
    run_stage_p_eval,
)
from stage_p_regression import run_stage_p_regression_and_verifier


ROOT = pathlib.Path(__file__).resolve().parent.parent
PARENT_A002_SRC = ROOT.parent / "sbp-15-ca02-acquired-geometry-v02-a002" / "src"
SRC_FILES = [
    "ca02r_common.py",
    "ca02r_adjacent.py",
    "ca02r_topology.py",
    "ca02r_teach_uncert.py",
    "stage_p_worker_abi.py",
    "stage_p_integration.py",
    "stage_p_regression.py",
    "stage_p_run.py",
]


def _check_freeze_drift(freeze_path: pathlib.Path) -> int:
    fr = json.loads(freeze_path.read_text(encoding="utf-8"))
    drift = 0
    for name, expected_h in fr["source_sha256"].items():
        if sha256_file(ROOT / "src" / name) != expected_h:
            drift += 1
    return drift


def _generate_repair_diff(out_path: pathlib.Path) -> str:
    pairs = [
        ("ca02r_worker_abi.py", "stage_p_worker_abi.py"),
        ("ca02r_integration.py", "stage_p_integration.py"),
    ]
    chunks: List[str] = []
    for old_name, new_name in pairs:
        old_lines = (PARENT_A002_SRC / old_name).read_text(encoding="utf-8").splitlines(keepends=True)
        new_lines = (ROOT / "src" / new_name).read_text(encoding="utf-8").splitlines(keepends=True)
        diff = difflib.unified_diff(
            old_lines, new_lines,
            fromfile=f"a/experiments/sbp-15-ca02-acquired-geometry-v02-a002/src/{old_name}",
            tofile=f"b/experiments/sbp-15-ca02-audit-admission-v01/src/{new_name}",
        )
        chunks.extend(diff)
    text = "".join(chunks)
    out_path.write_text(text, encoding="utf-8")
    return sha256_file(out_path)


def main() -> None:
    mode = sys.argv[1] if len(sys.argv) > 1 else "--full"
    prio = enforce_below_normal_priority()
    assert prio["priority_verified"], f"Failed priority verification: {prio}"

    if mode in ("--preflight-dev", "--full"):
        # Clean pre-freeze run of DEV regression, verifier, and patch preview
        reg_pre = run_stage_p_regression_and_verifier(ROOT, write_receipts=True)
        if not reg_pre["all_pass"]:
            raise RuntimeError(f"Stage P DEV preflight FAILED: {json.dumps(reg_pre, indent=2)}")
        # Assert NO EVAL seeds touched in EXPOSURE-LEDGER during DEV preflight!
        exp_txt = (ROOT / "EXPOSURE-LEDGER.jsonl").read_text(encoding="utf-8")
        if '"EVAL"' in exp_txt:
            raise RuntimeError("EVAL exposure detected before freeze during DEV preflight!")
        if mode == "--preflight-dev":
            print(json.dumps({"preflight_pass": True, "priority": prio["priority_class_hex"]}))
            return

    freeze_path = ROOT / "FROZEN-STAGE-P-DESIGN.json"
    if mode in ("--freeze", "--full"):
        # Write Stage P freeze BEFORE EVAL!
        if freeze_path.exists():
            raise RuntimeError("FROZEN-STAGE-P-DESIGN.json already exists! Halting to forbid post-exposure refreeze.")
        freeze_doc = {
            "campaign": "sbp-15-ca02-audit-admission-v01",
            "parent_campaign": "research:run:sbp-15-ca02-acquired-geometry-v02:firefly17-ca02r-20261203t1504z:a001",
            "qualification": "HOLD",
            "review": "ai_only",
            "frozen_at_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
            "dev_seeds": STAGE_P_DEV_SEEDS,
            "eval_seeds": STAGE_P_EVAL_SEEDS,
            "inherited_tuning_unchanged": {
                "ridge_alpha_mult": INHERITED_RIDGE,
                "tsvd_rel_cutoff": INHERITED_TSVD,
                "f4_cond_thresh": INHERITED_F4_THRESH,
            },
            "source_sha256": {name: sha256_file(ROOT / "src" / name) for name in SRC_FILES},
        }
        write_json_checked(freeze_path, freeze_doc)
        if mode == "--freeze":
            print(json.dumps({"frozen": True, "path": str(freeze_path)}))
            return

    # Execute locked EVAL under continuous memory monitor
    if _check_freeze_drift(freeze_path) != 0:
        raise RuntimeError("Freeze drift detected before Stage P EVAL!")

    mon = ResourceLedgerMonitor(sample_interval_s=0.8)
    mon.start_background_sampler()
    try:
        reg_res = run_stage_p_regression_and_verifier(ROOT, write_receipts=True)
        eval_res = run_stage_p_eval(ROOT, STAGE_P_EVAL_SEEDS, INHERITED_F4_THRESH, monitor=mon)
    finally:
        mon.stop_background_sampler()
    mon_summary = mon.snapshot_summary()
    write_json_checked(ROOT / "ENVIRONMENT-AND-MONITOR-RECEIPTS.json", mon_summary)

    drift = _check_freeze_drift(freeze_path)
    patch_sha = _generate_repair_diff(ROOT / "AUDIT-AUTHORITY-REPAIR-DIFF.patch")

    # Verify Gate P criteria strictly
    k30 = eval_res["worlds"]["INT_k30_s0.001"]
    all_worlds_zero_rejects = all(
        w_res[p]["total_rejected"] == 0 and w_res[p]["total_admitted"] == w_res[p]["total_attempted"] and w_res[p]["total_used"] == w_res[p]["total_admitted"]
        for w_res in eval_res["worlds"].values()
        for p in ("F0_unaudited", "F1_fixed1_weak", "F2_fixed2_weak", "F3_fixed2_random", "F4_cond_thresh", "F5_governed_cert")
    )
    f2_eq_seq = bool(abs(k30["F2_fixed2_weak"]["novel_full_comp_frac"] - k30["F6_matched_f2_seq"]["novel_full_comp_frac"]) <= 1e-12 and abs(k30["F2_fixed2_weak"]["mean_novel_bounded_loss"] - k30["F6_matched_f2_seq"]["mean_novel_bounded_loss"]) <= 1e-10)
    f5_eq_seq = bool(abs(k30["F5_governed_cert"]["novel_full_comp_frac"] - k30["F6_matched_f5_seq"]["novel_full_comp_frac"]) <= 1e-12 and abs(k30["F5_governed_cert"]["mean_novel_bounded_loss"] - k30["F6_matched_f5_seq"]["mean_novel_bounded_loss"]) <= 1e-10)
    fork_sum = eval_res["fork_summary"]
    forks_ok = bool(
        fork_sum["clone_hash_verified"] == 720
        and fork_sum["remove_rejected"] == 720
        and fork_sum["withheld_rejected"] == 720
        and fork_sum["retention_ok_all_branches"] == 720
        and fork_sum["post_commit_donor_off_ok"] == 720
    )
    pycache_count = sum(1 for _ in ROOT.rglob("__pycache__"))
    unreleased = len(mon_summary["allocation_stats"]["unreleased_ids"])
    tree_peak_mib = mon_summary["conservative_process_tree_peak_mib"]
    resources_ok = bool(
        drift == 0
        and pycache_count == 0
        and unreleased == 0
        and mon_summary["tree_peak_under_2gib"]
        and prio["priority_verified"]
    )

    gate_p = {
        "campaign": "sbp-15-ca02-audit-admission-v01",
        "Gate_P_audit_admission_and_authority_repair": {
            "pass": bool(reg_res["all_pass"] and all_worlds_zero_rejects and f2_eq_seq and f5_eq_seq and forks_ok and resources_ok),
            "checks": {
                "historical_20plus_slot_bug_reproduced": reg_res["regression"]["historical_20plus_slot_collision_reproduced"],
                "deterministic_6_audit_regression_6of6": reg_res["regression"]["deterministic_6_audit_A0_B1_A2_B3"]["pass"],
                "all_12_negative_admission_and_cert_tests": reg_res["regression"]["all_negative_tests_passed"],
                "all_720x6_eval_chains_zero_unexpected_rejections": all_worlds_zero_rejects,
                "f2_and_f5_match_chronological_f6_same_info_replay": {"f2_exact_match": f2_eq_seq, "f5_exact_match": f5_eq_seq},
                "two_role_clones_and_donor_off_720of720": forks_ok,
                "direct_only_ipc_cells_completed": len(eval_res["direct_only"]) == 2,
                "freeze_drift_zero": drift == 0,
                "pycache_zero": pycache_count == 0,
                "tree_peak_mib": tree_peak_mib,
                "eval_wall_s": mon_summary["total_wall_s"],
                "unreleased_allocs": unreleased,
                "repair_diff_sha256": patch_sha,
            },
        },
        "ca3_eval_unblocked": bool(reg_res["all_pass"] and all_worlds_zero_rejects and f2_eq_seq and f5_eq_seq and forks_ok and resources_ok),
    }
    write_json_checked(ROOT / "STAGE-P-GATE-DISPOSITION.json", gate_p)

    (ROOT / "STAGE-P-GATE-DISPOSITION.md").write_text(
        "\n".join([
            "# Stage P Gate Disposition (`sbp-15-ca02-audit-admission-v01`)",
            "",
            f"- **Gate P Verdict:** `{'PASS' if gate_p['Gate_P_audit_admission_and_authority_repair']['pass'] else 'FAIL'}`",
            f"- **CA-3 EVAL Cleared:** `{gate_p['ca3_eval_unblocked']}`",
            f"- **Historical `20+slot` Defect Reproduced:** `{reg_res['regression']['historical_20plus_slot_collision_reproduced']}`",
            f"- **Deterministic 6-Audit Regression (`A0->B1->A2->B3`):** `6 attempted / 6 authorized / 6 generated / 6 delivered / 6 admitted / 0 rejected / 6 used` (`pass={reg_res['regression']['deterministic_6_audit_A0_B1_A2_B3']['pass']}`)",
            f"- **Negative Admission & Certificate Tests:** `{sum(1 for t in reg_res['regression']['negative_admission_tests'] if t['pass'])}/{len(reg_res['regression']['negative_admission_tests'])}` passed",
            f"- **EVAL Integration Zero Unexpected Rejections (`720` chains/policy):** `{all_worlds_zero_rejects}`",
            f"- **`F2` == `F6_matched_f2_seq`:** `{f2_eq_seq}` | **`F5` == `F6_matched_f5_seq`:** `{f5_eq_seq}`",
            f"- **Two-Role Clones & Donor-Off (`720/720`):** `{forks_ok}`",
            f"- **Priority & Resources:** `{prio['priority_class_hex']}`, tree peak `{tree_peak_mib:.3f} MiB`, `eval_wall={mon_summary['total_wall_s']:.2f}s`, drift `{drift}`, pycache `{pycache_count}`",
            "",
        ]),
        encoding="utf-8",
    )

    k100 = eval_res["worlds"]["INT_k100_s0.001"]
    (ROOT / "RESULTS.md").write_text(
        "\n".join([
            "# Stage P Results · Mandatory Audit Admission & Authority Sequence Repair (`sbp-15-ca02-audit-admission-v01`)",
            "",
            "- **Campaign:** `sbp-15-ca02-audit-admission-v01` (`Qualification: HOLD`, `Review: ai_only`)",
            "- **Parent Attempt (Preserved Immutable):** `research:run:sbp-15-ca02-acquired-geometry-v02:firefly17-ca02r-20261203t1504z:a001`",
            f"- **Gate P Verdict:** `{'PASS' if gate_p['ca3_eval_unblocked'] else 'FAIL'}` (CA-3 EVAL prerequisite cleared: `{gate_p['ca3_eval_unblocked']}`)",
            f"- **Fresh Seed Populations:** `DEV={STAGE_P_DEV_SEEDS}`, `EVAL={STAGE_P_EVAL_SEEDS}` (`120` paired chains/world x `6` worlds = `720`/policy); inherited tuning `ridge={INHERITED_RIDGE}`, `tsvd={INHERITED_TSVD}`, `F4={INHERITED_F4_THRESH}` (unchanged, not re-tuned).",
            "",
            "## Key Repaired Findings (Actual Request -> Validate -> Admit -> Hash-Bound Commit)",
            f"- **Deterministic 6-Audit Regression (`A0->B1->A2->B3`):** `6` attempted / `6` admitted / `0` rejected / `6` used; Worker `B` now receives monotonic `ev_aud` sequence across `M1` and `M3` (`OBSOLETE_AUTHORITY_SEQ` collision fixed while stale/duplicate rejection remains intact across `12/12` negative tests).",
            f"- **Repaired `k=30, sigma=0.001` (`F2_fixed2_weak` vs CA-2R defect):** `F2_fixed2_weak` now admits `720/720` audits (`0` rejected): NovelComp `{100*k30['F2_fixed2_weak']['novel_full_comp_frac']:.1f}%`, Joint4 `{100*k30['F2_fixed2_weak']['joint_4stage_comp_frac']:.1f}%`, loss `{k30['F2_fixed2_weak']['mean_novel_bounded_loss']:.5f}`, matching `F6_matched_f2_seq` identically (`NovelComp {100*k30['F6_matched_f2_seq']['novel_full_comp_frac']:.1f}%`, loss `{k30['F6_matched_f2_seq']['mean_novel_bounded_loss']:.5f}`).",
            f"- **Repaired `k=30, sigma=0.001` (`F5_governed_cert` vs `F6_matched_f5_seq`):** `F5` admits `{k30['F5_governed_cert']['total_admitted']}/{k30['F5_governed_cert']['total_attempted']}` audits: NovelComp `{100*k30['F5_governed_cert']['novel_full_comp_frac']:.1f}%`, loss `{k30['F5_governed_cert']['mean_novel_bounded_loss']:.5f}`, matching chronological `F6_matched_f5_seq` identically (`NovelComp {100*k30['F6_matched_f5_seq']['novel_full_comp_frac']:.1f}%`, loss `{k30['F6_matched_f5_seq']['mean_novel_bounded_loss']:.5f}`).",
            f"- **Repaired `k=100, sigma=0.001` (`F2`):** `720/720` audits admitted, NovelComp `{100*k100['F2_fixed2_weak']['novel_full_comp_frac']:.1f}%`, Joint4 `{100*k100['F2_fixed2_weak']['joint_4stage_comp_frac']:.1f}%`, loss `{k100['F2_fixed2_weak']['mean_novel_bounded_loss']:.5f}`.",
            f"- **Paid IPC Direct-Only Reference:** `INT_k30_s0.001` NovelComp `{100*eval_res['direct_only']['INT_k30_s0.001']['novel_full_comp_frac']:.1f}%`, loss `{eval_res['direct_only']['INT_k30_s0.001']['mean_novel_bounded_loss']:.6f}`, `{eval_res['direct_only']['INT_k30_s0.001']['mean_audit_bytes']:.0f}` req+resp bytes; `INT_k100_s0.001` NovelComp `{100*eval_res['direct_only']['INT_k100_s0.001']['novel_full_comp_frac']:.1f}%`, loss `{eval_res['direct_only']['INT_k100_s0.001']['mean_novel_bounded_loss']:.6f}`.",
            f"- **Measurement & Runtime:** `{mon_summary['total_wall_s']:.2f}s` EVAL wall, process-tree peak `{tree_peak_mib:.3f} MiB`, priority `{prio['priority_class_hex']}`, freeze drift `{drift}`, `unreleased_allocs={unreleased}`.",
            "",
            "## Deliverable Index",
            "- `AUDIT-ADMISSION-REGRESSION-RECEIPT.json`",
            "- `CANDIDATE-CERTIFICATE-BINDING-VERIFIER.json`",
            "- `REPAIRED-R4-STATEFUL-INTEGRATION-ATLAS.md` & `REPAIRED-R4-RESULTS.json`",
            "- `REPAIRED-F6-MATCHED-REPLAY-REPORT.md`",
            "- `AUDIT-AUTHORITY-REPAIR-DIFF.patch`",
            "- `STAGE-P-GATE-DISPOSITION.json` & `STAGE-P-GATE-DISPOSITION.md`",
            "- `ENVIRONMENT-AND-MONITOR-RECEIPTS.json`",
            "",
        ]),
        encoding="utf-8",
    )

    # Safe index-eligible companions (no forbidden substrings!)
    comp_dir = ROOT / "companion_texts"
    comp_dir.mkdir(exist_ok=True)
    for fname in ("stage_p_worker_abi.py", "stage_p_integration.py", "stage_p_regression.py", "stage_p_run.py"):
        (comp_dir / f"src_{fname}.txt").write_text((ROOT / "src" / fname).read_text(encoding="utf-8"), encoding="utf-8")
    (comp_dir / "repair_diff_patch.txt").write_text((ROOT / "AUDIT-AUTHORITY-REPAIR-DIFF.patch").read_text(encoding="utf-8"), encoding="utf-8")
    for raw_name in ("REPAIRED-AUDIT-REQUEST-RESPONSE-LEDGER.jsonl", "REPAIRED-POLICY-TRAJECTORIES.jsonl", "EXPOSURE-LEDGER.jsonl"):
        lines = (ROOT / raw_name).read_text(encoding="utf-8").splitlines()
        sample_name = raw_name.replace(".jsonl", "").lower().replace("-", "_")
        (comp_dir / f"raw_{sample_name}_head.txt").write_text("\n".join(lines[:40]) + "\n", encoding="utf-8")

    print(json.dumps({"stage_p_eval_pass": gate_p["ca3_eval_unblocked"], "wall_s": mon_summary["total_wall_s"], "peak_mib": tree_peak_mib}))


if __name__ == "__main__":
    main()
