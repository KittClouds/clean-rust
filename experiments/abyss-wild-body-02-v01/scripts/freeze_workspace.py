"""Verify the D23 manifest and mark campaign files read-only for review."""
from __future__ import annotations

import hashlib
import json
import stat
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MANIFEST_PATH = ROOT / "WBII-ARTIFACT-HASH-MANIFEST-V01.json"
manifest = json.loads(MANIFEST_PATH.read_text(encoding="utf-8"))
entries = manifest["entries"]
listed = {item["path"] for item in entries}
actual = set()
for path in ROOT.rglob("*"):
    if not path.is_file() or path == MANIFEST_PATH:
        continue
    relative = path.relative_to(ROOT)
    if "__pycache__" in relative.parts or path.suffix == ".pyc":
        continue
    actual.add(relative.as_posix())
if actual != listed:
    raise SystemExit(f"manifest inventory mismatch: missing={sorted(actual-listed)[:5]} extra={sorted(listed-actual)[:5]}")

for item in entries:
    path = ROOT / Path(item["path"])
    payload = path.read_bytes()
    if len(payload) != item["bytes"] or hashlib.sha256(payload).hexdigest() != item["sha256"]:
        raise SystemExit(f"manifest digest mismatch: {item['path']}")

for item in entries:
    path = ROOT / Path(item["path"])
    path.chmod(path.stat().st_mode & ~stat.S_IWRITE)
MANIFEST_PATH.chmod(MANIFEST_PATH.stat().st_mode & ~stat.S_IWRITE)

if any((ROOT / Path(item["path"])).stat().st_mode & stat.S_IWRITE for item in entries):
    raise SystemExit("one or more campaign files remain writable")
if MANIFEST_PATH.stat().st_mode & stat.S_IWRITE:
    raise SystemExit("artifact manifest remains writable")
print(json.dumps({"frozen": True, "files": len(entries) + 1, "manifest_self_excluded": True}, sort_keys=True))
