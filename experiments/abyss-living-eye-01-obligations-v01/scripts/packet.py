"""Bundle the predecessor's files and this campaign's for a reviewer who cannot read this machine."""
import hashlib, zipfile
from pathlib import Path

CAMP = Path(__file__).resolve().parents[1]
EXP = CAMP.parent
n = 2  # never overwrite a packet: its hash may be registered
while (OUT := CAMP / f"deliverables/LIVING-EYE-I-REVIEW-PACKET-V{n:02d}.zip").exists():
    n += 1
OUT.parent.mkdir(exist_ok=True)
files = []
for root in (EXP / "abyss-living-eye-01-v01", CAMP):
    for p in sorted(root.rglob("*")):
        rel = p.relative_to(EXP)
        if p.is_file() and not {"target", "deliverables", "__pycache__", "receipts"} & set(rel.parts):
            files.append((p, rel.as_posix()))
manifest = "".join(f"{hashlib.sha256(p.read_bytes()).hexdigest()}  {n}\n" for p, n in files)
with zipfile.ZipFile(OUT, "x", zipfile.ZIP_DEFLATED) as z:
    for p, n in files:
        z.write(p, n)
    z.writestr("SHA256-MANIFEST.txt", manifest)
b = OUT.read_bytes()
print(OUT.name, len(files), "files", len(b), "bytes", hashlib.sha256(b).hexdigest())
