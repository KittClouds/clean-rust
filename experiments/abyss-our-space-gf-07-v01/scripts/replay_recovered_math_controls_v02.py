"""V02: replay recovered controls and compare both raw and canonical JSON."""
from __future__ import annotations

import hashlib
import json
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parents[1]
SOURCE = HERE / "sources" / "recovered-gf06-mathematical-controls-v01"
RUN = HERE / "results" / "gf07-math-controls-replay-v02"
EXPECTED = RUN / "expected-original-results"
CASES = [
    ("abyss_common_body_pass_i.py", "abyss_common_body_pass_i_results.json"),
    ("abyss_distributive_body_pass_ii.py", "abyss_distributive_body_pass_ii_results.json"),
    ("abyss_geometric_body_pass_iii.py", "abyss_geometric_body_pass_iii_results.json"),
    ("abyss_geometric_body_pass_iii_extension.py", "abyss_geometric_body_pass_iii_extension_results.json"),
]


def sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def canonical(data: bytes) -> bytes:
    return json.dumps(json.loads(data), sort_keys=True, separators=(",", ":"), ensure_ascii=False).encode("utf-8")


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
        started = time.perf_counter()
        proc = subprocess.run(
            [sys.executable, str(copied_script)], cwd=RUN,
            capture_output=True, text=True, timeout=180, check=False,
        )
        elapsed = time.perf_counter() - started
        output = RUN / result_name
        expected_bytes = copied_expected.read_bytes()
        replay_bytes = output.read_bytes() if output.exists() else b""
        row = {
            "script": script_name,
            "script_sha256": sha256(copied_script.read_bytes()),
            "original_result_sha256": sha256(expected_bytes),
            "replay_result_sha256": sha256(replay_bytes) if output.exists() else None,
            "raw_bytes_equal": output.exists() and replay_bytes == expected_bytes,
            "original_canonical_json_sha256": sha256(canonical(expected_bytes)),
            "replay_canonical_json_sha256": sha256(canonical(replay_bytes)) if output.exists() else None,
            "canonical_json_equal": output.exists() and canonical(replay_bytes) == canonical(expected_bytes),
            "result_bytes": len(replay_bytes) if output.exists() else None,
            "exit_code": proc.returncode,
            "elapsed_seconds": elapsed,
            "stderr": proc.stderr,
        }
        rows.append(row)
    all_ok = all(row["exit_code"] == 0 and row["canonical_json_equal"] for row in rows)
    receipt = {
        "schema": "gf07.recovered-math-replay.v2",
        "campaign": "abyss-our-space-gf-07-v01",
        "result": "four original mathematical scripts executed from byte-identical isolated copies",
        "executed_files": len(rows),
        "all_canonical_json_equal": all_ok,
        "all_raw_result_bytes_equal": all(row["raw_bytes_equal"] for row in rows),
        "cases": rows,
        "scope_limit": "Python mathematical scratch evidence only; not native GF-06 execution, production qualification, or an archive-wide scientific proof.",
    }
    target = HERE / "results" / "GF07-RECOVERED-MATH-REPLAY-RECEIPT-V02.json"
    target.write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(receipt, indent=2))
    if not all_ok:
        raise SystemExit("one or more recovered controls did not reproduce canonical result JSON")


if __name__ == "__main__":
    main()
