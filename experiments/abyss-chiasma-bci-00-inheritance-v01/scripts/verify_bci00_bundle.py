from __future__ import annotations

import hashlib
import json
import re
import zipfile
from fractions import Fraction
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
manifest = json.loads((ROOT / "MANIFEST.json").read_text(encoding="utf-8"))
source_manifest = json.loads((ROOT / "manifests" / "BCI-00-SOURCE-MANIFEST-V01.json").read_text(encoding="utf-8"))
claim = json.loads((ROOT / "evidence" / "PREDECESSOR-CLAIM-RECONCILIATION-V01.json").read_text(encoding="utf-8"))
mutation = json.loads((ROOT / "evidence" / "STORED-F32-BOUND-CONTROL-V01.json").read_text(encoding="utf-8"))
zip_path = ROOT / "archive" / "CHIASMA-BCI01-MATHEMATICAL-PASSES-V01.zip"
checks = 0

def require(ok: bool, message: str) -> None:
    global checks
    if not ok:
        raise SystemExit("FAIL: " + message)
    checks += 1

expected_members = {"MANIFEST.json", "README.txt"}
for item in manifest["records"]:
    source = ROOT / Path(item["file"])
    payload = source.read_bytes()
    require(len(payload) == item["notebook_payload_bytes"], item["file"] + " byte length")
    require(hashlib.sha256(payload).hexdigest() == item["sha256"], item["file"] + " SHA-256")
    expected_members.add(item["file"].replace("\\", "/"))

with zipfile.ZipFile(zip_path, "r") as archive:
    require(set(archive.namelist()) == expected_members, "archive member set")
    for item in manifest["records"]:
        member = item["file"].replace("\\", "/")
        require(archive.read(member) == (ROOT / Path(item["file"])).read_bytes(), member + " byte identity")
    require(archive.read("MANIFEST.json") == (ROOT / "MANIFEST.json").read_bytes(), "embedded manifest identity")
    require(archive.read("README.txt") == (ROOT / "README.txt").read_bytes(), "embedded README identity")

expected_zip_hash = source_manifest["archive"]["sha256"]
actual_zip_hash = hashlib.sha256(zip_path.read_bytes()).hexdigest()
require(actual_zip_hash == expected_zip_hash, "archive SHA-256")

for item in claim["sources"].values():
    path = Path(item["path"])
    require(path.is_file(), "predecessor evidence exists: " + str(path))
    require(hashlib.sha256(path.read_bytes()).hexdigest() == item["sha256"], "predecessor evidence SHA-256: " + str(path))

baseline_text = Path(claim["sources"]["original_hash_manifest"]["path"]).read_text(encoding="utf-8")
for name in ("le01_contract.rs", "le05_inhabited_eye.rs"):
    source_key = "original_le01" if name == "le01_contract.rs" else "original_le05"
    expected = claim["sources"][source_key]["sha256"]
    require(re.search(r"^" + expected + r" \*abyss-living-eye-01-v01/src/" + name + r"$", baseline_text, re.M) is not None, "original predecessor hash manifest: " + name)

acq = claim["acquisition"]
bytes_per = acq["logical_exact_vector_bytes_per_row"]
for strategy in acq["strategies"].values():
    require(strategy["score_vector_acquisitions"] * bytes_per == strategy["logical_vector_bytes"], "logical vector byte product")
f32 = mutation
old = Fraction.from_float(f32["old_f32"])
new = Fraction.from_float(f32["new_stored_f32"])
requested = Fraction.from_float(f32["requested_delta_after_f32_storage"])
realized = new - old
require(realized == Fraction(f32["realized_change_exact_fraction"]), "exact realized f32 delta")
require(realized > requested, "stored-f32 under-bound counterexample")
require(claim["stored_f32_mutation"]["status"] == "OPEN", "mutation obligation remains open")
require(claim["v02_packet"]["status"] == "UNAVAILABLE_EVIDENCE", "V02 packet disposition")
require(not any(claim["execution_boundary"].values()), "no campaign execution/integration flags")

receipt = {
    "verification": "PASS",
    "checks": checks,
    "pass_payloads": len(manifest["records"]),
    "zip_sha256": actual_zip_hash,
    "logical_byte_products": {name: rec["logical_vector_bytes"] for name, rec in acq["strategies"].items()},
    "stored_f32_realized_delta": str(realized),
    "V02_packet": claim["v02_packet"]["status"],
    "mutation_bound": claim["stored_f32_mutation"]["status"]
}
(ROOT / "results" / "BCI-00-VERIFICATION-RECEIPT-V01.json").write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
print(json.dumps(receipt, indent=2))

