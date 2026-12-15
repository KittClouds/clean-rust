"""Replay the recovered GF-06 mathematical controls without touching originals."""
from __future__ import annotations

import hashlib
import json
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parents[1]
SOURCE = HERE / "sources" / "recovered-gf06-mathematical-controls-v01"
RUN = HERE / "results" / "gf07-math-controls-replay-v01"
EXPECTED = RUN / "expected-original-results"
CASES = [
    ("abyss_common_body_pass_i.py", "abyss_common_body_pass_i_results.json"),
    ("abyss_distributive_body_pass_ii.py", "abyss_distributive_body_pass_ii_results.json"),
    ("abyss_geometric_body_pass_iii.py", "abyss_geometric_body_pass_iii_results.json"),
    ("abyss_geometric_body_pass_iii_extension.py", "abyss_geometric_body_pass_iii_extension_results.json"),
]


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def main() -> None:
    if RUN.exists():
        raise SystemExit(f"refusing to overwrite existing replay directory: {RUN}")
    RUN.mkdir(parents=True)
    EXPECTED.mkdir()
    rows = []
    for script_name, result_name in CASES:
        script = SOURCE / script_name
        expected = SOURCE / result_name
        copied_script = RUN / script_name
        copied_expected = EXPECTED / result_name
        copied_script.write_bytes(script.read_bytes())
        copied_expected.write_bytes(expected.read_bytes())
        script_hash = sha256(copied_script)
        started = time.perf_counter()
        proc = subprocess.run(
            [sys.executable, str(copied_script)],
            cwd=RUN,
            capture_output=True,
            text=True,
            timeout=180,
            check=False,
        )
        elapsed = time.perf_counter() - started
        output = RUN / result_name
        row = {
            "script": script_name,
            "script_sha256": script_hash,
            "original_result_sha256": sha256(copied_expected),
            "replay_result_sha256": sha256(output) if output.exists() else None,
            "result_bytes": output.stat().st_size if output.exists() else None,
            "result_hash_match": output.exists() and sha256(output) == sha256(copied_expected),
            "exit_code": proc.returncode,
            "elapsed_seconds": elapsed,
            "stderr": proc.stderr,
        }
        rows.append(row)
        if proc.returncode != 0 or not row["result_hash_match"]:
            raise SystemExit(json.dumps(row, indent=2))
    receipt = {
        "schema": "gf07.recovered-math-replay.v1",
        "campaign": "abyss-our-space-gf-07-v01",
        "result": "exact deterministic replay of four recovered mathematical scripts",
        "executed_files": len(rows),
        "all_result_sha256_match": all(row["result_hash_match"] for row in rows),
        "cases": rows,
        "scope_limit": "Python mathematical scratch evidence only; not native GF-06 execution, production qualification, or an archive-wide scientific proof.",
    }
    target = HERE / "results" / "GF07-RECOVERED-MATH-REPLAY-RECEIPT-V01.json"
    target.write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(receipt, indent=2))


if __name__ == "__main__":
    main()
