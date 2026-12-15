#!/usr/bin/env python3
"""Stage P0/DEV verification + Pre-EVAL Source Freeze + Execution of P1 -> P2 -> P3 -> P4 -> Closeout."""

from __future__ import annotations

import sys

sys.dont_write_bytecode = True

import json
import shutil
import time
from typing import Any, Dict

from ca01_common import (
    CAMPAIGN,
    DEV_EPS_PER_SEED_FAM,
    DEV_SEEDS,
    EVAL_EPISODES_PER_FAM,
    EVAL_FAMILIES,
    EXP_ROOT,
    SRC_DIR,
    enforce_cpu_priority_and_limits,
    file_sha256,
    update_results_section,
    utc_now,
    write_json_checked,
)
import ca01_closeout
import stage_p0_instrument
import stage_p1_reciprocal
import stage_p2_identifiability
import stage_p3_correction
import stage_p4_dim3


def _build_registry() -> Dict[str, Any]:
    return {
        "campaign": CAMPAIGN,
        "qualification": "HOLD",
        "parent_run_key": "research:run:sbp-14-economics-of-learning-v01:firefly16-20261203t0845z:a001",
        "field": "GF(2)",
        "primary_dim": 2,
        "extension_dim": 3,
        "gl2_size": 6,
        "gl3_size": 168,
        "dev_seeds": list(DEV_SEEDS),
        "dev_episodes": len(DEV_SEEDS) * DEV_EPS_PER_SEED_FAM * len(EVAL_FAMILIES),
        "eval_families": {f: s for f, s in EVAL_FAMILIES},
        "eval_episodes_per_cell": len(EVAL_FAMILIES) * EVAL_EPISODES_PER_FAM,
        "stages": {
            "P0": "GF(2) Ref A / Ref B / Ref C verification + isolation + 60 DEV harness",
            "P1": "Exhaustive 1,296 GL(2,2) reciprocal chains x 9 comparators + donor-off",
            "P2": "216 product classes + partial rank N(d,r) + cut edges + 60 singular bridges",
            "P3": "6,480 wrong anchors + 15,552 singles + 85,536 audit pairs + tick 0-9 correction + C0-C4 + P3.8 missing archive",
            "P4": "120 d=3 EVAL eps across F1..F5 + optional K=8 depth extension (120 eps)",
            "P5": "Closeout verification Gates CA1-A..I & receipts",
        },
        "gates": ["CA1-A", "CA1-B", "CA1-C", "CA1-D", "CA1-E", "CA1-F", "CA1-G", "CA1-H", "CA1-I"],
    }


def _verify_freeze(expected: Dict[str, str]) -> None:
    blob_dir = EXP_ROOT / "frozen_source_blobs"
    actual = {p.name: file_sha256(p) for p in sorted(SRC_DIR.glob("*.py"))}
    if set(actual.keys()) != set(expected.keys()):
        raise RuntimeError(f"Frozen source file set drift: {set(actual) ^ set(expected)}")
    for k, h in expected.items():
        if actual[k] != h or not (blob_dir / k).exists() or file_sha256(blob_dir / k) != h:
            raise RuntimeError(f"Frozen source hash mismatch on src/{k}")
    if list(EXP_ROOT.rglob("__pycache__")):
        raise RuntimeError("Forbidden __pycache__ detected.")


def main() -> None:
    t0 = time.perf_counter()
    env = enforce_cpu_priority_and_limits()

    # 1. Stage P0 & DEV 60-ep instrument verification (ZERO tuning!)
    print("Running Stage P0 Instrument & DEV Verification...")
    p0 = stage_p0_instrument.run_p0_verification()
    update_results_section("stage_p0", p0)
    if not p0["gate_ca1_a_pass"]:
        raise RuntimeError("Stage P0 exact instrument check failed; halting before freeze.")
    print(f"Stage P0 passed in {p0['elapsed_s']}s")

    # 2. Case Registry & Immutable Source Freeze (BEFORE any core/EVAL exposure!)
    registry = _build_registry()
    write_json_checked(EXP_ROOT / "CA01-CASE-REGISTRY.json", registry)

    blob_dir = EXP_ROOT / "frozen_source_blobs"
    blob_dir.mkdir(parents=True, exist_ok=True)
    src_hashes: Dict[str, str] = {}
    for py_p in sorted(SRC_DIR.glob("*.py")):
        shutil.copy2(py_p, blob_dir / py_p.name)
        src_hashes[py_p.name] = file_sha256(py_p)

    frozen = {
        "campaign": CAMPAIGN,
        "status": "FROZEN_PRE_PRIMARY_AND_EVAL",
        "frozen_utc": utc_now(),
        "eval_unexposed_prior_to_freeze": True,
        "env": env,
        "registry_sha256": file_sha256(EXP_ROOT / "CA01-CASE-REGISTRY.json"),
        "source_hashes_sha256": src_hashes,
        "frozen_blob_dir": str(blob_dir),
    }
    write_json_checked(EXP_ROOT / "FROZEN-EXPERIMENTAL-DESIGN.json", frozen)
    (EXP_ROOT / "FROZEN-EXPERIMENTAL-DESIGN.md").write_text("\n".join([
        "# FROZEN EXPERIMENTAL DESIGN (`FIREFLY XVII · CA-1 · SBP-15`)", "",
        f"- **Campaign:** `{CAMPAIGN}` (`Qualification: HOLD`)",
        f"- **Freeze Timestamp (UTC):** `{frozen['frozen_utc']}`",
        f"- **Registry SHA-256:** `{frozen['registry_sha256']}`",
        "- **DEV Harness:** `60` episodes (`7111, 7222, 7333 x 4 x 5` sanity only; zero algorithm selection).",
        "",
        "| Frozen Script | SHA-256 |", "|---|---|",
        *[f"| `src/{name}` | `{digest}` |" for name, digest in src_hashes.items()],
    ]) + "\n", encoding="utf-8")
    update_results_section("freeze", frozen)

    # 3. Verify freeze integrity before running primary exhaustive & d=3 EVAL worlds
    _verify_freeze(src_hashes)

    print("Running Stage P1 Exhaustive 1,296 Reciprocal Chains...")
    p1 = stage_p1_reciprocal.run_p1_reciprocal()
    update_results_section("stage_p1", p1)
    print(f"Stage P1 done in {p1['elapsed_s']}s | R2 exact={p1['summary']['R2_reciprocal']['full_chain_exact_count']}/1296")

    print("Running Stage P2 Collective Identifiability...")
    p2 = stage_p2_identifiability.run_p2_identifiability()
    update_results_section("stage_p2", p2)
    print(f"Stage P2 done in {p2['elapsed_s']}s | Gate E={p2['gate_ca1_e_pass']}")

    print("Running Stage P3 Wrong-Anchor, 85,536 Audit Pairs & Correction...")
    p3 = stage_p3_correction.run_p3_correction()
    update_results_section("stage_p3", p3)
    print(f"Stage P3 done in {p3['elapsed_s']}s | Gate F={p3['gate_ca1_f_pass']}, Gate G={p3['gate_ca1_g_pass']}, Gate H={p3['gate_ca1_h_p3_pass']}")

    print("Running Stage P4 GL(3,2) d=3 Extension & Optional Depth-8 Cell...")
    p4 = stage_p4_dim3.run_p4_dim3(t0)
    update_results_section("stage_p4", p4)
    print(f"Stage P4 done in {p4['elapsed_s']}s | Core={p4['core_totals']['recip_exact']}/120, Depth8={p4['depth8'].get('status')}")

    total_s = round(time.perf_counter() - t0, 3)
    update_results_section("suite_meta", {
        "env": env,
        "cumulative_elapsed_s": total_s,
        "within_30min_budget": total_s < 1800.0,
        "freeze_verified": True,
    })

    # 4. Run Closeout Gate Verification & All Synthesis Reports
    print("Running Stage P5 Closeout Verification...")
    ca01_closeout.main()


if __name__ == "__main__":
    main()
