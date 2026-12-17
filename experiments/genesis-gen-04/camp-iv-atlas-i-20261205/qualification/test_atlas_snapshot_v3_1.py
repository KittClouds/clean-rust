import importlib.util
from pathlib import Path
import unittest
from unittest.mock import patch

SCRIPT = Path(__file__).resolve().parents[1] / "scripts" / "atlas_supervisor_v3_1.py"
spec = importlib.util.spec_from_file_location("snapshot_v31", SCRIPT)
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)


class SnapshotControls(unittest.TestCase):
    def test_transient_missing_retries_whole_walk(self):
        with patch.object(Path, "is_dir", return_value=True), patch.object(module, "strict_walk", side_effect=[FileNotFoundError(), 37]) as walk, patch.object(module.time, "sleep"):
            self.assertEqual(module.sampled_dir_bytes(Path("root")), 37)
            self.assertEqual(walk.call_count, 2)

    def test_persistent_missing_fails_closed(self):
        with patch.object(Path, "is_dir", return_value=True), patch.object(module, "strict_walk", side_effect=FileNotFoundError()) as walk, patch.object(module.time, "sleep"):
            with self.assertRaises(FileNotFoundError):
                module.sampled_dir_bytes(Path("root"))
            self.assertEqual(walk.call_count, module.MAX_ATTEMPTS)

    def test_permission_error_is_not_retried(self):
        with patch.object(Path, "is_dir", return_value=True), patch.object(module, "strict_walk", side_effect=PermissionError()) as walk:
            with self.assertRaises(PermissionError):
                module.sampled_dir_bytes(Path("root"))
            self.assertEqual(walk.call_count, 1)

    def test_missing_root_fails_closed(self):
        with patch.object(Path, "is_dir", return_value=False), patch.object(module.time, "sleep"):
            with self.assertRaises(FileNotFoundError):
                module.sampled_dir_bytes(Path("root"))


if __name__ == "__main__":
    unittest.main()
