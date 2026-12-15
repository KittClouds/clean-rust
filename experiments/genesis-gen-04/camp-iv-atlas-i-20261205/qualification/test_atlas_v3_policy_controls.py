from __future__ import annotations

import importlib.util
import json
from pathlib import Path
import tempfile
from types import SimpleNamespace
import unittest

ROOT = Path(__file__).resolve().parents[1]
SUPERVISOR_PATH = ROOT / "scripts" / "atlas_supervisor_v3.py"
GATE_PATH = ROOT / "scripts" / "atlas_bound_run_v3.py"


def load(name: str, path: Path):
    spec = importlib.util.spec_from_file_location(name, path)
    if spec is None or spec.loader is None:
        raise RuntimeError(f"cannot import {path}")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


supervisor = load("atlas_supervisor_v3_test", SUPERVISOR_PATH)
gate = load("atlas_bound_run_v3_test", GATE_PATH)


def policy(directory: Path) -> dict:
    return {
        "schema": "genesis.atlas.campaign-policy/v1",
        "campaign_id": "MONOLITH-IV-ATLAS-I-V01",
        "ledger": str(directory / "ledger.jsonl"),
        "output_root": str(directory / "output"),
        "accounting_roots": [str(directory / "output"), str(directory / "target")],
        "limits": {
            "output_ceiling": 1000,
            "commit_limit": 4096,
            "disk_growth_limit": 8000,
            "cumulative_seconds": 500,
            "write_transfer_limit_bytes": 8000,
        },
        "resource_offsets": {
            "output_bytes": 20,
            "disk_bytes": 30,
            "supervised_seconds": 40.0,
            "known_write_bytes": 50,
            "unknown_write_invocations": 2,
        },
    }


def args_for(value: dict, policy_path: Path, digest: str):
    return SimpleNamespace(
        campaign_id=value["campaign_id"], campaign_policy=str(policy_path), policy_sha256=digest,
        ledger=value["ledger"], output_root=value["output_root"],
        accounting_root=[value["accounting_roots"][1]],
        output_ceiling=value["limits"]["output_ceiling"],
        commit_limit=value["limits"]["commit_limit"],
        disk_growth_limit=value["limits"]["disk_growth_limit"],
        cumulative_seconds=value["limits"]["cumulative_seconds"],
        write_transfer_limit=value["limits"]["write_transfer_limit_bytes"],
    )


class CampaignPolicyTests(unittest.TestCase):
    def test_supervisor_accepts_exact_digest_and_limits(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            value = policy(folder)
            path = folder / "policy.json"
            path.write_text(json.dumps(value), encoding="utf-8")
            digest = supervisor.sha256_file(path)
            parsed, observed = supervisor.validate_policy(args_for(value, path, digest))
            self.assertEqual(parsed["campaign_id"], value["campaign_id"])
            self.assertEqual(observed, digest)

    def test_supervisor_rejects_changed_limit_even_below_owner_ceiling(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            value = policy(folder)
            path = folder / "policy.json"
            path.write_text(json.dumps(value), encoding="utf-8")
            digest = supervisor.sha256_file(path)
            args = args_for(value, path, digest)
            args.commit_limit += 1
            with self.assertRaisesRegex(ValueError, "limits differ"):
                supervisor.validate_policy(args)

    def test_header_and_invocations_carry_immutable_policy_identity(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            value = policy(folder)
            supervisor.CURRENT_POLICY = value
            supervisor.CURRENT_POLICY_SHA256 = "a" * 64
            header = supervisor._enrich_header({"record_type": "campaign_header"})
            invocation = supervisor._enrich_header({"record_type": "invocation_start"})
            self.assertEqual(header["campaign_id"], value["campaign_id"])
            self.assertEqual(header["campaign_policy_sha256"], "a" * 64)
            self.assertEqual(invocation["campaign_policy_sha256"], "a" * 64)

    def test_historical_unknown_write_count_cannot_be_omitted(self):
        value = policy(Path("D:/atlas"))
        supervisor.CURRENT_POLICY = value
        del value["resource_offsets"]["unknown_write_invocations"]
        with self.assertRaisesRegex(ValueError, "unknown write measurements"):
            supervisor._verify_previous_usage([], value["limits"])

    def test_existing_campaign_pin_refuses_replacement_policy(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            ledger = folder / "ledger.jsonl"
            expected_policy = policy(folder)
            header = {
                "record_type": "campaign_header",
                "output_root": expected_policy["output_root"],
                "accounting_roots": expected_policy["accounting_roots"],
                "campaign_id": expected_policy["campaign_id"],
                "campaign_policy_sha256": "b" * 64,
                "campaign_limits": expected_policy["limits"],
            }
            ledger.write_text(json.dumps(header) + "\n", encoding="utf-8")
            supervisor.CURRENT_POLICY = expected_policy
            supervisor.CURRENT_POLICY_SHA256 = "a" * 64
            result = supervisor.run_locked_v3(
                SimpleNamespace(), [], ledger, Path(expected_policy["output_root"]),
                [Path(item) for item in expected_policy["accounting_roots"]],
            )
            self.assertEqual(result, supervisor.base.EXIT_BINDING_REFUSED)

    def test_strict_directory_accounting_returns_known_byte_total(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "payload.bin").write_bytes(b"12345")
            self.assertEqual(supervisor.strict_dir_bytes(root), 5)

    def test_gate_requires_confirmed_empty_job(self):
        row = {
            "record_type": "invocation", "invocation_index": 1,
            "supervisor_version": "atlas-supervisor/v3",
            "job_empty_confirmed": False, "job_active_processes_final": 1,
        }
        manifest = {"campaign_policy_sha256": "a" * 64}
        rows = [{"record_type": "invocation_start", "invocation_index": 1}, row]
        with self.assertRaisesRegex(gate.base.GateRefusal, "descendant termination"):
            gate.assert_row_qualified_v3(manifest, rows, 1, 0)

    def test_gate_rejects_postflight_violation_even_if_child_was_zero(self):
        row = {
            "record_type": "invocation", "invocation_index": 1,
            "supervisor_version": "atlas-supervisor/v3",
            "campaign_policy_sha256": "a" * 64,
            "job_empty_confirmed": True, "job_active_processes_final": 0,
            "write_measurement_complete": True,
            "postflight_violations": ["disk_growth_limit_crossed"],
        }
        manifest = {"campaign_policy_sha256": "a" * 64}
        rows = [{"record_type": "invocation_start", "invocation_index": 1}, row]
        with self.assertRaisesRegex(gate.base.GateRefusal, "postflight detected"):
            gate.assert_row_qualified_v3(manifest, rows, 1, 0)

    def test_gate_refuses_manifest_ledger_path_rewrite(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            value = policy(folder)
            path = folder / "policy.json"
            path.write_text(json.dumps(value, sort_keys=True, separators=(",", ":")), encoding="utf-8")
            digest = supervisor.sha256_file(path)
            manifest = {
                "campaign_id": value["campaign_id"],
                "ledger": str(folder / "replacement-ledger.jsonl"),
                "output_root": value["output_root"],
                "accounting_roots": [str(folder / "target")],
                "limits": value["limits"],
                "resource_offsets": value["resource_offsets"],
                "bindings": [{"path": str(path), "sha256": digest}],
                "campaign_policy_path": str(path),
                "campaign_policy_sha256": digest,
            }
            with self.assertRaisesRegex(gate.base.GateRefusal, "ledger path differs"):
                gate.verify_campaign_policy(manifest)


if __name__ == "__main__":
    unittest.main(verbosity=2)
