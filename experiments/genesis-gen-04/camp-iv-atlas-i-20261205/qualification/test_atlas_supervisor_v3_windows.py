from __future__ import annotations

import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
from datetime import datetime, timezone
import uuid
import unittest

ROOT = Path(__file__).resolve().parents[1]
SUPERVISOR = ROOT / "scripts" / "atlas_supervisor_v3.py"
BASE = ROOT / "scripts" / "atlas_supervisor.py"
RECEIPT = ROOT / "qualification" / "ATLAS-SUPERVISOR-V3-WINDOWS-QUALIFICATION-V01.jsonl"


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def tree_bytes_strict(root: Path) -> int:
    total = 0

    def failed(error: OSError) -> None:
        raise error

    for directory, _dirs, filenames in os.walk(root, onerror=failed, followlinks=False):
        for name in filenames:
            total += os.path.getsize(Path(directory) / name)
    return total


@unittest.skipUnless(os.name == "nt", "Windows Job Object qualification control")
class SupervisorV3JobControls(unittest.TestCase):
    def run_child(self, case_id: str, temp_root: Path, code: str, output_limit: int = 1024 * 1024):
        output = temp_root / "output"
        target = temp_root / "target"
        output.mkdir()
        target.mkdir()
        ledger = temp_root / "ledger.jsonl"
        policy_path = temp_root / "policy.json"
        limit = 16 * 1024 * 1024
        policy = {
            "schema": "genesis.atlas.campaign-policy/v1",
            "campaign_id": "ATLAS-V3-SYNTHETIC-QUALIFICATION",
            "ledger": str(ledger),
            "output_root": str(output),
            "accounting_roots": [str(output), str(target)],
            "limits": {
                "output_ceiling": output_limit,
                "commit_limit": 64 * 1024 * 1024,
                "disk_growth_limit": limit,
                "cumulative_seconds": 20,
                "write_transfer_limit_bytes": limit,
            },
            "resource_offsets": {
                "output_bytes": 0, "disk_bytes": 0, "supervised_seconds": 0.0,
                "known_write_bytes": 0, "unknown_write_invocations": 0,
            },
        }
        policy_path.write_text(json.dumps(policy, sort_keys=True), encoding="utf-8")
        policy_hash = sha256(policy_path)
        temp_bytes_before = tree_bytes_strict(temp_root)
        args = [
            sys.executable, str(SUPERVISOR),
            "--ledger", str(ledger), "--output-root", str(output),
            "--accounting-root", str(target),
            "--output-ceiling", str(policy["limits"]["output_ceiling"]),
            "--commit-limit", str(policy["limits"]["commit_limit"]),
            "--disk-growth-limit", str(policy["limits"]["disk_growth_limit"]),
            "--cumulative-seconds", str(policy["limits"]["cumulative_seconds"]),
            "--write-transfer-limit", str(policy["limits"]["write_transfer_limit_bytes"]),
            "--campaign-id", policy["campaign_id"],
            "--campaign-policy", str(policy_path), "--policy-sha256", policy_hash,
        ]
        for path in (Path(sys.executable).resolve(), SUPERVISOR, BASE, policy_path):
            args += ["--expect-sha256", f"{path}={sha256(path)}"]
        args += ["--", sys.executable, "-c", code]
        completed = subprocess.run(args, capture_output=True, text=True, timeout=30)
        temp_bytes_after = tree_bytes_strict(temp_root)
        rows = [json.loads(line) for line in ledger.read_text(encoding="utf-8").splitlines()]
        invocation = next(row for row in reversed(rows) if row.get("record_type") == "invocation")
        receipt = {
            "attempt_id": f"{case_id}-{uuid.uuid4().hex[:12]}",
            "case_id": case_id,
            "utc": datetime.now(timezone.utc).isoformat(),
            "outcome": "completed" if completed.returncode == 0 else "failed_control_as_expected",
            "supervisor_sha256": sha256(SUPERVISOR),
            "qualification_source_sha256": sha256(Path(__file__)),
            "process_returncode": completed.returncode,
            "supervisor_stdout_sha256": hashlib.sha256(completed.stdout.encode()).hexdigest(),
            "supervisor_stderr_sha256": hashlib.sha256(completed.stderr.encode()).hexdigest(),
            "supervisor_stdout": completed.stdout,
            "supervisor_stderr": completed.stderr,
            "ledger_rows": rows,
            "temporary_tree_bytes_before": temp_bytes_before,
            "temporary_tree_bytes_after": temp_bytes_after,
            "temporary_tree_net_growth_bytes": max(0, temp_bytes_after - temp_bytes_before),
            "temporary_output_discarded_after_receipt": True,
        }
        with RECEIPT.open("a", encoding="utf-8", newline="\n") as stream:
            stream.write(json.dumps(receipt, sort_keys=True, separators=(",", ":")) + "\n")
            stream.flush()
        return completed, invocation

    def test_supervisor_waits_for_job_descendant_after_root_exit(self):
        with tempfile.TemporaryDirectory(prefix="atlas-v3-descendant-", dir="D:\\") as tmp:
            child = ("import subprocess,sys; "
                     "subprocess.Popen([sys.executable,'-c','import time; time.sleep(0.25)']);")
            completed, row = self.run_child("descendant-drain", Path(tmp), child)
            self.assertEqual(completed.returncode, 0, completed.stderr)
            self.assertEqual(row["root_exit_code"], 0)
            self.assertTrue(row["job_empty_confirmed"])
            self.assertEqual(row["job_active_processes_final"], 0)
            self.assertGreaterEqual(row["wall_seconds"], 0.20)

    def test_zero_exit_output_crossing_fails_at_postflight(self):
        with tempfile.TemporaryDirectory(prefix="atlas-v3-output-", dir="D:\\") as tmp:
            output = Path(tmp) / "output"
            code = f"from pathlib import Path; Path({str(output / 'spill.bin')!r}).write_bytes(b'x'*4096)"
            completed, row = self.run_child("t3-zero-exit-output-breach", Path(tmp), code, output_limit=1024)
            self.assertEqual(completed.returncode, 124)
            self.assertEqual(row["root_exit_code"], 0)
            self.assertTrue(row["output_ceiling_crossed"])
            self.assertIn("output_ceiling_crossed", row["postflight_violations"])
            self.assertIsNotNone(row["stop_reason"])


if __name__ == "__main__":
    unittest.main(verbosity=2)
