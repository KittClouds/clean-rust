from __future__ import annotations
import hashlib, json, pathlib, platform, sys
from datetime import datetime, timezone
ROOT = pathlib.Path(__file__).resolve().parents[1]
SOURCE = pathlib.Path(r"C:\orraenix-data\research-bundles\wild-body-admission-v01")
PREDECESSOR = pathlib.Path(r"C:\code land\clean-rust\experiments\abyss-wild-body-02-v01\data\admission-bundle-v01")
LOCAL = ROOT / "data" / "admission-bundle-v01"
manifest_path = SOURCE / "SHA256-MANIFEST.json"
manifest_bytes = manifest_path.read_bytes()
manifest = json.loads(manifest_bytes)
if manifest.get("schema") != "orraenix.wild_body.sha256_manifest.v1":
    raise SystemExit("unexpected source manifest schema")
entries = manifest.get("files")
if not isinstance(entries, dict) or len(entries) != manifest.get("file_count"):
    raise SystemExit("source manifest count/shape mismatch")
roots = {"source": SOURCE, "wbii_frozen_copy": PREDECESSOR, "af01_copy": LOCAL}
checked = 0
errors: list[dict[str, str]] = []
for rel, meta in entries.items():
    path_rel = pathlib.PurePosixPath(rel)
    if path_rel.is_absolute() or ".." in path_rel.parts:
        raise SystemExit(f"unsafe manifest path: {rel}")
    expected_bytes = int(meta["bytes"])
    expected_sha = str(meta["sha256"]).lower()
    for label, base in roots.items():
        path = base.joinpath(*path_rel.parts)
        if not path.is_file():
            errors.append({"root": label, "path": rel, "error": "missing"})
            continue
        h = hashlib.sha256()
        size = 0
        with path.open("rb") as stream:
            for block in iter(lambda: stream.read(1 << 20), b""):
                size += len(block)
                h.update(block)
        checked += 1
        actual_sha = h.hexdigest()
        if size != expected_bytes or actual_sha != expected_sha:
            errors.append({"root": label, "path": rel, "error": "size_or_sha256_mismatch"})
if errors:
    raise SystemExit(json.dumps({"errors": errors[:25], "error_count": len(errors)}, indent=2))
receipt = {
    "schema": "abyss.aperture_forge.source_bundle_verification.v1",
    "campaign": "abyss-aperture-forge-01-v01",
    "verified_at_utc": datetime.now(timezone.utc).isoformat(),
    "manifest_schema": manifest["schema"],
    "manifest_sha256": hashlib.sha256(manifest_bytes).hexdigest(),
    "manifest_listed_files": len(entries),
    "roots": {name: str(path) for name, path in roots.items()},
    "hashes_checked": checked,
    "mismatches": 0,
    "database_semantics": "SQLite payload was hashed as an opaque file; it was not opened as a database.",
    "result": "PASS",
}
out = ROOT / "results" / "AF-00-SOURCE-BUNDLE-VERIFICATION-V01.json"
out.write_text(json.dumps(receipt, indent=2, sort_keys=True) + "\n", encoding="utf-8")
print(json.dumps(receipt, indent=2, sort_keys=True))
