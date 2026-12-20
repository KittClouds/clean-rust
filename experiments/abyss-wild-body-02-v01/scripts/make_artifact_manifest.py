"""Hash the frozen Wild Body II workspace, excluding this manifest itself."""
from __future__ import annotations

import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "WBII-ARTIFACT-HASH-MANIFEST-V01.json"

entries = []
for path in sorted(ROOT.rglob("*")):
    if not path.is_file() or path == OUTPUT:
        continue
    relative = path.relative_to(ROOT)
    if "__pycache__" in relative.parts or path.suffix == ".pyc":
        continue
    payload = path.read_bytes()
    entries.append(
        {
            "path": relative.as_posix(),
            "bytes": len(payload),
            "sha256": hashlib.sha256(payload).hexdigest(),
        }
    )

manifest = {
    "schema": "abyss.wild_body_ii.artifact_hash_manifest.v1",
    "campaign": "abyss-wild-body-02-v01",
    "local_artifact_root": str(ROOT).replace("\\", "/"),
    "files": len(entries),
    "bytes_total": sum(item["bytes"] for item in entries),
    "self_excluded": True,
    "excluded_generated_caches": ["**/__pycache__/**", "**/*.pyc"],
    "library_custody": "R02 registration links shared metadata only; local files remain in this workspace.",
    "entries": entries,
}
OUTPUT.write_text(json.dumps(manifest, sort_keys=True, indent=2) + "\n", encoding="utf-8")
print(
    json.dumps(
        {"output": str(OUTPUT), "files": manifest["files"], "bytes_total": manifest["bytes_total"], "self_excluded": True},
        sort_keys=True,
    )
)
