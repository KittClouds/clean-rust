from __future__ import annotations

import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parent
MANIFEST = ROOT / "ARTIFACT-SHA256-MANIFEST-V01.json"
EXCLUDED = {"ORRAENIX-ADMISSION-V01.md", "ORRAENIX-RUN-METADATA-V01.md"}


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


files = []
for path in sorted(ROOT.rglob("*")):
    if not path.is_file() or path == MANIFEST or path.name in EXCLUDED:
        continue
    if "__pycache__" in path.parts or path.suffix == ".pyc":
        continue
    files.append({
        "path": path.relative_to(ROOT).as_posix(),
        "bytes": path.stat().st_size,
        "sha256": sha256(path),
    })

manifest = {
    "schema": "chimera.bci00.artifact_manifest.v1",
    "campaign": "chimera-bci-00-inheritance-v01",
    "hashing": "client-computed SHA-256 over exact local file bytes",
    "self_hash_excluded": True,
    "registration_drafts_excluded": sorted(EXCLUDED),
    "artifacts": files,
}
MANIFEST.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
print(json.dumps({"manifest": str(MANIFEST), "artifacts": len(files)}, indent=2))

