from __future__ import annotations

import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MANIFEST = ROOT / "results" / "ARTIFACT-SHA256-MANIFEST-V01.json"
manifest = json.loads(MANIFEST.read_text(encoding="utf-8"))
mismatches = []


def check(path: Path, expected_bytes: int, expected_hash: str) -> None:
    if not path.is_file():
        mismatches.append({"path": str(path), "error": "missing"})
        return
    payload = path.read_bytes()
    actual_hash = hashlib.sha256(payload).hexdigest()
    if len(payload) != expected_bytes or actual_hash != expected_hash:
        mismatches.append({"path": str(path), "error": "size or SHA-256 mismatch"})


for entry in manifest["entries"]:
    check(ROOT / Path(entry["path"]), entry["bytes"], entry["sha256"])
for entry in manifest["external_release_executables"]:
    check(Path(entry["path"]), entry["bytes"], entry["sha256"])

actual_local = {
    path.relative_to(ROOT).as_posix()
    for path in ROOT.rglob("*")
    if path.is_file() and path != MANIFEST
}
declared_local = {entry["path"] for entry in manifest["entries"]}
if actual_local != declared_local:
    mismatches.append({
        "error": "local workspace inventory changed after snapshot",
        "unlisted": sorted(actual_local - declared_local),
        "missing_from_disk": sorted(declared_local - actual_local),
    })

result = {
    "verification": "PASS" if not mismatches else "FAIL",
    "local_entries_checked": len(manifest["entries"]),
    "external_executables_checked": len(manifest["external_release_executables"]),
    "mismatch_count": len(mismatches),
    "mismatches": mismatches,
}
print(json.dumps(result, indent=2))
raise SystemExit(0 if not mismatches else 1)
