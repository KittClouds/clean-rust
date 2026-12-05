"""Create the immutable Greenfield I v01 contract seal from explicit inputs."""
from __future__ import annotations

import hashlib
import json
from datetime import datetime, timezone
from pathlib import Path

BASE = Path(__file__).resolve().parent
REPO = BASE.parents[1]
OUTPUT = BASE / "CONTRACT-SEAL-v01.json"
INPUTS = (
    "experiments/ff-ub-greenfield-i-relational-engine-v01/GREENFIELD-I-EXECUTION-CONTRACT-v01.md",
    "experiments/ff-ub-greenfield-i-relational-engine-v01/GREENFIELD-I-EXECUTION-CONTRACT-v01.json",
    "experiments/ff-ub-greenfield-i-relational-engine-v01/INHERITANCE-MANIFEST-v01.json",
    "experiments/ff-ub-greenfield-i-relational-engine-v01/RESOURCE-ALLOCATION-v01.json",
    "experiments/ff-ub-greenfield-i-relational-engine-v01/SOURCE-MAP-v01.json",
    "experiments/ff-ub-greenfield-i-relational-engine-v01/seal_contract.py",
    "experiments/ff-ub-greenfield-i-relational-engine-v01/verify_contract.py",
)
DOMAIN = b"FFG1-CONTRACT-SEAL-v01\0"


def digest(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def main() -> None:
    if OUTPUT.exists():
        raise SystemExit("SEAL_ALREADY_EXISTS; preserve it and version forward")
    entries = []
    payload = bytearray(DOMAIN)
    for name in sorted(INPUTS, key=lambda item: item.encode("utf-8")):
        path = REPO / Path(name)
        data = path.read_bytes()
        sha256 = digest(data)
        entries.append({"path": name, "bytes": len(data), "sha256": sha256})
        payload.extend(name.encode("utf-8"))
        payload.extend(b"\0")
        payload.extend(sha256.encode("ascii"))
        payload.extend(b"\n")
    seal = {
        "schema": "ff-greenfield-i-contract-seal-v1",
        "campaign": "ff-ub-greenfield-i-relational-engine-v01",
        "status": "SEALED",
        "algorithm": "SHA256(domain || sorted(path_utf8 || NUL || file_sha256_ascii || LF))",
        "domain_hex": DOMAIN.hex(),
        "contract_root": digest(bytes(payload)),
        "inputs": entries,
        "created_utc": datetime.now(timezone.utc).isoformat(),
        "model_contact": False,
        "population_materialized": False,
    }
    OUTPUT.write_text(json.dumps(seal, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(seal["contract_root"])


if __name__ == "__main__":
    main()
