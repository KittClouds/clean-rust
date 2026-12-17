from __future__ import annotations

import hashlib
import importlib.util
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
SCRIPT_DIR = ROOT / "scripts"
SUPERVISOR = SCRIPT_DIR / "atlas_supervisor_v3.py"
GATE = SCRIPT_DIR / "atlas_bound_run_v3.py"
BASE_SUPERVISOR = SCRIPT_DIR / "atlas_supervisor.py"
BASE_GATE = SCRIPT_DIR / "atlas_bound_run_v2.py"
RECEIPT = ROOT / "qualification" / "ATLAS-BOUND-GATE-V3-WINDOWS-QUALIFICATION-V01.jsonl"


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def tree_bytes_strict(root: Path) -> int:
    total = 0

    def failed(error: OSError) -> None:
        raise error

    for directory, _dirs, filenames in os.walk(root, onerror=failed, followlinks=False):
        for name in filenames:
            total += os.path.getsize(Path(directory) / name)
    return total


def load_gate():
    spec = importlib.util.spec_from_file_location("atlas_bound_run_v2_for_test", BASE_GATE)
    if spec is None or spec.loader is None:
        raise RuntimeError("cannot load the preserved V2 gate helpers")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


base = load_gate()


@unittest.skipUnless(os.name == "nt", "Windows Job Object / process-gate qualification control")
class BoundGateV3JobControls(unittest.TestCase):
    def exercise_gate(self, case_id: str, temp_root: Path, code: str, output_limit: int = 1024 * 1024):
        output = temp_root / "output"
        target = temp_root / "target"
        cache = temp_root / "external-cache"
        output.mkdir()
        target.mkdir()
        cache.mkdir()
        ledger = temp_root / "ledger.jsonl"
        policy_path = temp_root / "policy.json"
        limit = 16 * 1024 * 1024
        limits = {
            "output_ceiling": output_limit,
            "commit_limit": 64 * 1024 * 1024,
            "disk_growth_limit": limit,
            "cumulative_seconds": 20,
            "write_transfer_limit_bytes": limit,
        }
        offsets = {
            "output_bytes": 0, "disk_bytes": 0, "supervised_seconds": 0.0,
            "known_write_bytes": 0, "unknown_write_invocations": 0,
        }
        policy = {
            "schema": "genesis.atlas.campaign-policy/v1",
            "campaign_id": "ATLAS-V3-GATE-SYNTHETIC-QUALIFICATION",
            "ledger": str(ledger),
            "output_root": str(output),
            "accounting_roots": [str(output), str(target)],
            "limits": limits,
            "resource_offsets": offsets,
        }
        policy_path.write_text(json.dumps(policy, sort_keys=True, separators=(",", ":")), encoding="utf-8")
        policy_digest = sha256(policy_path)
        bindings = [
            {"path": str(Path(sys.executable).resolve()), "sha256": sha256(Path(sys.executable).resolve())},
            {"path": str(BASE_SUPERVISOR), "sha256": sha256(BASE_SUPERVISOR)},
            {"path": str(GATE), "sha256": sha256(GATE)},
            {"path": str(policy_path), "sha256": policy_digest},
        ]
        manifest = {
            "run_id": f"atlas-v3-gate-{case_id}",
            "campaign_id": policy["campaign_id"],
            "ledger": str(ledger),
            "output_root": str(output),
            "accounting_roots": [str(target)],
            "limits": limits,
            "resource_offsets": offsets,
            "bindings": bindings,
            "command": [sys.executable, "-c", code],
            "python_executable": sys.executable,
            "supervisor_sha256": sha256(SUPERVISOR),
            "gate_sha256": sha256(BASE_GATE),
            "campaign_policy_path": str(policy_path),
            "campaign_policy_sha256": policy_digest,
            "environment": {},
            "environment_fingerprint": base.environment_fingerprint(),
            "external_cache_root": str(cache),
            "external_cache_snapshot": base.tree_inventory(cache),
            "cwd": str(temp_root),
        }
        manifest_path = temp_root / "manifest.json"
        manifest_path.write_text(json.dumps(manifest, sort_keys=True, separators=(",", ":")), encoding="utf-8")
        manifest_digest = sha256(manifest_path)
        temp_bytes_before = tree_bytes_strict(temp_root)
        completed = subprocess.run(
            [sys.executable, str(GATE), str(manifest_path), "--manifest-sha256", manifest_digest],
            capture_output=True, text=True, timeout=40,
        )
        temp_bytes_after = tree_bytes_strict(temp_root)
        rows = [json.loads(line) for line in ledger.read_text(encoding="utf-8").splitlines()]
        invocation = next(row for row in reversed(rows) if row.get("record_type") == "invocation")
        receipt = {
            "attempt_id": f"{case_id}-{uuid.uuid4().hex[:12]}",
            "case_id": case_id,
            "utc": datetime.now(timezone.utc).isoformat(),
            "process_returncode": completed.returncode,
            "manifest_sha256": manifest_digest,
            "campaign_policy_sha256": policy_digest,
            "gate_sha256": sha256(GATE),
            "supervisor_sha256": sha256(SUPERVISOR),
            "process_stdout_sha256": hashlib.sha256(completed.stdout.encode()).hexdigest(),
            "process_stderr_sha256": hashlib.sha256(completed.stderr.encode()).hexdigest(),
            "process_stdout": completed.stdout,
            "process_stderr": completed.stderr,
            "ledger_rows": rows,
            "temporary_tree_bytes_before": temp_bytes_before,
            "temporary_tree_bytes_after": temp_bytes_after,
            "temporary_tree_net_growth_bytes": max(0, temp_bytes_after - temp_bytes_before),
            "temp_output_removed_after_receipt": True,
        }
        with RECEIPT.open("a", encoding="utf-8", newline="\n") as stream:
            stream.write(json.dumps(receipt, sort_keys=True, separators=(",", ":")) + "\n")
            stream.flush()
        return completed, invocation

    def test_qualified_gate_waits_for_descendants_and_records_complete_job(self):
        with tempfile.TemporaryDirectory(prefix="atlas-v3-gate-descendant-", dir="D:\\") as tmp:
            code = ("import subprocess,sys; "
                    "subprocess.Popen([sys.executable,'-c','import time; time.sleep(0.25)']);")
            completed, row = self.exercise_gate("descendant-drain", Path(tmp), code)
            self.assertEqual(completed.returncode, 0, completed.stderr)
            self.assertEqual(row["root_exit_code"], 0)
            self.assertTrue(row["job_empty_confirmed"])
            self.assertEqual(row["job_active_processes_final"], 0)
            self.assertGreaterEqual(row["wall_seconds"], 0.20)
            final_json = completed.stdout[completed.stdout.rfind("\n{") + 1:].strip()
            result = json.loads(final_json)
            self.assertTrue(result["qualified"])

    def test_zero_exit_output_breach_is_rejected_by_gate_postflight(self):
        with tempfile.TemporaryDirectory(prefix="atlas-v3-gate-output-", dir="D:\\") as tmp:
            output = Path(tmp) / "output"
            code = f"from pathlib import Path; Path({str(output / 'spill.bin')!r}).write_bytes(b'x'*4096)"
            completed, row = self.exercise_gate("t3-output-breach", Path(tmp), code, output_limit=1024)
            self.assertEqual(completed.returncode, 5)
            self.assertEqual(row["root_exit_code"], 0)
            self.assertEqual(row["exit_code"], 124)
            self.assertIn("output_ceiling_crossed", row["postflight_violations"])
            self.assertIn("postflight detected", completed.stderr)


if __name__ == "__main__":
    unittest.main(verbosity=2)
