"""Smoke tests of Stage 5 logic with invented assets and process results."""

from collections import Counter
from hashlib import sha256
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parent))
import label_matrix as matrix


PASS = "test check ... ok\ntest result: ok. 1 passed; 0 failed; 0 ignored; 0 measured; 0 filtered out"
FAIL = "test check ... FAILED\ntest result: FAILED. 0 passed; 1 failed; 0 ignored; 0 measured; 0 filtered out"


class LabelMatrixTest(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix="e012-stage5-synthetic-")
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name).resolve()
        self.source = self.root / "source"
        self.source.mkdir()
        self.work = self.root / "work"
        self.output = self.root / "output"
        self.spec = {
            "schema": "e012.pc.stage5-execution-input.v1",
            "source": str(self.source),
            "source_verifier": self.asset("verify", "fabricated verifier"),
            "source_manifest": self.asset("manifest", "fabricated source manifest"),
            "tools": dict.fromkeys(("python", "cargo", "git"), "synthetic-command"),
            "rustup_home": str(self.root), "cargo_home": str(self.root),
            "command_timeout_seconds": 1,
            "tasks": [],
        }
        for n in range(4):
            self.spec["tasks"].append({
                "task_id": f"{n:032x}",
                "action_ids_by_producer_ordinal": [11, 22, 33, 44],
                "patches": {name: self.asset(name, name) for name in matrix.VARIANTS},
                "visible": self.asset("visible", "fabricated visible checks"),
                "hidden": self.asset("hidden", "fabricated hidden checks"),
            })
        self.runs = Counter()

    def asset(self, name, text):
        path = self.root / name
        data = text.encode("utf-8")
        path.write_bytes(data)
        return {"path": str(path), "sha256": sha256(data).hexdigest()}

    def run_fake(self, *, visible_only=False, drift=False):
        def invoke(command, cwd, env, timeout, log_path):
            self.runs[log_path.stem] += 1
            if log_path.stem in ("source", "apply-check", "apply"):
                log_path.write_text("synthetic precheck")
                return 0, 1
            stem = cwd.parent.name
            task_id, variant = stem.split("-", 1)
            task = int(task_id, 16)
            is_reference = variant.startswith("reference-")
            ordinal = None if is_reference else int(variant.split("-")[2])
            success = (
                is_reference or (log_path.stem == "visible" and not visible_only)
                or (log_path.stem == "hidden" and ordinal is not None and ordinal < task)
            )
            if drift and stem.endswith("ordinal-0-r2") and log_path.stem == "hidden":
                success = not success
            log_path.write_text(PASS if success else FAIL)
            return (0 if success else 101), 1

        with patch.object(matrix, "invoke", side_effect=invoke):
            matrix.run_matrix(self.spec, self.root, self.work, self.output)

    def test_full_matrix_derives_empty_and_multiple_valid_sets(self):
        self.run_fake()
        self.assertEqual(self.runs, dict.fromkeys(("source", "apply-check", "apply", "visible", "hidden"), 40))
        output = json.loads((self.output / "label-matrix.json").read_bytes())
        self.assertEqual(list(output["derived_valid_sets"].values()),
                         [[], [11], [11, 22], [11, 22, 33]])
        with self.assertRaises(FileExistsError):
            self.run_fake()

    def test_two_copy_disagreement_refuses(self):
        with self.assertRaisesRegex(RuntimeError, "two-copy outcome mismatch"):
            self.run_fake(drift=True)
        self.assertFalse((self.output / "label-matrix.json").exists())

    def test_visible_only_failure_refuses(self):
        with self.assertRaisesRegex(RuntimeError, "without a hidden failure"):
            self.run_fake(visible_only=True)
        self.assertFalse((self.output / "label-matrix.json").exists())

    def test_compile_failure_is_not_test_failure(self):
        self.assertEqual(matrix.classify(101, "error[E0599]: missing API")[0], "RUNNER_FAIL")
        self.assertEqual(matrix.classify(101, FAIL)[0], "TEST_FAIL")


if __name__ == "__main__":
    unittest.main()
