#!/usr/bin/env python3
"""Run the frozen six-block Q0/Q1/Q2 timing matrix, one Job Object per run."""

from __future__ import annotations

import argparse
import json
from pathlib import Path
import subprocess
import sys


REPO = Path(r"C:\code land\clean-rust")
CAMP = REPO / "experiments/genesis-gen-04/camp-iv-monolith-quicksilver-20261204"
ROOT = Path(r"D:\genesis-monolith-quicksilver-20261204")
SUPERVISOR = REPO / "experiments/genesis-gen-04/camp-iv-monolith-alchemist-20261204/scripts/supervise_alchemist.py"
RUN_LOGGER = CAMP / "scripts/run_logged.py"
MANIFEST = CAMP / "Cargo.toml"
FEATURES = {"Q0": "idx_p2", "Q1": "idx_p2_alchemist", "Q2": "idx_p2_quicksilver"}
ROTATION = (("Q0", "Q1", "Q2"), ("Q1", "Q2", "Q0"), ("Q2", "Q0", "Q1"))


def command_for(workload: str, arm: str, block: int, output: Path) -> list[str]:
    common = [
        "cargo", "run", "--manifest-path", str(MANIFEST), "--release", "--offline", "--locked",
        "--features", FEATURES[arm], "--bin",
    ]
    if workload == "scale100k":
        return common + [
            "alchemist-query-bench", "--", "scale100k_mixed", "102", "100000", "160", "32",
            f"{arm}-confirmation", str(block), str(output),
        ]
    input_dir = REPO / "experiments/genesis-gen-04/gen-engine/fob-v4/bench-dev"
    sections = input_dir / "LONGPROSE_DEV_V01_SECTIONS.json"
    queries = input_dir / "LONGPROSE_DEV_V01_SMOKE_QUERIES.json"
    return common + ["qs-longprose-bench", "--", str(sections), str(queries), str(output), arm, str(block)]


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("workload", choices=("scale100k", "longprose"))
    args = parser.parse_args()
    ledger = CAMP / "receipts/resource-ledger.jsonl"
    count = 0
    for block in range(1, 7):
        order = ROTATION[(block - 1) % len(ROTATION)]
        for arm in order:
            count += 1
            output = ROOT / "output" / f"QS05-{args.workload.upper()}-B{block:02}-{arm}.json"
            log = ROOT / "output" / f"QS05-{args.workload.upper()}-B{block:02}-{arm}.log"
            child = command_for(args.workload, arm, block, output)
            supervised = [
                "--ledger", str(ledger),
                "--target-dir", str(ROOT / "target"),
                "--output-dir", str(ROOT / "output"),
                "--temp-dir", str(ROOT / "temp"),
                "--cargo-home", r"C:\Users\shuga\.cargo",
                "--accounting-root", str(CAMP),
                "--accounting-root", r"D:\genesis-monolith-alchemist-20261204\output",
                "--accounting-root", r"D:\genesis-monolith-nav-scrooge-20261204\output",
                "--memory-bytes", "4294967296",
                "--disk-stop-bytes", "8589934592",
                "--output-stop-bytes", "1073741824",
                "--elapsed-total-seconds", "5400",
                "--", sys.executable, str(RUN_LOGGER), "--log", str(log), "--", *child,
            ]
            print(f"[{count}/18] block={block} arm={arm} workload={args.workload}", flush=True)
            result = subprocess.run(
                [sys.executable, str(SUPERVISOR), *supervised],
                cwd=REPO,
                text=True,
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
                check=False,
            )
            marker = '"schema": "genesis.ig02a.resource-run/v1"'
            start = result.stdout.rfind("{", 0, result.stdout.rfind(marker)) if marker in result.stdout else -1
            try:
                if start < 0:
                    raise json.JSONDecodeError("missing supervisor receipt", result.stdout, 0)
                receipt = json.loads(result.stdout[start:])
            except json.JSONDecodeError:
                print(result.stdout.rstrip(), flush=True)
                print("STOP: could not parse supervisor receipt; earlier records retained", flush=True)
                return result.returncode or 1
            print(
                "  exit={exit_code} wall={wall_seconds:.1f}s cumulative={cumulative_seconds_after:.1f}s "
                "peak_commit={job_peak_commit_bytes} disk_growth={disk_growth_peak_sampled_bytes} "
                "output_growth={output_growth_peak_sampled_bytes}".format(**receipt),
                flush=True,
            )
            if result.returncode != 0 or receipt.get("exit_code") != 0:
                print("STOP: supervised run failed; earlier records retained", flush=True)
                return result.returncode or 1
    print(f"Completed {count} supervised runs for {args.workload}.", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
