#!/usr/bin/env python3
"""Bind the independent oracle contract to the unchanged pre-evaluation freeze."""
import hashlib
import json
import pathlib

ROOT = pathlib.Path(__file__).resolve().parents[1]
DATA = ROOT / "data" / "fixtures"
v1_path = DATA / "POPULATION-MANIFEST-GF06-V01.json"
v2_path = DATA / "POPULATION-MANIFEST-GF06-V02.json"
ref_path = ROOT / "contracts" / "GF06-INDEPENDENT-REFERENCE-CONTRACT-V01.md"


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


v1_bytes = v1_path.read_bytes()
v1 = json.loads(v1_bytes)
v2 = dict(v1)
v2["schema"] = "gf06.population-manifest.v2"
v2["supersedes"] = str(v1_path.relative_to(ROOT)).replace("\\", "/")
v2["supersedes_sha256"] = hashlib.sha256(v1_bytes).hexdigest()
v2["independent_reference_contract"] = {
    "file": str(ref_path.relative_to(ROOT)).replace("\\", "/"),
    "sha256": sha(ref_path),
    "bytes": ref_path.stat().st_size,
}
v2["correction_lineage"] = (
    "V02 adds the exact independent reference contract binding before candidate evaluation. "
    "All population, mutation-trace and control-plan bytes and their V01 hashes are unchanged."
)
v2_path.write_text(json.dumps(v2, sort_keys=True, indent=2) + "\n", encoding="utf-8", newline="\n")
print(json.dumps({
    "superseded_v1_sha256": sha(v1_path),
    "independent_reference_contract_sha256": sha(ref_path),
    "v2_sha256": sha(v2_path),
    "population_entries": len(v2["populations"]),
    "input_file_hashes_unchanged": all(
        old["sha256"] == new["sha256"] and old["bytes"] == new["bytes"]
        for old, new in zip(v1["populations"], v2["populations"])
    )
}, separators=(",", ":")))
