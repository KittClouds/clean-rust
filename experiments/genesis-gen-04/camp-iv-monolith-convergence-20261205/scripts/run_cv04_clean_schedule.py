"""Run the frozen CV-04A clean timing schedule without overwriting attempts."""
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
WORKLOADS = ("scale", "longprose")
SOURCE_SHA256 = "5040e20630da6f49ec55dcba25497703703f5be71394ccf4ed522220484ccd8a"
MANIFEST_SHA256 = "ff9f54e11522fec083ec3c2844cc9292075fa58459a595a9aeffe8df73ac062c"
LOCK_SHA256 = "d5b9e16816c2a5949c0e669e78690d950b936d53a6badfc5a7897d00aabd75a0"


def check_result(path: Path, workload: str, block: int, arm: str) -> str | None:
    try:
        result = json.loads(path.read_text(encoding="utf-8"))
        assert result["schema"] == "genesis.convergence.native-timing/v1"
        assert result["workload"] == workload
        assert result["block"] == block
        assert result["arm"] == arm
        build = result["build_identity"]
        assert build["source_tree_sha256"] == SOURCE_SHA256
        assert build["manifest_sha256"] == MANIFEST_SHA256
        assert build["lock_sha256"] == LOCK_SHA256
        features = result["features"]
        assert not features["idx_p2_quicksilver"]
        assert not features["qs_access_counters"]
        assert not features["ig01m_instrument"]
        assert not features["timer_or_counter_features"]
        assert features["ct1_ef"] == (arm in ("CV2", "CV3"))
        assert features["idx_p2_alchemist"] == (arm in ("CV1", "CV3"))
        expected_rows = 160 if workload == "scale" else 180
        assert result["execution"]["measured_query_rows"] == expected_rows
        assert len(result["rows"]) == expected_rows
        assert all(row.get("elapsed_ns", 0) > 0 for row in result["rows"])
    except Exception as exc:  # Preserve the attempt and continue the frozen schedule.
        return f"{type(exc).__name__}: {exc}"
    return None


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--campaign", required=True, type=Path)
    parser.add_argument("--root", required=True, type=Path)
    parser.add_argument("--elapsed-total-seconds", type=int, default=5400)
    args = parser.parse_args()

    campaign = args.campaign.resolve()
    root = args.root.resolve()
    script_dir = campaign / "scripts"
    supervisor = script_dir / "supervise_convergence.py"
    logger = script_dir / "run_logged.py"
    ledger = campaign / "receipts" / "CV-RESOURCE-LEDGER-V01.jsonl"
    executables = root / "output" / "executables"
    results_root = root / "output" / "timing"
    failures = 0
    attempts = 0

    for workload in WORKLOADS:
        for block, arms in ORDERS.items():
            for arm in arms:
                attempts += 1
                stem = f"b{block:02d}-{arm.lower()}"
                result_path = results_root / workload / f"{stem}.json"
                log_path = results_root / workload / f"{stem}.log"
                if result_path.exists() or log_path.exists():
                    raise RuntimeError(f"refusing to overwrite prior attempt: {stem}/{workload}")
                result_path.parent.mkdir(parents=True, exist_ok=True)
                executable = executables / f"{arm.lower()}-final-timing.exe"
                command = [
                    sys.executable, str(supervisor),
                    "--ledger", str(ledger),
                    "--target-dir", str(root / "target"),
                    "--output-dir", str(root / "output"),
                    "--temp-dir", str(root / "temp"),
                    "--cargo-home", str(Path.home() / ".cargo"),
                    "--accounting-root", str(campaign),
                    "--memory-bytes", str(4 * 1024**3),
                    "--disk-stop-bytes", str(8 * 1024**3),
                    "--output-stop-bytes", str(1024**3),
                    "--elapsed-total-seconds", str(args.elapsed_total_seconds),
                    "--", sys.executable, str(logger), "--log", str(log_path), "--",
                    str(executable), workload, str(block), arm, str(result_path),
                ]
                started = time.monotonic()
                completed = subprocess.run(
                    command, cwd=campaign,
                    stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                    text=True, encoding="utf-8", errors="replace",
                )
                wall_seconds = time.monotonic() - started
                validation_error = None
                if completed.returncode == 0 and result_path.exists():
                    validation_error = check_result(result_path, workload, block, arm)
                else:
                    validation_error = f"supervisor_exit={completed.returncode}"
                status = "PASS" if validation_error is None else "FAILED_PRESERVED"
                failures += status != "PASS"
                print(json.dumps({
                    "attempt": attempts,
                    "planned_attempts": 48,
                    "workload": workload,
                    "block": block,
                    "arm": arm,
                    "status": status,
                    "validation_error": validation_error,
                    "wall_seconds": round(wall_seconds, 3),
                    "result": str(result_path),
                    "log": str(log_path),
                }), flush=True)
                if completed.returncode != 0:
                    print(completed.stdout[-4000:], flush=True)

    print(json.dumps({"schema": "genesis.convergence.clean-schedule-runner/v1",
                      "attempts": attempts, "passed": attempts - failures,
                      "failed_preserved": failures}), flush=True)
    return 0 if attempts == 48 else 2


if __name__ == "__main__":
    raise SystemExit(main())
