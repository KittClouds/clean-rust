from __future__ import annotations

import ctypes
import importlib.util
import os
from pathlib import Path
import stat
import sys
from types import SimpleNamespace
import unittest
from unittest.mock import MagicMock, patch

ROOT = Path(__file__).resolve().parents[1]


def load(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


sup = load("atlas_sup_test_v33", ROOT / "scripts" / "atlas_supervisor_v3_4.py")
gate = load("atlas_gate_test_v7", ROOT / "scripts" / "atlas_bound_run_v8.py")


class Controls(unittest.TestCase):
    def test_write_bound_never_subtracts_prior_output(self):
        self.assertEqual(sup.write_delete_bound(37, True), 37)
        self.assertIsNone(sup.write_delete_bound(37, False))

    def test_source_tree_membership_mismatch_refused(self):
        expected = {"identifier": "x", "file_count": 1, "total_bytes": 3, "tree_digest_sha256": "a"}
        with patch.object(gate.tree, "build_manifest", return_value=expected | {"file_count": 2}):
            with self.assertRaises(gate.base.GateRefusal):
                gate.verify_tree({"source_tree": expected | {"path": "root"}})

    def test_locked_reserve_refuses_before_launch(self):
        sup.CURRENT_POLICY = {"campaign_id": "test"}
        sup.CURRENT_POLICY_SHA256 = "a" * 64
        args = SimpleNamespace(disk_growth_limit=(16 << 20) + 10)
        with patch.object(sup.base, "load_ledger", return_value=({"disk_baseline_bytes": 0}, [])), \
             patch.object(sup, "strict_roots_bytes", return_value=10):
            self.assertEqual(sup.run_locked_v3(args, [], Path("ledger"), Path("out"), []),
                             sup.base.EXIT_BINDING_REFUSED)

    def test_snapshot_records_vanished_entry(self):
        scan = MagicMock()
        vanished = MagicMock()
        vanished.stat.side_effect = FileNotFoundError()
        retained = MagicMock()
        retained.stat.return_value = SimpleNamespace(st_mode=stat.S_IFREG, st_size=37)
        scan.__enter__.return_value = [vanished, retained]
        with patch.object(sup.os, "scandir", return_value=scan):
            self.assertEqual(sup.strict_dir_bytes(Path("root")), 37)
        self.assertGreater(sum(sup.SNAPSHOT_RACES.values()), 0)

    def test_missing_root_and_permission_fail_closed(self):
        for error in (FileNotFoundError(), PermissionError()):
            with patch.object(sup.os, "scandir", side_effect=error):
                with self.assertRaises(type(error)):
                    sup.strict_dir_bytes(Path("root"))

    def test_missing_transitive_binding_refused(self):
        with patch.object(gate, "original_bindings", return_value=[]):
            with self.assertRaises(gate.base.GateRefusal):
                gate.verify_bindings({}, Path("manifest"), "0" * 64)

    def test_missing_policy_or_snapshot_refused(self):
        row = {"record_type": "invocation", "invocation_index": 1,
               "supervisor_version": "atlas-supervisor/v3.4"}
        with self.assertRaises(gate.base.GateRefusal):
            gate.assert_qualified({"campaign_policy_sha256": "a" * 64}, [row], 1, 0)

    def test_incomplete_prior_write_is_unknown(self):
        row = {"record_type": "invocation", "invocation_index": 2,
               "supervisor_version": "atlas-supervisor/v3.4", "campaign_policy_sha256": "a" * 64,
               "retained_snapshot_atomic": False, "retained_snapshot_postflight_clean": True,
               "retained_snapshot_vanished_by_root": {}, "child_launched": True,
               "write_measurement_complete": True, "write_transfer_bytes": 7}
        prior = {"record_type": "invocation", "invocation_index": 1, "child_launched": True,
                 "write_measurement_complete": False, "write_transfer_bytes": 999}
        manifest = {"campaign_policy_sha256": "a" * 64,
                    "resource_offsets": {"known_write_bytes": 10, "unknown_write_invocations": 3}}
        with patch.object(gate, "original_assert", return_value={}):
            result = gate.assert_qualified(manifest, [prior, row], 2, 0)
        self.assertEqual(result["known_job_write_transfer_cumulative_bytes"], 17)
        self.assertEqual(result["unknown_prior_write_invocations"], 4)

    @unittest.skipUnless(os.name == "nt", "Windows Job Object cleanup control")
    def test_failed_assignment_terminates_suspended_process(self):
        progress = {}
        args = SimpleNamespace(commit_limit=64 << 20)
        with patch.object(sup.base.kernel32, "AssignProcessToJobObject", return_value=0):
            with self.assertRaises(OSError):
                sup.launch_and_supervise([sys.executable, "-c", "raise SystemExit(99)"],
                                         Path("unused"), [], {}, {"output_bytes_cumulative": 0, "disk_growth_cumulative": 0}, args, progress)
        self.assertGreater(progress["root_pid"], 0)
        kernel = ctypes.WinDLL("kernel32", use_last_error=True)
        kernel.OpenProcess.argtypes = [ctypes.wintypes.DWORD, ctypes.wintypes.BOOL, ctypes.wintypes.DWORD]
        kernel.OpenProcess.restype = ctypes.wintypes.HANDLE
        kernel.WaitForSingleObject.argtypes = [ctypes.wintypes.HANDLE, ctypes.wintypes.DWORD]
        kernel.CloseHandle.argtypes = [ctypes.wintypes.HANDLE]
        handle = kernel.OpenProcess(0x100000, False, progress["root_pid"])
        if handle:
            try:
                self.assertEqual(kernel.WaitForSingleObject(handle, 1000), 0)
            finally:
                kernel.CloseHandle(handle)


if __name__ == "__main__":
    unittest.main(verbosity=2)
