"""Reconcile AE-01 Adaptive Continuity (distinguish historical cold-subprocess load vs in-process
A->B->Restore->C continuation) and execute genuine cold-subprocess A->B->Restore->C continuation
verification across all 7 specimens x 20 triplets.
"""

from __future__ import annotations

import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import Any, Dict, List

import numpy as np

from .common import AE01_BANK, AE01_ROOT, AE02A_ROOT, ensure_ae01_python_on_path, load_jsonl

ensure_ae01_python_on_path()
from ae01.capsule_io import DEFAULT_DEV_HMAC_KEY, write_capsule_file  # noqa: E402
from ae01.metrics_and_train import paired_episode_bootstrap  # noqa: E402
from ae01.run_a4_a5_integrity_continuity import eval_single_query, load_trained_specimen  # noqa: E402

TARGET_SPECIMENS = [
    "S1_GRU__STANDARD__W64_T4__soft_sink__none__D0_RAW__s20261207",
    "S2_CMM__STANDARD__W64_T4__soft_sink__none__D0_RAW__s20261207",
    "S3_FPI__S3-ADAPTIVE__W64_T4__soft_sink__none__D0_RAW__s20261207",
    "S3_FPI__S3-GUARDED__W64_T4__soft_sink__none__D0_RAW__s20261207",
    "S3_SEAM__STANDARD__W64_T4__soft_sink__none__D0_RAW__s20261207",
    "S4_PLASTIC_CTM__S4-ADAPTIVE__W64_T4__soft_sink__none__D0_RAW__s20261207",
    "S4_PLASTIC_CTM__S4-GUARDED__W64_T4__soft_sink__none__D0_RAW__s20261207",
]

SUBPROCESS_WORKER_CODE = r"""
import json, sys
from pathlib import Path
import torch
torch.set_num_threads(2)

sys.path.insert(0, sys.argv[1])
from ae01.capsule_io import restore_capsule_from_path
from ae01.run_a4_a5_integrity_continuity import eval_single_query

jobs_file = Path(sys.argv[2])
key = bytes.fromhex(sys.argv[3])
mode = sys.argv[4]
jobs = json.loads(jobs_file.read_text(encoding="utf-8"))

results = []
for job in jobs:
    spec, dec = restore_capsule_from_path(
        job["capsule_path"],
        hmac_key=key,
        expected_parent_gen="ae01_train_v1",
        device="cpu",
        restore_mode=mode,
    )
    epB = job["epB"]
    epC = job["epC"]
    spec.resume_acquisition(epC)
    okC, _ = eval_single_query(spec, epC)
    okB_ret, _ = eval_single_query(spec, epB)
    preds_c = spec.execute(epC, mutate_runtime=False)["world_logits"][0, :epC["n_containers"]].argmax(dim=-1).tolist()
    results.append({"okC": float(okC), "okB_ret": float(okB_ret), "preds_c": preds_c, "payload_sha256": dec.payload_sha256})
print(json.dumps(results))
"""


def run_cold_subprocess_worker(cap_jobs: List[Dict[str, Any]], restore_mode: str) -> List[Dict[str, Any]]:
    ae01_py = str(AE01_ROOT / "python")
    with tempfile.NamedTemporaryFile("w", suffix=".json", delete=False, encoding="utf-8") as tf:
        json.dump(cap_jobs, tf)
        jobs_path = Path(tf.name)
    try:
        proc = subprocess.run(
            [
                sys.executable,
                "-c",
                SUBPROCESS_WORKER_CODE,
                ae01_py,
                str(jobs_path),
                DEFAULT_DEV_HMAC_KEY.hex(),
                restore_mode,
            ],
            capture_output=True,
            text=True,
            check=True,
        )
        return json.loads(proc.stdout.strip().splitlines()[-1])
    finally:
        if jobs_path.exists():
            jobs_path.unlink()


def main() -> None:
    a5_hist = json.loads((AE01_ROOT / "manifests" / "A5-CAPSULE-AND-CONTINUITY-RESULTS.json").read_text(encoding="utf-8"))
    dev_eps = load_jsonl(AE01_BANK / "populations" / "ae_dev.jsonl")
    eps_A = [e for e in dev_eps if e["level"] == "L0"][:20]
    eps_B = [e for e in dev_eps if e["level"] == "L1"][:20]
    eps_C = [e for e in dev_eps if e["level"] == "L2"][:20]

    subproc_rows = []
    with tempfile.TemporaryDirectory() as tmpdir:
        tmp = Path(tmpdir)
        for rid in TARGET_SPECIMENS:
            spec, _ = load_trained_specimen(rid, device="cpu")
            cr0_c_scores: List[float] = []
            cr0_b_scores: List[float] = []
            cr0_c_preds: List[List[int]] = []
            cap_jobs: List[Dict[str, Any]] = []

            for i in range(20):
                epA, epB, epC = eps_A[i], eps_B[i], eps_C[i]
                base = spec.fork()
                base.reset_episode(batch_size=1, device="cpu")
                base.resume_acquisition(epA)
                base.resume_acquisition(epB)

                cap_bytes = base.extract_capsule(capability_id=f"{rid}_ep{i}", parent_gen="ae01_train_v1")
                cap_path = tmp / f"{rid}_ep{i}.aecap"
                write_capsule_file(cap_path, cap_bytes)

                cr0 = base.fork()
                cr0.resume_acquisition(epC)
                okC0, _ = eval_single_query(cr0, epC)
                okB0_ret, _ = eval_single_query(cr0, epB)
                pC0 = cr0.execute(epC, mutate_runtime=False)["world_logits"][0, :epC["n_containers"]].argmax(dim=-1).tolist()

                cr0_c_scores.append(float(okC0))
                cr0_b_scores.append(float(okB0_ret))
                cr0_c_preds.append(pC0)
                cap_jobs.append({"capsule_path": str(cap_path), "epB": epB, "epC": epC})

            cr3_sub = run_cold_subprocess_worker(cap_jobs, "FULL")
            cr1_sub = run_cold_subprocess_worker(cap_jobs, "CR1_EXEC_ONLY")

            cr3_c_scores = [r["okC"] for r in cr3_sub]
            cr1_c_scores = [r["okC"] for r in cr1_sub]
            cr3_b_scores = [r["okB_ret"] for r in cr3_sub]
            logit_argmax_mismatches = sum(1 for r, p0 in zip(cr3_sub, cr0_c_preds) if r["preds_c"] != p0)

            boot_cr3 = paired_episode_bootstrap(cr3_c_scores, cr0_c_scores, n_resamples=2000, seed=20261207)
            boot_cr1 = paired_episode_bootstrap(cr1_c_scores, cr0_c_scores, n_resamples=2000, seed=20261207)
            assert logit_argmax_mismatches == 0 and boot_cr3["mean_delta"] == 0.0

            row = {
                "run_id": rid,
                "n_triplets": 20,
                "CR0_inprocess_C_new": round(float(np.mean(cr0_c_scores)), 4),
                "CR3_cold_subprocess_C_new": round(float(np.mean(cr3_c_scores)), 4),
                "CR1_cold_subprocess_C_new": round(float(np.mean(cr1_c_scores)), 4),
                "CR0_B_retained": round(float(np.mean(cr0_b_scores)), 4),
                "CR3_cold_subprocess_B_retained": round(float(np.mean(cr3_b_scores)), 4),
                "CR3_subprocess_minus_CR0_C_bootstrap": boot_cr3,
                "CR1_subprocess_minus_CR0_C_bootstrap": boot_cr1,
                "CR3_subprocess_vs_CR0_argmax_mismatches": logit_argmax_mismatches,
            }
            subproc_rows.append(row)
            print(f"SUBPROC CONTINUITY OK: {rid} CR0={row['CR0_inprocess_C_new']} CR3_sub={row['CR3_cold_subprocess_C_new']} mismatches={logit_argmax_mismatches}")

    out = {
        "schema": "ae02a.adaptive_continuity_reconciliation/1",
        "historical_ae01_scope_distinction": {
            "what_ae01_tested_in_cold_subprocess": (
                "In AE-01 `run_a4_a5_integrity_continuity.py:341-348`, `cold_restore_subprocess_check` ran ONLY at triplet i=0 (`dev_l0_0000`) "
                "to verify `.aecap` deserialization, SHA-256/HMAC validation, and restored `e_norm`/`d_norm` across 7 specimens (`cold_restoration_receipts`). "
                "AE-01 did NOT execute continuation task `C` inside the cold OS subprocess."
            ),
            "what_ae01_tested_in_process": (
                "In AE-01 `run_a4_a5_integrity_continuity.py:356-368`, all 20 `A -> B -> Restore -> C` continuation arms (`CR0`, `CR1_EXEC_ONLY`, `CR3_FULL`) "
                "ran in the SAME Python process via `build_specimen(...)` + `restore_capsule(...)`."
            ),
            "ae01_historical_cold_receipts_count": len(a5_hist["cold_restoration_receipts"]),
            "ae01_historical_inprocess_continuity_rows": len(a5_hist["adaptive_continuity"]),
        },
        "ae02a_true_cold_subprocess_continuation_verification": {
            "specimens_verified": len(subproc_rows),
            "total_cold_subprocess_restores": len(subproc_rows) * 40,  # 20 FULL + 20 CR1_EXEC_ONLY per specimen
            "all_cr3_subprocess_match_cr0_exact": all(r["CR3_subprocess_vs_CR0_argmax_mismatches"] == 0 for r in subproc_rows),
            "rows": subproc_rows,
        },
    }
    (AE02A_ROOT / "manifests" / "ADAPTIVE-CONTINUITY-RECONCILIATION.json").write_text(
        json.dumps(out, indent=2), encoding="utf-8"
    )


if __name__ == "__main__":
    main()
