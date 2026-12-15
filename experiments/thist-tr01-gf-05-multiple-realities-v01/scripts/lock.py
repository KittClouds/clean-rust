"""Record the SHA-256 of every source file that the confirmatory runs depend on. Refuses to overwrite."""
import hashlib
import json
import sys
from pathlib import Path

root = Path(sys.argv[1]).resolve()
target = root / "manifests" / "EVALUATION-LOCK.json"
if target.exists():
    sys.exit("lock already exists")
files = sorted([p for p in (root / "native").rglob("*") if p.is_file() and "target" not in p.relative_to(root).parts])
lock = {p.relative_to(root).as_posix(): hashlib.sha256(p.read_bytes()).hexdigest() for p in files}
target.write_text(json.dumps({"files": lock}, indent=1), encoding="utf-8", newline="\n")
print(len(lock), "files locked", hashlib.sha256(target.read_bytes()).hexdigest())
