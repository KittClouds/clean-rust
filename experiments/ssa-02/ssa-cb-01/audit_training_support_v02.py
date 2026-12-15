"""Versioned audit that also verifies the D07 declared family boundary."""
from __future__ import annotations

import hashlib
import json
from pathlib import Path

import audit_training_support as base


ROOT = Path(__file__).resolve().parent


def sha(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def main() -> None:
    output = ROOT / "TRAINING-SUPPORT-AUDIT-v02.json"
    if output.exists():
        raise FileExistsError("SOURCE_AUDIT_V02_EXISTS_PRESERVE_AND_VERSION")
    result = base.audit()
    final = json.loads((base.D07 / "FINAL-RECEIPT.json").read_text(encoding="utf-8"))
    protocol_path = base.D07 / "PROTOCOL.json"
    protocol_hash = sha(protocol_path)
    if final["output_hashes"].get("PROTOCOL.json") != protocol_hash:
        raise ValueError("D07_PROTOCOL_NOT_SEALED_BY_FINAL_RECEIPT")
    protocol = json.loads(protocol_path.read_text(encoding="utf-8"))
    if protocol.get("identity") != "SSA-D07-TWO-AXIS-BINDING-v01":
        raise ValueError("D07_PROTOCOL_IDENTITY")
    family = protocol["treatment"]["high_diversity"]
    if family["family_count"] != 16 or len(family["family_ids"]) != 16:
        raise ValueError("D07_DECLARED_FAMILY_COUNT")
    result["identity"] = "SSA-CB-01-TRAINING-SUPPORT-AUDIT-v02"
    result["D07_protocol"] = {
        "sha256": protocol_hash,
        "identity": protocol["identity"],
        "high_diversity_family_count": family["family_count"],
        "high_diversity_family_ids": family["family_ids"],
        "declared_family_boundary": protocol["treatment"]["family_boundary"],
    }
    result["audit_v02_script_sha256"] = sha(Path(__file__))
    result["audit_v01_module_sha256"] = sha(Path(base.__file__))
    output.write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(result, indent=2))


if __name__ == "__main__":
    main()
