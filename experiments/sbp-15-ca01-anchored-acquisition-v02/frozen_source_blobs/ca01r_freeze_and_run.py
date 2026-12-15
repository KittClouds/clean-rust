#!/usr/bin/env python3
"""Stage R0/DEV -> Pre-EVAL Source Freeze & Companion Indexing -> Run Stage R1 -> R2 -> R3 -> R4."""

from __future__ import annotations

import sys

sys.dont_write_bytecode = True

import json
import shutil
import time
from pathlib import Path
from typing import Any, Dict

from ca01r_common import (
    CAMPAIGN,
    DEV_EPS_PER_SEED_FAM,
    DEV_SEEDS,
    EVAL_EPISODES_PER_FAM,
    EVAL_FAMILIES,
    EXP_ROOT,
    SRC_DIR,
    V01_ROOT,
    enforce_cpu_priority_and_limits,
    file_sha256,
    update_results_section,
    utc_now,
    write_json_checked,
)
import ca01r_closeout
import stage_r0_audit_and_dev
import stage_r1_regression
import stage_r2_fresh_eval
import stage_r3_causal


def _build_registry() -> Dict[str, Any]:
    return {
        "campaign": CAMPAIGN,
        "alias": "CA-1R",
        "qualification": "HOLD",
        "review": "ai_only",
        "parent_run_key": "research:run:sbp-15-ca01-anchored-acquisition-v01:firefly17-ca01-20261203t1112z:a001",
        "dev_seeds": list(DEV_SEEDS),
        "dev_episodes": len(DEV_SEEDS) * DEV_EPS_PER_SEED_FAM * len(EVAL_FAMILIES),
        "fresh_eval_families": {f: s for f, s in EVAL_FAMILIES},
        "fresh_eval_episodes": len(EVAL_FAMILIES) * EVAL_EPISODES_PER_FAM,
        "fresh_world": "ca1r_p4_core_v02",
        "r1_exhaustive_first_link": 197568,
        "r2_exhaustive_audit_subsets": 441840,
        "r3_matched_withholding_forks": 360,
        "gates": ["Gate_R_A", "Gate_R_B", "Gate_R_C", "Gate_R_D", "Gate_R_E", "Gate_R_F", "Gate_R_G"],
    }


def _verify_freeze(expected: Dict[str, str]) -> None:
    blob_dir = EXP_ROOT / "frozen_source_blobs"
    actual = {p.name: file_sha256(p) for p in sorted(SRC_DIR.glob("*.py"))}
    if set(actual.keys()) != set(expected.keys()):
        raise RuntimeError(f"Frozen source file list mismatch: {set(actual) ^ set(expected)}")
    for name, h in expected.items():
        if actual[name] != h or not (blob_dir / name).exists() or file_sha256(blob_dir / name) != h:
            raise RuntimeError(f"Hash mismatch on {name}")
    if list(EXP_ROOT.rglob("__pycache__")):
        raise RuntimeError("Forbidden __pycache__ detected.")


def _write_text_companions(src_hashes: Dict[str, str]) -> None:
    comp_dir = EXP_ROOT / "companion_texts"
    comp_dir.mkdir(parents=True, exist_ok=True)

    orig_p4 = V01_ROOT / "src" / "stage_p4_dim3.py"
    rep_p4 = SRC_DIR / "stage_p4_dim3.py"
    diff_p = EXP_ROOT / "CA01R-REPAIR-DIFF.patch"

    (comp_dir / "ORIGINAL-V01-STAGE-P4-SOURCE.txt").write_text(
        f"# EXACT VERBATIM ORIGINAL v01/src/stage_p4_dim3.py (SHA-256: {file_sha256(orig_p4)})\n\n"
        + orig_p4.read_text(encoding="utf-8"),
        encoding="utf-8",
    )
    (comp_dir / "REPAIRED-V02-STAGE-P4-SOURCE.txt").write_text(
        f"# EXACT VERBATIM REPAIRED v02/src/stage_p4_dim3.py (SHA-256: {file_sha256(rep_p4)})\n\n"
        + rep_p4.read_text(encoding="utf-8"),
        encoding="utf-8",
    )
    (comp_dir / "CA01R-REPAIR-DIFF-TEXT.md").write_text(
        f"# EXACT UNIFIED REPAIR DIFF (CA01R-REPAIR-DIFF.patch SHA-256: {file_sha256(diff_p)})\n\n```diff\n"
        + diff_p.read_text(encoding="utf-8")
        + "```\n",
        encoding="utf-8",
    )
    (comp_dir / "CA01R-COMMON-AND-VERIFIERS-SOURCE.txt").write_text(
        "".join(
            f"\n{'='*72}\nFILE: src/{fn} (SHA-256: {src_hashes[fn]})\n{'='*72}\n"
            + (SRC_DIR / fn).read_text(encoding="utf-8")
            for fn in ("ca01r_common.py", "stage_r1_regression.py", "stage_r2_fresh_eval.py", "stage_r3_causal.py")
        ),
        encoding="utf-8",
    )


def main() -> None:
    t0 = time.perf_counter()
    env = enforce_cpu_priority_and_limits()

    print("Running Stage R0 Static Audit, Repair Diff & 60 DEV Preflight...")
    r0 = stage_r0_audit_and_dev.run_r0_audit_and_dev()
    update_results_section("stage_r0", r0)
    if not (r0["v01_intact"] and r0["dev_60_all_ok"]):
        raise RuntimeError("Stage R0 failed preflight; halting before freeze.")
    print(f"Stage R0 done in {r0['elapsed_s']}s | priority={r0['env']['observed_priority_hex']} | peak_rss={r0['monitor']['os_peak_working_set_mib']} MiB")

    write_json_checked(EXP_ROOT / "CA01R-CASE-REGISTRY.json", _build_registry())

    blob_dir = EXP_ROOT / "frozen_source_blobs"
    blob_dir.mkdir(parents=True, exist_ok=True)
    src_hashes: Dict[str, str] = {}
    for p in sorted(SRC_DIR.glob("*.py")):
        shutil.copy2(p, blob_dir / p.name)
        src_hashes[p.name] = file_sha256(p)

    _write_text_companions(src_hashes)

    frozen = {
        "campaign": CAMPAIGN,
        "status": "FROZEN_PRE_REGRESSION_AND_FRESH_EVAL",
        "frozen_utc": utc_now(),
        "fresh_eval_unexposed_prior_to_freeze": True,
        "env": env,
        "registry_sha256": file_sha256(EXP_ROOT / "CA01R-CASE-REGISTRY.json"),
        "repair_diff_sha256": file_sha256(EXP_ROOT / "CA01R-REPAIR-DIFF.patch"),
        "v01_preserved_hashes": {
            "RESULTS.json": r0["v01_results_sha256"],
            "stage_p4_dim3.py": r0["v01_stage_p4_sha256"],
        },
        "source_hashes_sha256": src_hashes,
        "frozen_blob_dir": str(blob_dir),
    }
    write_json_checked(EXP_ROOT / "FROZEN-EXPERIMENTAL-DESIGN.json", frozen)
    (EXP_ROOT / "FROZEN-EXPERIMENTAL-DESIGN.md").write_text("\n".join([
        "# FROZEN EXPERIMENTAL DESIGN (`FIREFLY XVII · CA-1R · SBP-15 v02`)", "",
        f"- **Campaign:** `{CAMPAIGN}` (`Qualification: HOLD`, `ai_only`)",
        f"- **Freeze UTC:** `{frozen['frozen_utc']}`",
        f"- **Registry SHA-256:** `{frozen['registry_sha256']}`",
        f"- **Repair Diff SHA-256:** `{frozen['repair_diff_sha256']}`",
        "",
        "| Frozen File | SHA-256 |", "|---|---|",
        *[f"| `src/{k}` | `{v}` |" for k, v in src_hashes.items()],
    ]) + "\n", encoding="utf-8")
    update_results_section("freeze", frozen)

    _verify_freeze(src_hashes)

    print("Running Stage R1 Nonidentity Witness & 197,568 Exact First-Link Regression...")
    r1 = stage_r1_regression.run_r1_regression()
    update_results_section("stage_r1", r1)
    print(f"Stage R1 done in {r1['elapsed_s']}s | Gate R-B={r1['gate_r_b_pass']} (197568 vs 28224/169344)")

    print("Running Stage R2 Fresh d=3 K=4 Acquisition + 441,840 Audit Subsets...")
    r2 = stage_r2_fresh_eval.run_r2_fresh_eval()
    update_results_section("stage_r2", r2)
    print(f"Stage R2 done in {r2['elapsed_s']}s | Gate R-C={r2['gate_r_c_pass']}, Gate R-D={r2['gate_r_d_pass']}")

    print("Running Stage R3 360 Withholding Forks & Historical Reconciliation...")
    r3 = stage_r3_causal.run_r3_causal()
    update_results_section("stage_r3", r3)
    print(f"Stage R3 done in {r3['elapsed_s']}s | Gate R-E={r3['gate_r_e_pass']}, Gate R-G={r3['gate_r_g_pass']}")

    total_s = round(time.perf_counter() - t0, 3)
    update_results_section("suite_meta", {
        "env": env,
        "cumulative_elapsed_s": total_s,
        "within_15min_budget": total_s < 900.0,
        "freeze_verified": True,
    })

    print("Running Stage R4 Scientific Closeout...")
    ca01r_closeout.main()


if __name__ == "__main__":
    main()
