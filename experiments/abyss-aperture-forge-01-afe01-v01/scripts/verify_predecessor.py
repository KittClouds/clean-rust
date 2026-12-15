from __future__ import annotations
import hashlib, json, pathlib, sys
from datetime import datetime, timezone

PRED_ROOT = pathlib.Path(r"C:\code land\clean-rust\experiments\abyss-aperture-forge-01-v01")
OUT_DIR = pathlib.Path(r"C:\code land\clean-rust\experiments\abyss-aperture-forge-01-afe01-v01\results")
OUT_DIR.mkdir(parents=True, exist_ok=True)

manifest_path = PRED_ROOT / "results" / "AF-23-ARTIFACT-SHA256-MANIFEST-V01.json"
manifest_bytes = manifest_path.read_bytes()
manifest_sha = hashlib.sha256(manifest_bytes).hexdigest()
expected_manifest_sha = "5e794d1a3b4a8d5826de9e9ed8a9481a778ce1cf91cfd4eb8d3703ee9ce36af0"
if manifest_sha != expected_manifest_sha:
    raise SystemExit(f"Manifest SHA mismatch: {manifest_sha} != {expected_manifest_sha}")

manifest = json.loads(manifest_bytes)
mismatches = []
checked_workspace = 0
for entry in manifest["workspace_files"]:
    p = PRED_ROOT / entry["path"]
    if not p.is_file():
        mismatches.append({"path": str(p), "reason": "missing"})
        continue
    b = p.read_bytes()
    h = hashlib.sha256(b).hexdigest()
    checked_workspace += 1
    if len(b) != entry["bytes"] or h != entry["sha256"]:
        mismatches.append({"path": str(p), "reason": "size_or_sha256_mismatch", "actual_sha": h, "expected_sha": entry["sha256"]})

checked_binaries = 0
for entry in manifest["release_build_outputs"]:
    p = pathlib.Path(entry["path"])
    if not p.is_file():
        mismatches.append({"path": str(p), "reason": "missing_binary"})
        continue
    b = p.read_bytes()
    h = hashlib.sha256(b).hexdigest()
    checked_binaries += 1
    if len(b) != entry["bytes"] or h != entry["sha256"]:
        mismatches.append({"path": str(p), "reason": "binary_mismatch"})

receipt = {
    "schema": "abyss.aperture_forge.afe01.predecessor_admission.v1",
    "campaign": "abyss-aperture-forge-01-v01",
    "engineering_pass": "AFE-01",
    "verified_at_utc": datetime.now(timezone.utc).isoformat(),
    "predecessor_root": str(PRED_ROOT),
    "predecessor_manifest_path": str(manifest_path),
    "predecessor_manifest_sha256": manifest_sha,
    "predecessor_manifest_expected_sha256": expected_manifest_sha,
    "workspace_files_checked": checked_workspace,
    "release_binaries_checked": checked_binaries,
    "mismatches": mismatches,
    "historical_archive_status": manifest.get("historical_archive", {}).get("status", "UNAVAILABLE"),
    "result": "PASS" if not mismatches else "FAIL",
}

out_path = OUT_DIR / "AFE-01-PREDECESSOR-ADMISSION-V01.json"
out_path.write_text(json.dumps(receipt, indent=2, sort_keys=True) + "\n", encoding="utf-8")
print(json.dumps(receipt, indent=2, sort_keys=True))
if mismatches:
    sys.exit(1)
