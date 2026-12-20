import importlib.util
import os
import sqlite3
import unittest
from pathlib import Path


SOURCE = Path(__file__).with_name("hall_source.py")
os.environ.setdefault("LOCALAPPDATA", str(Path.home() / "AppData" / "Local"))
spec = importlib.util.spec_from_file_location("hall_source_candidate", SOURCE)
hall_source = importlib.util.module_from_spec(spec)
spec.loader.exec_module(hall_source)


class OwnerSegmentAdmissionTests(unittest.TestCase):
    def test_only_tagged_owner_scene_fragments_join_the_projection(self):
        db = sqlite3.connect(":memory:")
        db.execute(
            """CREATE TABLE notebook_entries(
                note_id TEXT, head_revision INTEGER, content_sha256 TEXT,
                note_type TEXT, domain TEXT, branch_id TEXT, authority TEXT,
                author_id TEXT, access_tier TEXT, archived_at_utc TEXT,
                deleted_at_utc TEXT, status TEXT, tags_json TEXT
            )"""
        )
        rows = [
            ("legacy", 1, "a", "scene_fragment", "writer_foxglove", "[]"),
            ("owner_segment", 2, "b", "scene_fragment", "orraenix-local-owner", '["phoenix_hall"]'),
            ("owner_unmarked", 1, "c", "scene_fragment", "orraenix-local-owner", "[]"),
            ("owner_index", 1, "d", "outline_spec", "orraenix-local-owner", '["phoenix_hall"]'),
        ]
        for note_id, revision, digest, kind, author, tags in rows:
            db.execute(
                "INSERT INTO notebook_entries VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?)",
                (note_id, revision, digest, kind, hall_source.DOMAIN, "main", "proposed",
                 author, "domain_shared", None, None, "active", tags),
            )
        admitted = hall_source.heads(db)
        self.assertEqual(set(admitted), {"legacy", "owner_segment"})
        self.assertEqual(admitted["owner_segment"], [2, "b", "scene_fragment"])


if __name__ == "__main__":
    unittest.main()
