from __future__ import annotations

import importlib.util
from pathlib import Path
import sys
import unittest

SCRIPT = Path(__file__).resolve().parents[1] / "scripts" / "atlas_bound_run_v2.py"
SPEC = importlib.util.spec_from_file_location("atlas_bound_run_v2", SCRIPT)
gate = importlib.util.module_from_spec(SPEC)
assert SPEC and SPEC.loader
SPEC.loader.exec_module(gate)


def binding(path: Path) -> dict:
    return {"path": str(path.resolve()), "sha256": gate.sha256_file(path)}


def fixture(stop_reason: str | None = None, output_crossed: bool = False) -> tuple[dict, list[dict]]:
    manifest_path = Path(__file__).resolve()
    python_path = Path(sys.executable).resolve()
    supervisor_path = gate.SUPERVISOR.resolve()
    gate_path = SCRIPT.resolve()
    manifest = {
        "run_id": "synthetic-ledger-qualification-control",
        "ledger": "synthetic-ledger.jsonl",
        "output_root": "D:/atlas-output",
        "accounting_roots": ["D:/atlas-output", "D:/atlas-target"],
        "limits": {
            "output_ceiling": gate.GIB - 100,
            "disk_growth_limit": 8 * gate.GIB - 200,
            "commit_limit": 4 * gate.GIB,
            "cumulative_seconds": 5300,
            "write_transfer_limit_bytes": 2 * gate.GIB,
        },
        "resource_offsets": {
            "output_bytes": 100,
            "disk_bytes": 200,
            "supervised_seconds": 100,
            "known_write_bytes": 4096,
            "unknown_write_invocations": 1,
        },
        "bindings": [binding(python_path)],
        "command": [str(python_path), "synthetic_child.py"],
        "python_executable": str(python_path),
        "supervisor_sha256": gate.sha256_file(supervisor_path),
        "gate_sha256": gate.sha256_file(gate_path),
        "_manifest_path": str(manifest_path),
        "_manifest_sha256": gate.sha256_file(manifest_path),
    }
    checks = [
        *manifest["bindings"],
        {"path": str(supervisor_path), "sha256": manifest["supervisor_sha256"]},
        {"path": str(gate_path), "sha256": manifest["gate_sha256"]},
        {"path": str(manifest_path), "sha256": manifest["_manifest_sha256"]},
    ]
    row = {
        "record_type": "invocation",
        "supervisor_sha256": manifest["supervisor_sha256"],
        "supervisor_version": "atlas-supervisor/v2",
        "refused": False,
        "child_launched": True,
        "reconciled": False,
        "exit_code": 0,
        "stop_reason": stop_reason,
        "output_ceiling_crossed": output_crossed,
        "commit_limit_bytes": manifest["limits"]["commit_limit"],
        "job_peak_commit_bytes": 1024 * 1024,
        "job_commit_limit_readback_bytes": manifest["limits"]["commit_limit"],
        "output_high_water_bytes": 1000,
        "disk_growth_high_water_bytes": 2000,
        "cumulative_seconds_after": 500.0,
        "write_transfer_bytes": 10_000,
        "write_delete_exposure_bytes": 9_000,
        "invocation_index": 7,
        "binding_checks": [
            {
                "path": check["path"],
                "expected_sha256": check["sha256"],
                "observed_sha256": check["sha256"],
                "match": True,
            }
            for check in checks
        ],
    }
    start = {"record_type": "invocation_start", "invocation_index": 7}
    return manifest, [start, row]


class LedgerQualificationTests(unittest.TestCase):
    def test_clean_ledger_row_qualifies_and_keeps_unknown_prior_writes_visible(self) -> None:
        manifest, rows = fixture()
        result = gate.assert_row_qualified(manifest, rows, 7, 0)
        self.assertTrue(result["qualified"])
        self.assertEqual(result["unknown_prior_write_invocations"], 1)
        self.assertEqual(result["known_job_write_transfer_cumulative_bytes"], 14_096)

    def test_t3_zero_exit_with_output_crossing_is_rejected(self) -> None:
        manifest, rows = fixture("output_ceiling_crossed_at_exit", True)
        with self.assertRaisesRegex(gate.GateRefusal, "stop reason or output-ceiling crossing"):
            gate.assert_row_qualified(manifest, rows, 7, 0)

    def test_nonzero_exit_is_rejected_even_without_resource_stop(self) -> None:
        manifest, rows = fixture()
        with self.assertRaisesRegex(gate.GateRefusal, "wrapper exit"):
            gate.assert_row_qualified(manifest, rows, 7, 101)

    def test_manifest_cannot_expand_any_owner_ceiling(self) -> None:
        manifest, _ = fixture()
        manifest["limits"]["disk_growth_limit"] = 9 * gate.GIB
        with self.assertRaisesRegex(gate.GateRefusal, "exceeds the Owner-authorized ceiling"):
            gate.validate_limits(manifest)

    def test_unknown_job_write_measurement_is_not_zeroed(self) -> None:
        manifest, rows = fixture()
        rows[1]["write_transfer_bytes"] = None
        with self.assertRaisesRegex(gate.GateRefusal, "write exposure is unknown"):
            gate.assert_row_qualified(manifest, rows, 7, 0)

    def test_float_byte_ceiling_is_rejected(self) -> None:
        manifest, _ = fixture()
        manifest["limits"]["output_ceiling"] = 1024.5
        with self.assertRaisesRegex(gate.GateRefusal, "integer byte count"):
            gate.validate_limits(manifest)

    def test_float_byte_offset_is_rejected(self) -> None:
        manifest, _ = fixture()
        manifest["resource_offsets"]["disk_bytes"] = 20.5
        with self.assertRaisesRegex(gate.GateRefusal, "nonnegative integer"):
            gate.validate_limits(manifest)

    def test_binding_checks_require_expected_and_observed_digest_fields(self) -> None:
        manifest, rows = fixture()
        rows[1]["binding_checks"][0]["observed_sha256"] = "0" * 64
        with self.assertRaisesRegex(gate.GateRefusal, "ledger binding checks"):
            gate.assert_row_qualified(manifest, rows, 7, 0)

    def test_rustc_must_be_in_bound_file_set(self) -> None:
        manifest, _ = fixture()
        manifest["environment"] = {"RUSTC": "D:/toolchain/rustc.exe"}
        with self.assertRaisesRegex(gate.GateRefusal, "exactly bound"):
            gate.validate_environment(manifest)

    def test_optional_job_write_stop_can_be_disabled_without_discarding_measurement(self) -> None:
        manifest, _ = fixture()
        manifest["limits"]["write_transfer_limit_bytes"] = 0
        gate.validate_limits(manifest)
        self.assertEqual(manifest["limits"]["write_transfer_limit_bytes"], 0)

    def test_environment_fingerprint_does_not_expose_values_and_detects_drift(self) -> None:
        expected = gate.environment_fingerprint()
        self.assertEqual(set(expected), {"names", "sha256"})
        self.assertEqual(expected, gate.environment_fingerprint())
        manifest = {"environment_fingerprint": {"names": [], "sha256": "0" * 64}}
        with self.assertRaisesRegex(gate.GateRefusal, "environment fingerprint differs"):
            gate.verify_environment_fingerprint(manifest)


if __name__ == "__main__":
    unittest.main(verbosity=2)
