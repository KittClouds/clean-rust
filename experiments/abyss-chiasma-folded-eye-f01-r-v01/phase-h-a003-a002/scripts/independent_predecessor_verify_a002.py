import hashlib
import json
from pathlib import Path

ROOT = Path(r"C:\code land\clean-rust\experiments\abyss-chiasma-folded-eye-f01-r-v01")
V01 = ROOT / "results" / "ARTIFACT-SHA256-MANIFEST-V01.json"
V02 = ROOT / "results" / "ARTIFACT-SHA256-MANIFEST-V02.json"
A001 = Path(r"D:\abyss-chiasma-folded-eye-f01-r-target\release\f01r-a003-observatory.exe")
A002 = Path(r"D:\abyss-chiasma-folded-eye-f01-r-target\release\f01r-a003-observatory-a002.exe")
OUT = ROOT / "phase-h-a003-a002" / "results" / "A002-PREDECESSOR-CUSTODY-V01.json"
PINS = {
    "v01_manifest": "74a24d240de259e2acb51f348e170fe4176644a398cbd3e67067c11b420aa979",
    "v02_manifest": "fef14dd68d328fa79e4cd5459c353bd08d652fae10fc7b61b6b2ef6cee1d4d67",
    "a001_binary": "43e1d8432185f6cfcb193b5bf7874b01f4189327c7502ca44f303ebfa57d8966",
}

def digest(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()

errors = []
actual_v01 = digest(V01)
actual_v02 = digest(V02)
if actual_v01 != PINS["v01_manifest"]:
    errors.append({"object": "V01 manifest", "expected": PINS["v01_manifest"], "actual": actual_v01})
if actual_v02 != PINS["v02_manifest"]:
    errors.append({"object": "V02 manifest", "expected": PINS["v02_manifest"], "actual": actual_v02})

m1 = json.loads(V01.read_text(encoding="utf-8"))
m2 = json.loads(V02.read_text(encoding="utf-8"))
if m2.get("baseline_manifest_sha256") != actual_v01:
    errors.append({"object": "V02 baseline lineage", "actual": m2.get("baseline_manifest_sha256")})
verified_v01 = 0
verified_v02 = 0
for entry in m1["files"]:
    path = ROOT / entry["path"]
    got = digest(path) if path.is_file() else None
    if not path.is_file() or path.stat().st_size != entry["bytes"] or got != entry["sha256"]:
        errors.append({"object": "V01 entry", "path": entry["path"], "actual_sha256": got})
    else:
        verified_v01 += 1
for entry in m2["entries"]:
    path = ROOT / entry["path"]
    got = digest(path) if path.is_file() else None
    if not path.is_file() or path.stat().st_size != entry["bytes"] or got != entry["sha256"]:
        errors.append({"object": "V02 entry", "path": entry["path"], "actual_sha256": got})
    else:
        verified_v02 += 1
external = []
for entry in m2.get("external_artifacts", []):
    path = Path(entry["path"])
    got = digest(path) if path.is_file() else None
    item = {"path": str(path), "expected_sha256": entry["sha256"], "actual_sha256": got,
            "expected_bytes": entry["bytes"], "actual_bytes": path.stat().st_size if path.is_file() else None,
            "scope": entry.get("scope")}
    external.append(item)
    if got != entry["sha256"] or not path.is_file() or path.stat().st_size != entry["bytes"]:
        errors.append({"object": "V02 external artifact", **item})
if digest(A001) != PINS["a001_binary"]:
    errors.append({"object": "pinned A001 binary", "actual": digest(A001)})
a002_hash = digest(A002)
result = {
    "schema": "CHIASMA-F01R-A003-A002-PREDECESSOR-CUSTODY-V01",
    "pass": not errors,
    "errors": errors,
    "verified": {
        "v01_manifest_sha256": actual_v01,
        "v01_entries_verified": verified_v01,
        "v01_entries_expected": len(m1["files"]),
        "v01_total_bytes": m1["total_bytes"],
        "v02_manifest_sha256": actual_v02,
        "v02_entries_verified": verified_v02,
        "v02_entries_expected": len(m2["entries"]),
        "v02_total_bytes": m2["total_bytes"],
        "external_artifacts": external,
        "a001_binary_sha256": digest(A001),
        "a002_binary_sha256": a002_hash,
        "a002_binary_bytes": A002.stat().st_size,
        "g_drive_writes": "NONE_RECORDED; all attempt build and run target bindings point to D:",
    },
}
OUT.parent.mkdir(parents=True, exist_ok=True)
with OUT.open("x", encoding="utf-8", newline="\n") as f:
    json.dump(result, f, indent=2, sort_keys=True)
    f.write("\n")
print(json.dumps(result, separators=(",", ":")))
raise SystemExit(0 if result["pass"] else 1)
