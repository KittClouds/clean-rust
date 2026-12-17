from __future__ import annotations
import hashlib, json, pathlib
from datetime import datetime, timezone

ROOT = pathlib.Path(r"C:\code land\clean-rust\experiments\abyss-aperture-forge-01-afe01-v01")
TARGET_RELEASE = pathlib.Path(r"D:\abyss-aperture-forge-afe01-target\release")

workspace_files = []
for p in sorted(ROOT.rglob("*")):
    if not p.is_file():
        continue
    rel = p.relative_to(ROOT).as_posix()
    if rel in (
        "results/AFE-12-ARTIFACT-SHA256-MANIFEST-V01.json",
        "results/AFE-14-ORRAENIX-REGISTRATION-READBACK-V01.json",
    ):
        continue
    b = p.read_bytes()
    workspace_files.append({
        "path": rel,
        "bytes": len(b),
        "sha256": hashlib.sha256(b).hexdigest(),
    })

release_binaries = []
for exe_name in ["afe01_bench.exe", "afe01_ablate.exe", "afe01_autopsy.exe"]:
    ep = TARGET_RELEASE / exe_name
    if ep.is_file():
        b = ep.read_bytes()
        release_binaries.append({
            "path": str(ep),
            "bytes": len(b),
            "sha256": hashlib.sha256(b).hexdigest(),
        })

manifest = {
    "schema": "abyss.aperture_forge.afe01.artifact_manifest.v1",
    "campaign": "abyss-aperture-forge-01-v01",
    "engineering_pass": "AFE-01",
    "generated_at_utc": datetime.now(timezone.utc).isoformat(),
    "predecessor_manifest_sha256": "5e794d1a3b4a8d5826de9e9ed8a9481a778ce1cf91cfd4eb8d3703ee9ce36af0",
    "workspace_root": str(ROOT),
    "workspace_file_count": len(workspace_files),
    "workspace_files": workspace_files,
    "release_binaries": release_binaries,
    "exclusions": [
        "AFE-12-ARTIFACT-SHA256-MANIFEST-V01.json excludes its own bytes; its SHA-256 is recorded in ORRÆNIX R02 and AFE-14.",
        "AFE-14-ORRAENIX-REGISTRATION-READBACK-V01.json is live administrative readback created after manifest freeze."
    ],
}

out_path = ROOT / "results" / "AFE-12-ARTIFACT-SHA256-MANIFEST-V01.json"
out_bytes = (json.dumps(manifest, indent=2, sort_keys=True) + "\n").encode("utf-8")
out_path.write_bytes(out_bytes)
print(json.dumps({
    "manifest_path": str(out_path),
    "manifest_bytes": len(out_bytes),
    "manifest_sha256": hashlib.sha256(out_bytes).hexdigest(),
    "workspace_file_count": len(workspace_files),
    "release_binary_count": len(release_binaries),
}, indent=2))
