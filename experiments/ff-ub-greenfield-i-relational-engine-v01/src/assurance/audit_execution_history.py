"""Independent read-only audit of Greenfield implementation and stop history."""
from __future__ import annotations

import hashlib
import json
from pathlib import Path
from typing import Any


CAMPAIGN = Path(__file__).resolve().parents[2]
RUN = Path("D:/phoenix-target-overgraph/ff-greenfield-i-target/greenfield-i-v01")
OUTPUT = CAMPAIGN / "EXECUTION-HISTORY-AUDIT-v01.json"
VERSIONS = ("v02", "v03", "v04", "v05")
LIMITS = {
    "cpu_seconds": 3600.0,
    "gpu_wall_seconds": 28_800.0,
    "encoder_rows": 1_310_720.0,
    "encoder_batches": 327_680.0,
    "head_rows": 4_194_304.0,
}


def sha_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def read_json(path: Path) -> dict[str, Any]:
    return json.loads(path.read_text(encoding="utf-8"))


def main() -> dict[str, Any]:
    if OUTPUT.exists():
        raise FileExistsError("HISTORY_AUDIT_EXISTS; preserve and version forward")
    manifest_paths = {v: CAMPAIGN / f"ENGINEERING-SOURCE-MANIFEST-{v}.json" for v in VERSIONS}
    manifest_hashes = {v: sha_file(p) for v, p in manifest_paths.items()}
    snapshot_rows = {}
    for version in VERSIONS:
        index_path = CAMPAIGN / "implementation-snapshots" / version / "SOURCE-SNAPSHOT-INDEX-v01.json"
        index = read_json(index_path)
        snapshot_manifest_hash = index.get("source_manifest_sha256", index.get("original_source_manifest_sha256"))
        if snapshot_manifest_hash != manifest_hashes[version]:
            raise ValueError("SNAPSHOT_TO_MANIFEST_BINDING:" + version)
        manifest = read_json(manifest_paths[version])
        if len(index["sources"]) != len(manifest["sources"]):
            raise ValueError("SNAPSHOT_SOURCE_COUNT:" + version)
        for item in index["sources"]:
            snapshot = CAMPAIGN / Path(item["snapshot_path"])
            if snapshot.stat().st_size != item["bytes"] or sha_file(snapshot) != item["sha256"]:
                raise ValueError("SNAPSHOT_HASH:" + item["snapshot_path"])
        snapshot_rows[version] = {"path": str(index_path), "sha256": sha_file(index_path),
                                  "source_count": len(index["sources"])}

    lineage = (("v03", "source_manifest_v02_sha256", "v02"),
               ("v04", "source_manifest_v03_sha256", "v03"),
               ("v05", "source_manifest_v04_sha256", "v04"))
    for child, field, parent in lineage:
        predecessor = read_json(manifest_paths[child]).get("predecessor", {})
        if predecessor.get(field) != manifest_hashes[parent]:
            raise ValueError("MANIFEST_LINEAGE:" + child)

    attempt_specs = (
        ("attempt-02", "predict-dev-ab-v02-attempt-01", True),
        ("attempt-03", "predict-dev-ab-v03-attempt-01", False),
        ("attempt-04", "predict-dev-ab-v04-attempt-01", False),
        ("attempt-05-r01", "predict-dev-ab-v05-attempt-01", False),
    )
    attempts = []
    for directory, attempt_id, contacted in attempt_specs:
        stop_path = RUN / directory / "ATTEMPT-STOP-v01.json"
        stop = read_json(stop_path)
        if stop.get("status") != "STOP_PRESERVED" or stop.get("attempt_id") != attempt_id or \
                stop.get("model_contact") is not contacted or stop.get("truth_opened") is not False or \
                stop.get("partial_cache") is not None:
            raise ValueError("ATTEMPT_STOP_INTEGRITY:" + attempt_id)
        attempts.append({"attempt_id": attempt_id, "path": str(stop_path),
                         "sha256": sha_file(stop_path), "model_contact": contacted,
                         "tokenizer_loaded": stop.get("tokenizer_loaded"),
                         "cuda_initialized": stop.get("cuda_initialized"),
                         "truth_opened": False, "status": stop.get("error")})

    ledger_path = RUN / "RESOURCE-LEDGER-v01.jsonl"
    ledger = [json.loads(line) for line in ledger_path.read_text(encoding="utf-8").splitlines() if line.strip()]
    ids = [row.get("attempt_id") for row in ledger]
    if len(ids) != len(set(ids)):
        raise ValueError("RESOURCE_LEDGER_DUPLICATE_ATTEMPT")
    if set(ids) != {item[1] for item in attempt_specs}:
        raise ValueError("RESOURCE_LEDGER_ATTEMPT_SET")
    totals = {name: sum(float(row.get("totals", {}).get(name, 0)) for row in ledger)
              for name in LIMITS}
    if any(totals[name] > limit for name, limit in LIMITS.items()):
        raise ValueError("CUMULATIVE_RESOURCE_LIMIT")
    contract = read_json(CAMPAIGN / "CONTRACT-SEAL-v01.json")
    if contract.get("contract_root") != "22ddb16ab66e1a604d38797b216d515c16a1469a5a66a720ca1038d36cb99454":
        raise ValueError("CONTRACT_ROOT")

    receipt = {
        "schema": "ff-greenfield-i-execution-history-audit-v1",
        "status": "PASS_HISTORY_INTEGRITY_AND_RESOURCE_ACCOUNTING",
        "contract_root": contract["contract_root"],
        "source_manifests": {v: {"path": str(p), "sha256": manifest_hashes[v],
                                  "snapshot": snapshot_rows[v]}
                             for v, p in manifest_paths.items()},
        "attempts": attempts,
        "resource_ledger": {"path": str(ledger_path), "sha256": sha_file(ledger_path),
                            "attempt_count": len(ledger), "totals": totals, "limits": LIMITS},
        "restricted_sources_opened": [],
        "model_or_truth_contact_by_auditor": False,
    }
    OUTPUT.write_text(json.dumps(receipt, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    return {"status": receipt["status"], "path": str(OUTPUT), "sha256": sha_file(OUTPUT),
            "attempt_count": len(attempts), "resource_totals": totals}


if __name__ == "__main__":
    print(json.dumps(main(), indent=2, sort_keys=True))
