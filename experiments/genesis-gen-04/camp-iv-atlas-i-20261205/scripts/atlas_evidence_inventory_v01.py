"""Generate a new metadata-only evidence inventory without copying payloads."""
from pathlib import Path
import hashlib
import json

ROOT = Path(__file__).resolve().parents[1]
OUT = Path(r"D:\atlas-i-output-atlas-i-v01")
TARGET = Path(r"D:\atlas-i-target-00")


def digest(path):
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


paths = set((ROOT / "atlas-closeout-v01").iterdir())
paths.update(ROOT.glob("ATLAS-*.md"))
paths.update(ROOT.glob("ATLAS-*.json"))
paths.update((ROOT / "scripts").glob("atlas_*"))
paths.update((ROOT / "receipts").glob("ATLAS-*"))
paths.update(OUT.glob("ATLAS-BRIDGE-V*"))
paths.update(TARGET.glob("atlas-v04-release-*.exe"))
paths.add(Path(r"D:\atlas-i-ledger-atlas-i-v01.jsonl"))
records = [{"path": str(p), "bytes": p.stat().st_size, "sha256": digest(p)}
           for p in sorted(paths) if p.is_file()]
output = ROOT / "atlas-closeout-v01" / "ATLAS-EVIDENCE-LINEAGE-V02.json"
with output.open("x", encoding="utf-8", newline="\n") as f:
    json.dump({"schema": "genesis.atlas.evidence-lineage/v2", "retention": "metadata-only",
               "artifacts": records, "note": "Inventory of local evidence; hashes do not establish scientific authority."},
              f, indent=2)
    f.write("\n")
print(f"{len(records)} artifacts; {digest(output)}")
