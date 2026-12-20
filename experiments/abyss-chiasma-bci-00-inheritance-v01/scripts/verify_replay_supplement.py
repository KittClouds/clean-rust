from __future__ import annotations

import hashlib
import json
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SUP = ROOT / "supplement" / "CHIASMA-BCI01-replay-supplement-v01"
ZIP = ROOT / "supplement" / "CHIASMA-BCI01-replay-supplement-v01.zip"
EXPECTED_ZIP_SHA256 = "cfb503045fa41c3a1c74a7f1c1eb579b4992fc124fcd335321c84e06d66a0822"
manifest_bytes = (SUP / "MANIFEST.json").read_bytes()
manifest = json.loads(manifest_bytes)
assert len(manifest["files"]) == 10
hashes = []
for item in manifest["files"]:
    data = (SUP / item["name"]).read_bytes()
    digest = hashlib.sha256(data).hexdigest()
    assert len(data) == item["bytes"], item["name"] + " byte length mismatch"
    assert digest == item["sha256"], item["name"] + " SHA-256 mismatch"
    assert item.get("matches_notebook") is True, item["name"] + " Notebook pin flag"
    hashes.append({"name": item["name"], "bytes": len(data), "sha256": digest})

zip_bytes = ZIP.read_bytes()
zip_sha = hashlib.sha256(zip_bytes).hexdigest()
assert len(zip_bytes) == 24262
assert zip_sha == EXPECTED_ZIP_SHA256
with zipfile.ZipFile(ZIP) as archive:
    expected_names = {item["name"] for item in manifest["files"]} | {"MANIFEST.json"}
    assert set(archive.namelist()) == expected_names
    assert archive.read("MANIFEST.json") == manifest_bytes
    for item in manifest["files"]:
        assert archive.read(item["name"]) == (SUP / item["name"]).read_bytes()

receipt = {
    "schema": "CHIASMA-BCI00-SUPPLEMENT-ADMISSION-V01",
    "campaign": "abyss-chiasma-bci-00-inheritance-v01",
    "source_zip_bytes": len(zip_bytes),
    "source_zip_sha256": zip_sha,
    "manifest_sha256": hashlib.sha256(manifest_bytes).hexdigest(),
    "zip_members": 11,
    "original_artifacts": hashes,
    "all_payload_hashes_match_manifest": True,
    "zip_members_match_extracted_copy": True,
    "scope_notes": [
        "Supplement adds original Pass II-IV scripts/results, Pass V script/results, and Firefly/FPI closet script/results.",
        "No standalone original Pass I instrument is present.",
        "No Living Eye V02 engineering packet or historical Physical Eye/Living Eye archive is present.",
        "The ten scripts/results remain preserved as historical artifacts; this admission check does not execute them."
    ]
}
out = ROOT / "results" / "BCI-00-SUPPLEMENT-ADMISSION-V01.json"
out.write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
print(json.dumps({
    "verification": "PASS",
    "artifacts": len(hashes),
    "zip_members": receipt["zip_members"],
    "zip_bytes": len(zip_bytes),
    "zip_sha256": zip_sha,
    "manifest_sha256": receipt["manifest_sha256"]
}, indent=2))
