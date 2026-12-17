from __future__ import annotations

import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "results" / "ARTIFACT-SHA256-MANIFEST-V02.json"
PREVIOUS = ROOT / "results" / "ARTIFACT-SHA256-MANIFEST-V01.json"
TARGET = Path(r"D:\abyss-chiasma-bci00r-target\release")
EXECUTABLES = [
    TARGET / "emit-fixtures.exe",
    TARGET / "deps" / "emit_fixtures-3ab897fe8279c125.exe",
    TARGET / "deps" / "chiasma_bci00r-3e63d5913e5a3de3.exe",
    TARGET / "deps" / "bound_construction-0a08c1bb12641cea.exe",
]


def digest(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


entries = []
for path in sorted(p for p in ROOT.rglob("*") if p.is_file() and p != OUT):
    entries.append({
        "path": path.relative_to(ROOT).as_posix(),
        "bytes": path.stat().st_size,
        "sha256": digest(path),
    })
runtime = [
    {"path": str(path), "bytes": path.stat().st_size, "sha256": digest(path)}
    for path in EXECUTABLES
]
manifest = {
    "schema": "CHIASMA-BCI00R-ARTIFACT-SHA256-MANIFEST-V02",
    "campaign": "abyss-chiasma-bci-00-r-v01",
    "qualification": "HOLD",
    "snapshot_kind": "current local workspace plus explicitly listed D: release executables; excludes this manifest only",
    "prior_manifest": {
        "path": "results/ARTIFACT-SHA256-MANIFEST-V01.json",
        "sha256": digest(PREVIOUS),
        "preserved_unchanged": True,
        "supersedes_nothing": True,
    },
    "local_entry_count": len(entries),
    "local_total_bytes": sum(entry["bytes"] for entry in entries),
    "entries": entries,
    "external_release_executables": runtime,
    "external_binary_custody_note": "Release executables remain under D: Cargo target; no binary upload or permanent Library custody.",
    "secondary_C_target": {
        "path": "target/",
        "files": 26,
        "bytes": 7376109,
        "disposition": "preserved duplicate test output and hashed among local entries",
    },
}
OUT.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
print(json.dumps({"manifest": str(OUT), "local_entries": len(entries), "sha256": digest(OUT)}, indent=2))
