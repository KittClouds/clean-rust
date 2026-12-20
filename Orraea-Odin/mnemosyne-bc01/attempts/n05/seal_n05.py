from __future__ import annotations

import hashlib
import json
from pathlib import Path

D = Path(__file__).resolve().parent
MANIFEST = D / "N05-ARTIFACT-MANIFEST.json"
SIDECAR = D / "N05-ARTIFACT-MANIFEST.json.sha256"


def sha(p: Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for block in iter(lambda: f.read(8 * 1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


if MANIFEST.exists() or SIDECAR.exists():
    raise SystemExit("N05 manifest is append-only and already exists")

rows = []
for p in sorted(D.rglob("*")):
    if not p.is_file() or p in (MANIFEST, SIDECAR):
        continue
    rows.append({"path": p.relative_to(D).as_posix(), "bytes": p.stat().st_size, "sha256": sha(p)})

doc = {
    "schema": "northstar-n05-artifact-manifest-v1",
    "algorithm": "SHA-256",
    "authority": "proposed",
    "scientific_qualification": "HOLD",
    "artifact_count": len(rows),
    "self_reference_policy": "Manifest and its checksum sidecar are excluded to avoid a hash cycle; all other files under attempts/n05 are listed.",
    "mismatches": 0,
    "addenda": 0,
    "artifacts": rows,
}
payload = json.dumps(doc, sort_keys=True, indent=2, ensure_ascii=False) + "\n"
MANIFEST.write_text(payload, encoding="utf-8")
manifest_sha = sha(MANIFEST)
SIDECAR.write_text(manifest_sha + "  N05-ARTIFACT-MANIFEST.json\n", encoding="ascii")

actual = {p.relative_to(D).as_posix() for p in D.rglob("*") if p.is_file() and p not in (MANIFEST, SIDECAR)}
listed = {r["path"] for r in rows}
bad = []
for r in rows:
    p = D / r["path"]
    if not p.is_file() or p.stat().st_size != r["bytes"] or sha(p) != r["sha256"]:
        bad.append(r["path"])
if bad or actual != listed:
    raise SystemExit(f"manifest verification failed: mismatches={bad}, unlisted={sorted(actual-listed)}, missing={sorted(listed-actual)}")
if sha(MANIFEST) != manifest_sha:
    raise SystemExit("manifest changed during verification")
print(json.dumps({"artifacts": len(rows), "mismatches": 0, "unlisted": 0,
                  "manifest_sha256": manifest_sha, "sidecar_sha256": sha(SIDECAR)}, sort_keys=True))
