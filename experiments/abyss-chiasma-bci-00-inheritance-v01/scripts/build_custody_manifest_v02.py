from __future__ import annotations

import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "results" / "BCI-00-ARTIFACT-SHA256-MANIFEST-V02.json"
BASE = ROOT / "results" / "BCI-00-ARTIFACT-SHA256-MANIFEST-V01.json"
SUPPLEMENT = ROOT / "results" / "BCI-00-SUPPLEMENT-ADMISSION-V01.json"


def digest(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


base_hash = digest(BASE)
supplement_admission = json.loads(SUPPLEMENT.read_text(encoding="utf-8"))
entries = []
for path in sorted(p for p in ROOT.rglob("*") if p.is_file() and p != OUT):
    relative = path.relative_to(ROOT).as_posix()
    entries.append({"path": relative, "bytes": path.stat().st_size, "sha256": digest(path)})

manifest = {
    "schema": "CHIASMA-BCI00-CUSTODY-ARTIFACT-MANIFEST-V02",
    "campaign": "abyss-chiasma-bci-00-inheritance-v01",
    "qualification": "HOLD",
    "snapshot_kind": "complete local custody snapshot; this manifest excludes only itself",
    "supersedes_nothing": True,
    "base_manifest": {
        "path": "results/BCI-00-ARTIFACT-SHA256-MANIFEST-V01.json",
        "sha256": base_hash,
        "preserved_unchanged": True,
    },
    "supplement_zip_sha256": supplement_admission["source_zip_sha256"],
    "supplement_manifest_sha256": supplement_admission["manifest_sha256"],
    "entry_count": len(entries),
    "total_bytes": sum(entry["bytes"] for entry in entries),
    "entries": entries,
}
OUT.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
print(json.dumps({"manifest": str(OUT), "entries": len(entries), "sha256": digest(OUT)}, indent=2))
