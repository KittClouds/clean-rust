import hashlib
import json
from pathlib import Path

root = Path(__file__).resolve().parents[1]
output = root / "results" / "BCI-00-ARTIFACT-SHA256-MANIFEST-V01.json"
excluded = {
    output.relative_to(root).as_posix(),
    "results/BCI-00-ORRAENIX-REGISTRATION-READBACK-V01.json",
}
files = []
for path in sorted(p for p in root.rglob("*") if p.is_file()):
    rel = path.relative_to(root).as_posix()
    if rel in excluded:
        continue
    data = path.read_bytes()
    files.append({
        "path": rel,
        "bytes": len(data),
        "sha256": hashlib.sha256(data).hexdigest(),
    })
manifest = {
    "schema": "CHIASMA-BCI00-ARTIFACT-SHA256-MANIFEST-V01",
    "campaign": "abyss-chiasma-bci-00-inheritance-v01",
    "status": "partial",
    "qualification": "HOLD",
    "scope_note": "No BCI-01 execution or integration; V02 packet and stored-f32 implementation evidence remain open.",
    "self_hash_excluded": True,
    "post_registration_readback_excluded": True,
    "files": files,
}
output.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
print(json.dumps({
    "manifest_path": output.as_posix(),
    "listed_files": len(files),
    "manifest_sha256": hashlib.sha256(output.read_bytes()).hexdigest()
}, indent=2))
