import importlib.util
from pathlib import Path
import stat
from types import SimpleNamespace
import unittest
from unittest.mock import MagicMock, patch

SCRIPT = Path(__file__).resolve().parents[1] / "scripts" / "atlas_supervisor_v3_2.py"
spec = importlib.util.spec_from_file_location("snapshot_v32", SCRIPT)
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)


def entry(mode, size=0, error=None):
    obj = MagicMock(path="root/item")
    if error:
        obj.stat.side_effect = error
    else:
        obj.stat.return_value = SimpleNamespace(st_mode=mode, st_size=size)
    return obj


class SnapshotControls(unittest.TestCase):
    def test_retained_files_count_and_vanished_is_reported(self):
        scan = MagicMock()
        scan.__enter__.return_value = [entry(stat.S_IFREG, 37), entry(0, error=FileNotFoundError())]
        with patch.object(module.os, "scandir", return_value=scan):
            self.assertEqual(module.sampled_dir_bytes(Path("root")), 37)

    def test_missing_root_fails_closed(self):
        with patch.object(module.os, "scandir", side_effect=FileNotFoundError()):
            with self.assertRaises(FileNotFoundError):
                module.sampled_dir_bytes(Path("root"))

    def test_permission_error_fails_closed(self):
        with patch.object(module.os, "scandir", side_effect=PermissionError()):
            with self.assertRaises(PermissionError):
                module.sampled_dir_bytes(Path("root"))

    def test_symlink_rejected(self):
        scan = MagicMock()
        scan.__enter__.return_value = [entry(stat.S_IFLNK)]
        with patch.object(module.os, "scandir", return_value=scan):
            with self.assertRaises(OSError):
                module.sampled_dir_bytes(Path("root"))


if __name__ == "__main__":
    unittest.main()
