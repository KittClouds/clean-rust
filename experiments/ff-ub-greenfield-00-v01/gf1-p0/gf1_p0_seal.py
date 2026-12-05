"""One-shot GF1-P0 contract/source-map sealer; refuses mutation or retries."""
from __future__ import annotations

import hashlib
import json
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

HERE = Path(__file__).resolve().parent
PROJECT = HERE.parent
REPO = Path(r"C:\code land\clean-rust")
CONTRACT = HERE / "GF1-P0-EXECUTION-CONTRACT-v01.json"
CONTRACT_MD = HERE / "GF1-P0-EXECUTION-CONTRACT-v01.md"
SOURCE_MAP = HERE / "GF1-P0-SOURCE-MAP-v01.json"
SEAL = HERE / "GF1-P0-SEAL-v01.json"

LOCAL_PATHS = (
    "GF1-P0-EXECUTION-CONTRACT-v01.md", "gf1_p0_core.py", "gf1_p0_reference.py",
    "gf1_p0_runtime.py", "gf1_p0_execute.py", "gf1_p0_analysis.py", "gf1_p0_audit.py",
    "gf1_p0_orchestrate.py", "gf1_p0_finalize.py", "gf1_p0_seal.py", "test_gf1_p0_core.py",
)
EXTERNAL_PATHS = (
    ("native-policy-contract", REPO / "experiments" / "ff-ub-rescue-50-53-r01" / "NATIVE-POLICY-CONTRACT-v01.md"),
    ("greenfield-history-v07", PROJECT / "PROJECT-HISTORY-v07.md"),
    ("greenfield-inheritance-v08", PROJECT / "INHERITANCE-MANIFEST-v08.json"),
    ("gf0-test-results", PROJECT / "GF0-TEST-RESULTS.json"),
    ("gf1-scope-v03", PROJECT / "GF1-MODEL-FACING-SCOPE-DRAFT-v03.md"),
    ("gf1-interface-v02", PROJECT / "GF1-SEMANTIC-INTERFACE-v02.md"),
    ("gf1-resource-proposal-v02", PROJECT / "GF1-RESOURCE-PROPOSAL-v02.json"),
    ("ffub53-run-manifest", Path(r"C:\phoenix-target-overgraph\ff-ub-53-20261018-v02\RUN-MANIFEST.json")),
    ("ffub53-release-identity", Path(r"C:\phoenix-target-overgraph\ff-ub-53-20261018-v02\RELEASE-IDENTITY.json")),
    ("ffub53-engine", Path(r"C:\phoenix-target-overgraph\ff-ub-53-20261018-v02\source\engine.py")),
    ("ffub53-common", Path(r"C:\phoenix-target-overgraph\ff-ub-53-20261018-v02\source\common.py")),
    ("ffub53-contrast", Path(r"C:\phoenix-target-overgraph\ff-ub-53-20261018-v02\source\contrast.py")),
    ("ffub53-surfaces", Path(r"C:\phoenix-target-overgraph\ff-ub-53-20261018-v02\source\surfaces.py")),
    ("ffub53-runtime", Path(r"C:\phoenix-target-overgraph\ff-ub-53-20261018-v02\source\runtime.py")),
    ("ffub26-run-manifest", Path(r"C:\phoenix-target-overgraph\ff-ub-26-20261016-v01\RUN-MANIFEST.json")),
    ("ffub26-release-identity", Path(r"C:\phoenix-target-overgraph\ff-ub-26-20261016-v01\RELEASE-IDENTITY.json")),
    ("ffub26-predict", Path(r"C:\phoenix-target-overgraph\ff-ub-26-20261016-v01\source\predict.py")),
    ("ffub26-common", Path(r"C:\phoenix-target-overgraph\ff-ub-26-20261016-v01\source\common.py")),
    ("ffub26-extract", Path(r"C:\phoenix-target-overgraph\ff-ub-26-20261016-v01\source\extract.py")),
    ("ffub26-executor", Path(r"C:\phoenix-target-overgraph\ff-ub-26-20261016-v01\source\executor.py")),
    ("ffub26-language", Path(r"C:\phoenix-target-overgraph\ff-ub-26-20261016-v01\source\language.py")),
    ("ffub01-run-manifest", Path(r"C:\phoenix-target-overgraph\ff-ub-01-20261014-v02\RUN-MANIFEST.json")),
    ("ffub01-extract", Path(r"C:\phoenix-target-overgraph\ff-ub-01-20261014-v02\source\extract.py")),
    ("ffub01-common", Path(r"C:\phoenix-target-overgraph\ff-ub-01-20261014-v02\source\common.py")),
    ("ultrabert-release-inspection", Path(r"C:\phoenix-target-overgraph\ultrabert-inspection-20261014-v01\RELEASE-INSPECTION.json")),
    ("model-config", Path(r"C:\phoenix-target-overgraph\ff-ub-01-20261014-v01\model\config.json")),
    ("model-config-source", Path(r"C:\phoenix-target-overgraph\ff-ub-01-20261014-v01\model\configuration_ultrabert.py")),
    ("model-implementation", Path(r"C:\phoenix-target-overgraph\ff-ub-01-20261014-v01\model\modeling_ultrabert.py")),
    ("model-weights", Path(r"C:\phoenix-target-overgraph\ff-ub-01-20261014-v01\model\model.safetensors")),
    ("tokenizer", Path(r"C:\phoenix-target-overgraph\ff-ub-01-20261014-v01\model\tokenizer.json")),
    ("tokenizer-config", Path(r"C:\phoenix-target-overgraph\ff-ub-01-20261014-v01\model\tokenizer_config.json")),
    ("selector-head", Path(r"C:\phoenix-target-overgraph\ff-ub-53-20261018-v02\MOVING-head.pt")),
    ("selector-scaler", Path(r"C:\phoenix-target-overgraph\ff-ub-53-20261018-v02\SELECTOR-SCALER.npz")),
)


def sha_file(path: Path) -> str:
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def sha_canonical(value: Any) -> str:
    raw = json.dumps(value, sort_keys=True, separators=(",", ":"), ensure_ascii=False,
                      allow_nan=False).encode("utf-8")
    return hashlib.sha256(raw).hexdigest()


def write_json(path: Path, value: Any) -> None:
    raw = json.dumps(value, sort_keys=True, indent=2, ensure_ascii=False, allow_nan=False).encode("utf-8") + b"\n"
    with path.open("xb") as stream:
        stream.write(raw)


def main() -> None:
    if len(sys.argv) != 2 or sys.argv[1] != "seal":
        raise SystemExit("usage: gf1_p0_seal.py seal")
    if SOURCE_MAP.exists() or SEAL.exists() or (HERE / "attempt-01").exists():
        raise RuntimeError("SEAL_OR_ATTEMPT_ALREADY_EXISTS")
    contract = json.loads(CONTRACT.read_text(encoding="utf-8"))
    runtime_path = HERE / "gf1_p0_runtime.py"
    contract["representation_abi"]["adapter_feature_source_sha256"] = sha_file(runtime_path)
    contract["representation_abi_sha256"] = sha_canonical(contract["representation_abi"])
    contract["observer_config_sha256"] = sha_canonical(contract["observer_config"])
    raw_contract = json.dumps(contract, sort_keys=True, indent=2, ensure_ascii=False, allow_nan=False).encode("utf-8") + b"\n"
    with CONTRACT.open("wb") as stream:
        stream.write(raw_contract)
        stream.flush()

    local_records = []
    for relative in LOCAL_PATHS:
        path = HERE / relative
        if not path.is_file():
            raise FileNotFoundError(path)
        local_records.append({"path": relative, "bytes": path.stat().st_size, "sha256": sha_file(path)})
    external_records = []
    for key, path in EXTERNAL_PATHS:
        if not path.is_file():
            raise FileNotFoundError(path)
        external_records.append({"key": key, "path": str(path), "bytes": path.stat().st_size, "sha256": sha_file(path)})

    expected_roots = {
        "ffub53-run-manifest": contract["parents"]["ffub53_run_manifest_sha256"],
        "ffub26-run-manifest": contract["parents"]["ffub26_run_manifest_sha256"],
        "ffub01-run-manifest": contract["parents"]["ffub01_run_manifest_sha256"],
        "ultrabert-release-inspection": contract["parents"]["ultrabert_release_inspection_sha256"],
    }
    actual = {item["key"]: item["sha256"] for item in external_records}
    if any(actual[key] != value for key, value in expected_roots.items()):
        raise RuntimeError("BOUND_PARENT_RELEASE_ROOT_MISMATCH")
    pins = {
        "model_config_sha256": "model-config", "modeling_source_sha256": "model-implementation",
        "model_weights_sha256": "model-weights", "model_loader_source_sha256": "ffub01-extract",
        "base_runtime_common_sha256": "ffub01-common", "tokenizer_sha256": "tokenizer",
        "tokenizer_config_sha256": "tokenizer-config", "native_feature_source_sha256": "ffub53-engine",
        "selector_source_sha256": "ffub26-predict", "selector_head_sha256": "selector-head",
        "scaler_sha256": "selector-scaler",
    }
    for field, key in pins.items():
        if contract["representation_abi"][field] != actual[key]:
            raise RuntimeError("REPRESENTATION_ABI_SOURCE_PIN_MISMATCH:" + field)
    if contract["representation_abi"]["adapter_feature_source_sha256"] != sha_file(HERE / "gf1_p0_runtime.py"):
        raise RuntimeError("ADAPTER_SOURCE_PIN_MISMATCH")
    upper = contract["resources"]["estimated_encoder_upper_bound"]
    storage = contract["resources"]["storage_budget"]
    if (upper["main_rows"] + upper["native_parity_rows"] + upper["repeat_rows"] != upper["total_rows"]
            or upper["total_rows"] % 4 != 0 or upper["four_sequence_batches"] != upper["total_rows"] // 4
            or upper["total_rows"] > contract["resources"]["max_encoder_input_rows"]
            or upper["four_sequence_batches"] > contract["resources"]["max_four_sequence_batches"]):
        raise RuntimeError("ENCODER_RESOURCE_ARITHMETIC_INVALID")
    storage_sum = sum(storage[key] for key in ("feature_cache_upper_bytes", "native_parity_temporary_upper_bytes",
                       "feature_index_upper_bytes", "population_receipts_logs_upper_bytes",
                       "temporary_working_files_upper_bytes", "fixed_free_space_reserve_bytes"))
    if (storage_sum != storage["required_free_bytes_by_sum"]
            or storage["required_free_bytes_by_sum"] > storage["preflight_free_disk_floor_bytes"]
            or storage["preflight_free_disk_floor_bytes"] != contract["resources"]["host_min_free_disk_bytes"]):
        raise RuntimeError("STORAGE_RESOURCE_ARITHMETIC_INVALID")
    for release_key, parent_key in (("ffub53-release-identity", "ffub53_run_manifest_sha256"),
                                    ("ffub26-release-identity", "ffub26_run_manifest_sha256")):
        identity = json.loads(next(Path(item["path"]).read_text(encoding="utf-8") for item in external_records if item["key"] == release_key))
        if identity.get("run_manifest_sha256") != contract["parents"][parent_key]:
            raise RuntimeError("RELEASE_IDENTITY_DOES_NOT_MATCH_PARENT_MANIFEST:" + release_key)
    source_map = {
        "schema": "ff-gf1-p0-source-map-v1", "run_identity": contract["run_identity"],
        "hash_algorithm": "SHA-256", "path_encoding": "UTF-8 Windows absolute paths for external sources",
        "bound_local_files": local_records, "bound_external_files": external_records,
        "model_contact_during_seal": False, "tokenizer_loaded_during_seal": False, "cuda_initialized_during_seal": False,
    }
    write_json(SOURCE_MAP, source_map)
    payload = {
        "schema": "ff-gf1-p0-seal-v1", "run_identity": contract["run_identity"],
        "sealed_at_utc": datetime.now(timezone.utc).isoformat(timespec="seconds").replace("+00:00", "Z"),
        "contract_json_sha256": sha_file(CONTRACT), "contract_md_sha256": sha_file(CONTRACT_MD),
        "source_map_sha256": sha_file(SOURCE_MAP),
        "parent_run_manifest_roots": expected_roots,
        "model_revision": contract["model"]["identity"],
        "representation_abi_sha256": contract["representation_abi_sha256"],
        "observer_config_sha256": contract["observer_config_sha256"],
    }
    write_json(SEAL, {**payload, "seal_root": sha_canonical(payload)})
    # Independent auditor is a separate implementation; this import occurs after the seal is written.
    import gf1_p0_audit
    try:
        receipt = gf1_p0_audit.audit_premodel()
    except BaseException as exc:
        failure_path = HERE / "GF1-P0-PREMODEL-AUDIT-FAILURE-v01.json"
        if not failure_path.exists():
            write_json(failure_path, {"schema": "ff-gf1-p0-premodel-audit-failure-v1",
                                      "run_identity": contract["run_identity"], "status": "PRESERVED_STOP",
                                      "failure_type": type(exc).__name__, "failure": str(exc),
                                      "model_contact": False, "tokenizer_loaded": False,
                                      "cuda_initialized": False, "repair_in_place": False})
        raise
    print(json.dumps({"status": "SEALED_AND_PREMODEL_AUDITED", "seal_root": sha_canonical(payload),
                      "premodel_audit": receipt, "local_sources": len(local_records),
                      "external_sources": len(external_records)}, sort_keys=True))


if __name__ == "__main__":
    main()
