"""Independent explicit-input verifier for the Greenfield I v01 contract seal."""
from __future__ import annotations

import hashlib
import json
from pathlib import Path

BASE = Path(__file__).resolve().parent
REPO = BASE.parents[1]
SEAL = BASE / "CONTRACT-SEAL-v01.json"
EXPECTED = {
    "experiments/ff-ub-greenfield-i-relational-engine-v01/GREENFIELD-I-EXECUTION-CONTRACT-v01.md",
    "experiments/ff-ub-greenfield-i-relational-engine-v01/GREENFIELD-I-EXECUTION-CONTRACT-v01.json",
    "experiments/ff-ub-greenfield-i-relational-engine-v01/INHERITANCE-MANIFEST-v01.json",
    "experiments/ff-ub-greenfield-i-relational-engine-v01/RESOURCE-ALLOCATION-v01.json",
    "experiments/ff-ub-greenfield-i-relational-engine-v01/SOURCE-MAP-v01.json",
    "experiments/ff-ub-greenfield-i-relational-engine-v01/seal_contract.py",
    "experiments/ff-ub-greenfield-i-relational-engine-v01/verify_contract.py",
}
DOMAIN = b"FFG1-CONTRACT-SEAL-v01\0"


def main() -> None:
    record = json.loads(SEAL.read_text(encoding="utf-8"))
    entries = record["inputs"]
    if {entry["path"] for entry in entries} != EXPECTED or len(entries) != len(EXPECTED):
        raise SystemExit("FAIL_INPUT_MEMBERSHIP")
    payload = bytearray(DOMAIN)
    for entry in sorted(entries, key=lambda item: item["path"].encode("utf-8")):
        raw = (REPO / Path(entry["path"])).read_bytes()
        actual = hashlib.sha256(raw).hexdigest()
        if actual != entry["sha256"] or len(raw) != entry["bytes"]:
            raise SystemExit("FAIL_INPUT_INTEGRITY " + entry["path"])
        payload.extend(entry["path"].encode("utf-8"))
        payload.extend(b"\0")
        payload.extend(actual.encode("ascii"))
        payload.extend(b"\n")
    root = hashlib.sha256(payload).hexdigest()
    if root != record["contract_root"]:
        raise SystemExit("FAIL_ROOT")
    if record["model_contact"] or record["population_materialized"]:
        raise SystemExit("FAIL_PRECONTACT_STATE")
    print("PASS " + root)


if __name__ == "__main__":
    main()
