"""Synthetic negative tests for the production public-tree verifier."""

from hashlib import sha256
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

from verify_relay_source_v02 import verify


class WindowsLinkCountTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        root = Path(self.temp.name)
        self.source = root / "source"
        self.source.mkdir()
        self.manifest = root / "source-manifest.tsv"
        self.child = self.source / "data"
        self.outside = root / "elsewhere"
        self.data = b"ordinary synthetic file"
        self.manifest.write_text(
            f"{sha256(self.data).hexdigest()}\t{len(self.data)}\tdata\n", encoding="ascii",
        )

    def test_regular_file_is_verified(self):
        self.child.write_bytes(self.data)
        self.assertEqual(os.lstat(self.child).st_nlink, 1)
        self.assertEqual(verify(self.manifest, self.source), 1)

    def test_modified_regular_file_is_denied(self):
        self.child.write_bytes(b"x" * len(self.data))
        with self.assertRaisesRegex(ValueError, "SOURCE_CONTENT_MISMATCH"):
            verify(self.manifest, self.source)

    def test_hardlink_is_denied_even_when_hash_and_size_match(self):
        self.outside.write_bytes(self.data)
        os.link(self.outside, self.child)
        self.assertEqual(os.lstat(self.child).st_nlink, 2)
        with self.assertRaisesRegex(ValueError, "NON_REGULAR_SOURCE_FILE"):
            verify(self.manifest, self.source)

    def test_symlink_is_denied_even_when_target_hash_and_size_match(self):
        self.outside.write_bytes(self.data)
        try:
            self.child.symlink_to(self.outside)
        except OSError:
            self.skipTest("the ordinary Windows token cannot create symlinks")
        with self.assertRaisesRegex(ValueError, "SOURCE_REPARSE_POINT|NON_REGULAR_SOURCE_FILE"):
            verify(self.manifest, self.source)

    @unittest.skipUnless(os.name == "nt", "directory junctions are specific to Windows")
    def test_directory_junction_reparse_point_is_denied(self):
        self.outside.mkdir()
        cmd = Path(os.environ["SystemRoot"]) / "System32/cmd.exe"
        subprocess.run([str(cmd), "/d", "/c", "mklink", "/J", str(self.child), str(self.outside)],
                       check=True, capture_output=True)
        try:
            with self.assertRaisesRegex(ValueError, "SOURCE_REPARSE_POINT"):
                verify(self.manifest, self.source)
        finally:
            self.child.rmdir()


if __name__ == "__main__":
    unittest.main()
