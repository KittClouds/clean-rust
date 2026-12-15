from __future__ import annotations

import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MANIFEST = ROOT / "results" / "BCI-00-ARTIFACT-SHA256-MANIFEST-V02.json"
manifest = json.loads(MANIFEST.read_text(encoding="utf-8"))
mismatches = []
for entry in manifest["entries"]:
    path = ROOT / Path(entry["path"])
    if not path.is_file():
        mismatches.append({"path": entry["path"], "error": "missing"})
        continue
    payload = path.read_bytes()
    digest = hashlib.sha256(payload).hexdigest()
    if len(payload) != entry["bytes"] or digest != entry["sha256"]:
        mismatches.append({"path": entry["path"], "error": "size or SHA-256 mismatch"})

actual = {
    path.relative_to(ROOT).as_posix()
    for path in ROOT.rglob("*")
    if path.is_file() and path != MANIFEST
}
declared = {entry["path"] for entry in manifest["entries"]}
if actual != declared:
    mismatches.append({
        "error": "local file inventory changed after manifest snapshot",
        "unlisted": sorted(actual - declared),
        "missing_from_disk": sorted(declared - actual),
    })

result = {
    "verification": "PASS" if not mismatches else "FAIL",
    "entries_checked": len(manifest["entries"]),
    "mismatch_count": len(mismatches),
    "mismatches": mismatches,
}
print(json.dumps(result, indent=2))
raise SystemExit(0 if not mismatches else 1)
