"""Synthetic controls for compact supervisor transport and dependency census."""
import importlib.util
from pathlib import Path
import sys
import unittest
from unittest.mock import patch

SCRIPTS = Path(__file__).resolve().parents[1] / "scripts"
sys.path.insert(0, str(SCRIPTS))
spec = importlib.util.spec_from_file_location("atlas_gate_handoff_test", SCRIPTS / "atlas_bound_run_v9.py")
gate = importlib.util.module_from_spec(spec)
spec.loader.exec_module(gate)


class Controls(unittest.TestCase):
    def test_compact_transport(self):
        command = gate.compact_supervisor_args({"python_executable": sys.executable}, Path("manifest"), "a" * 64)
        self.assertEqual(len(command), 4)
        self.assertTrue(command[1].endswith("atlas_supervisor_handoff_v01.py"))
        self.assertEqual(command[-1], "a" * 64)

    def test_changed_dependency_refused(self):
        closure = {"path": str(gate.deps.RECEIPT), "sha256": gate.tree.sha256_file(gate.deps.RECEIPT)}
        with patch.object(gate.deps, "census", return_value={"changed": True}):
            with self.assertRaises(gate.base.GateRefusal):
                gate.verify_tree({"source_tree": {}, "dependency_census": closure})

    def test_census_identity_refused(self):
        with self.assertRaises(gate.base.GateRefusal):
            gate.verify_tree({"source_tree": {}, "dependency_census": {
                "path": str(gate.deps.RECEIPT), "sha256": "0" * 64}})


if __name__ == "__main__":
    unittest.main(verbosity=2)
