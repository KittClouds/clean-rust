"""Refresh the append-only local inventory after a009 closeout."""
import hashlib
import json
from pathlib import Path


BASE = Path(__file__).resolve().parents[4]
ROOT = BASE / "experiments" / "mnemosyne-bc01"
MANIFEST = ROOT / "MNEM-BC01-EXPLORATION-MANIFEST.json"
SIDECAR = ROOT / "MNEM-BC01-EXPLORATION-MANIFEST.json.sha256"
old = json.loads(MANIFEST.read_text(encoding="utf-8"))
external = [item for item in old["artifacts"] if len(item["path"]) > 2 and item["path"][1] == ":"]
artifacts = []
for path in sorted(ROOT.rglob("*")):
    if not path.is_file() or "__pycache__" in path.parts:
        continue
    if path in (MANIFEST, SIDECAR):
        continue
    raw = path.read_bytes()
    artifacts.append({
        "path": str(path.relative_to(BASE)),
        "bytes": len(raw),
        "sha256": hashlib.sha256(raw).hexdigest(),
    })
artifacts.extend(external)
artifacts.sort(key=lambda item: item["path"].lower())
value = {
    "campaign": "MNEMOSYNE-BC01-space-exploration",
    "generated_by": "local Python SHA-256 inventory",
    "excluded": ["__pycache__", "manifest and sidecar self-hash"],
    "artifacts": artifacts,
}
raw = (json.dumps(value, indent=2, ensure_ascii=False) + "\n").encode("utf-8")
MANIFEST.write_bytes(raw)
digest = hashlib.sha256(raw).hexdigest()
SIDECAR.write_text(digest + "\n", encoding="ascii")
print(json.dumps({"artifacts": len(artifacts), "bytes": len(raw), "sha256": digest}, sort_keys=True))
