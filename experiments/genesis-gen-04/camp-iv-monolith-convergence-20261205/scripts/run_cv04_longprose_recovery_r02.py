"""Re-execute only the frozen LONGPROSE cells that failed before measurement."""
from __future__ import annotations

import argparse
import json
from pathlib import Path
import subprocess
import sys
import time

ORDERS = {
    1: ("CV0", "CV1", "CV2", "CV3"),
    2: ("CV1", "CV2", "CV3", "CV0"),
    3: ("CV2", "CV3", "CV0", "CV1"),
    4: ("CV3", "CV0", "CV1", "CV2"),
    5: ("CV0", "CV1", "CV2", "CV3"),
    6: ("CV2", "CV3", "CV0", "CV1"),
}
SOURCE_SHA256 = "5040e20630da6f49ec55dcba25497703703f5be71394ccf4ed522220484ccd8a"
MANIFEST_SHA256 = "ff9f54e11522fec083ec3c2844cc9292075fa58459a595a9aeffe8df73ac062c"
LOCK_SHA256 = "d5b9e16816c2a5949c0e669e78690d950b936d53a6badfc5a7897d00aabd75a0"


def validate(path: Path, block: int, arm: str) -> str | None:
    try:
        result = json.loads(path.read_text(encoding="utf-8"))
        assert result["schema"] == "genesis.convergence.native-timing/v1"
        assert result["workload"] == "longprose"
        assert result["block"] == block and result["arm"] == arm
        build = result["build_identity"]
        assert build["source_tree_sha256"] == SOURCE_SHA256
        assert build["manifest_sha256"] == MANIFEST_SHA256
        assert build["lock_sha256"] == LOCK_SHA256
        flags = result["features"]
        assert not any(flags[k] for k in (
            "idx_p2_quicksilver", "qs_access_counters", "ig01m_instrument",
            "timer_or_counter_features",
        ))
        assert flags["ct1_ef"] == (arm in ("CV2", "CV3"))
        assert flags["idx_p2_alchemist"] == (arm in ("CV1", "CV3"))
        assert result["execution"]["measured_query_rows"] == 180
        assert len(result["rows"]) == 180
        assert all(row.get("elapsed_ns", 0) > 0 for row in result["rows"])
    except Exception as exc:
        return f"{type(exc).__name__}: {exc}"
    return None


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--campaign", required=True, type=Path)
    parser.add_argument("--root", required=True, type=Path)
    parser.add_argument("--elapsed-total-seconds", type=int, default=5400)
    args = parser.parse_args()
    campaign = args.campaign.resolve()
    workspace = campaign.parent.parent.parent
    root = args.root.resolve()
    script_dir = campaign / "scripts"
    output_dir = root / "output"
    failed_root = output_dir / "timing" / "longprose"
    recovered_root = output_dir / "timing" / "longprose"
    supervisor = script_dir / "supervise_convergence.py"
    logger = script_dir / "run_logged.py"
    ledger = campaign / "receipts" / "CV-RESOURCE-LEDGER-V01.jsonl"
    attempts = passed = 0

    for block, arms in ORDERS.items():
        for arm in arms:
            attempts += 1
            stem = f"b{block:02d}-{arm.lower()}"
            prior_log = failed_root / f"{stem}.log"
            prior_result = failed_root / f"{stem}.json"
            if prior_result.exists() or not prior_log.exists():
                raise RuntimeError(f"prior failure is not preserved as expected: {stem}")
            prior_text = prior_log.read_text(encoding="utf-8", errors="replace")
            if "LONGPROSE_DEV_V01_SECTIONS.json" not in prior_text or "EXIT_CODE: 1" not in prior_text:
                raise RuntimeError(f"prior attempt was not the expected pre-measurement input failure: {stem}")

            output_path = recovered_root / f"{stem}-r02.json"
            log_path = recovered_root / f"{stem}-r02.log"
            if output_path.exists() or log_path.exists():
                raise RuntimeError(f"refusing to overwrite recovery attempt: {stem}")
            executable = output_dir / "executables" / f"{arm.lower()}-final-timing.exe"
            command = [
                sys.executable, str(supervisor),
                "--ledger", str(ledger),
                "--target-dir", str(root / "target"),
                "--output-dir", str(output_dir),
                "--temp-dir", str(root / "temp"),
                "--cargo-home", str(Path.home() / ".cargo"),
                "--accounting-root", str(campaign),
                "--memory-bytes", str(4 * 1024**3),
                "--disk-stop-bytes", str(8 * 1024**3),
                "--output-stop-bytes", str(1024**3),
                "--elapsed-total-seconds", str(args.elapsed_total_seconds),
                "--", sys.executable, str(logger), "--log", str(log_path), "--",
                str(executable), "longprose", str(block), arm, str(output_path),
            ]
            started = time.monotonic()
            completed = subprocess.run(
                command, cwd=workspace, stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT, text=True, encoding="utf-8", errors="replace",
            )
            validation_error = None
            if completed.returncode == 0 and output_path.exists():
                validation_error = validate(output_path, block, arm)
            else:
                validation_error = f"supervisor_exit={completed.returncode}"
            passed += validation_error is None
            print(json.dumps({
                "attempt": attempts, "planned_cells": 24, "workload": "longprose",
                "block": block, "arm": arm,
                "status": "PASS" if validation_error is None else "FAILED_PRESERVED",
                "validation_error": validation_error,
                "wall_seconds": round(time.monotonic() - started, 3),
                "result": str(output_path), "log": str(log_path),
            }), flush=True)
            if completed.returncode:
                print(completed.stdout[-4000:], flush=True)

    print(json.dumps({"schema": "genesis.convergence.longprose-recovery-runner/v1",
                      "attempts": attempts, "passed": passed,
                      "failed_preserved": attempts - passed}), flush=True)
    return 0 if attempts == 24 and passed == 24 else 1


if __name__ == "__main__":
    raise SystemExit(main())
