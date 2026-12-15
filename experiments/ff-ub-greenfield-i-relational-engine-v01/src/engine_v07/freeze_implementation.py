"""Freeze the exact Greenfield I implementation and its pre-model receipts."""
from __future__ import annotations

import hashlib
import json
from pathlib import Path
from typing import Any


CAMPAIGN_DIR = Path(__file__).resolve().parents[2]
RUN_DIR = Path("D:/phoenix-target-overgraph/ff-greenfield-i-target/greenfield-i-v01")
POPULATION_DIR = Path("D:/phoenix-target-overgraph/ff-greenfield-i-target/population-v02")
PRIOR_MANIFEST_PATH = CAMPAIGN_DIR / "ENGINEERING-SOURCE-MANIFEST-v06.json"
PRIOR_MODEL_STOP = RUN_DIR / "attempt-02" / "ATTEMPT-STOP-v01.json"
PRIOR_ADMISSION_STOP = RUN_DIR / "attempt-03" / "ATTEMPT-STOP-v01.json"
PRIOR_ADMISSION_STOP_V04 = RUN_DIR / "attempt-04" / "ATTEMPT-STOP-v01.json"
PRIOR_HOST_STOP_V05_R01 = RUN_DIR / "attempt-05-r01" / "ATTEMPT-STOP-v01.json"
PRIOR_STORE_STOP_V05_R02 = RUN_DIR / "attempt-05-r02" / "ATTEMPT-STOP-v01.json"
RESOURCE_LEDGER_PATH = RUN_DIR / "RESOURCE-LEDGER-v01.jsonl"
SNAPSHOT_V02 = CAMPAIGN_DIR / "implementation-snapshots" / "v02" / "SOURCE-SNAPSHOT-INDEX-v01.json"
SNAPSHOT_V03 = CAMPAIGN_DIR / "implementation-snapshots" / "v03" / "SOURCE-SNAPSHOT-INDEX-v01.json"
SNAPSHOT_V04 = CAMPAIGN_DIR / "implementation-snapshots" / "v04" / "SOURCE-SNAPSHOT-INDEX-v01.json"
SNAPSHOT_V05 = CAMPAIGN_DIR / "implementation-snapshots" / "v05" / "SOURCE-SNAPSHOT-INDEX-v01.json"
SNAPSHOT_V06 = CAMPAIGN_DIR / "implementation-snapshots" / "v06" / "SOURCE-SNAPSHOT-INDEX-v01.json"
OUTPUT_PATH = CAMPAIGN_DIR / "ENGINEERING-SOURCE-MANIFEST-v07.json"
PREMODEL_PATH = CAMPAIGN_DIR / "PREMODEL-VERIFICATION-RECEIPT-v07.json"
SOURCE_PATHS = (
    "src/engine_v01/admission.py",
    "src/engine_v01/audit_commit.py",
    "src/engine_v01/evaluate_development.py",
    "src/engine_v01/freeze_implementation.py",
    "src/engine_v01/native_adapter.py",
    "src/engine_v01/observer_inputs.py",
    "src/engine_v01/pre_model_verify.py",
    "src/engine_v01/prepare_run-v03.py",
    "src/engine_v01/resource_monitor.py",
    "src/engine_v01/run_predict.py",
    "src/engine_v01/runtime_scoring.py",
    "src/engine_v01/surface_plan.py",
    "src/engine_v01/test_development_evaluation.py",
    "src/engine_v01/test_engine_v01.py",
    "src/engine_v01/test_resource_monitor.py",
    "src/engine_v01/test_surface_plan.py",
    "src/engine_v01/trajectory_runner.py",
    "src/v02/audit_population.py",
    "src/v02/policy_core.py",
    "src/v02/population.py",
    "src/v02/reference.py",
    "src/v02/test_v02.py",
    "src/engine_v02/audit_commit.py",
    "src/engine_v02/evaluate_development.py",
    "src/engine_v02/freeze_implementation.py",
    "src/engine_v02/pre_model_verify.py",
    "src/engine_v02/run_predict.py",
    "src/engine_v05/audit_commit.py",
    "src/engine_v05/evaluate_development.py",
    "src/engine_v05/freeze_implementation.py",
    "src/engine_v05/pre_model_verify.py",
    "src/engine_v05/run_predict.py",
    "src/engine_v06/audit_commit.py",
    "src/engine_v06/evaluate_development.py",
    "src/engine_v06/freeze_implementation.py",
    "src/engine_v06/native_adapter.py",
    "src/engine_v06/pre_model_verify.py",
    "src/engine_v06/run_predict.py",
    "src/engine_v06/test_feature_store.py",
    "src/engine_v07/audit_commit.py",
    "src/engine_v07/evaluate_development.py",
    "src/engine_v07/freeze_implementation.py",
    "src/engine_v07/native_adapter.py",
    "src/engine_v07/pre_model_verify.py",
    "src/engine_v07/run_predict.py",
    "src/engine_v07/test_feature_store.py",
)


def sha_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def read_json(path: Path) -> dict[str, Any]:
    return json.loads(path.read_text(encoding="utf-8"))


def main() -> dict[str, Any]:
    if OUTPUT_PATH.exists():
        raise FileExistsError("SOURCE_MANIFEST_EXISTS; preserve and version forward")
    seal = read_json(CAMPAIGN_DIR / "CONTRACT-SEAL-v01.json")
    if seal.get("status") != "SEALED" or seal.get("contract_root") != \
            "22ddb16ab66e1a604d38797b216d515c16a1469a5a66a720ca1038d36cb99454":
        raise ValueError("CONTRACT_SEAL_BINDING")
    premodel_path = PREMODEL_PATH
    premodel = read_json(premodel_path)
    if premodel.get("status") != "PASS_CPU_ONLY_PREMODEL_CHECKS" or premodel.get("truth_opened") is not False or \
            premodel.get("model_contact") is not False:
        raise ValueError("PREMODEL_RECEIPT_NOT_PASS")
    prior_manifest = read_json(PRIOR_MANIFEST_PATH)
    snapshot_v06 = read_json(SNAPSHOT_V06)
    if snapshot_v06.get("snapshot_id") != "implementation-v06" or \
            snapshot_v06.get("source_manifest_sha256") != sha_file(PRIOR_MANIFEST_PATH):
        raise ValueError("V06_SOURCE_MANIFEST_SNAPSHOT_BINDING")
    model_stop_receipt = read_json(PRIOR_MODEL_STOP)
    admission_stop_receipt = read_json(PRIOR_ADMISSION_STOP)
    admission_stop_receipt_v04 = read_json(PRIOR_ADMISSION_STOP_V04)
    host_stop_receipt_v05_r01 = read_json(PRIOR_HOST_STOP_V05_R01)
    store_stop_receipt_v05_r02 = read_json(PRIOR_STORE_STOP_V05_R02)
    resource_rows = [json.loads(line) for line in RESOURCE_LEDGER_PATH.read_text(encoding="utf-8").splitlines()
                     if line.strip()]
    prior_model_rows = [row for row in resource_rows
                        if row.get("attempt_id") == "predict-dev-ab-v02-attempt-01"]
    prior_admission_rows = [row for row in resource_rows
                            if row.get("attempt_id") == "predict-dev-ab-v03-attempt-01"]
    prior_admission_rows_v04 = [row for row in resource_rows
                                if row.get("attempt_id") == "predict-dev-ab-v04-attempt-01"]
    prior_host_rows_v05_r01 = [row for row in resource_rows
                               if row.get("attempt_id") == "predict-dev-ab-v05-attempt-01"]
    prior_store_rows_v05_r02 = [row for row in resource_rows
                                if row.get("attempt_id") == "predict-dev-ab-v05-attempt-02"]
    for snapshot_path in (SNAPSHOT_V02, SNAPSHOT_V03, SNAPSHOT_V04, SNAPSHOT_V05, SNAPSHOT_V06):
        snapshot = read_json(snapshot_path)
        for item in snapshot["sources"]:
            source_path = CAMPAIGN_DIR / Path(item["snapshot_path"])
            if source_path.stat().st_size != item["bytes"] or sha_file(source_path) != item["sha256"]:
                raise ValueError("SOURCE_SNAPSHOT_INTEGRITY:" + str(source_path))
    if prior_manifest.get("status") != "FROZEN_BEFORE_MODEL_CONTACT" or \
            model_stop_receipt.get("status") != "STOP_PRESERVED" or \
            model_stop_receipt.get("attempt_id") != "predict-dev-ab-v02-attempt-01" or \
            model_stop_receipt.get("model_contact") is not True or \
            model_stop_receipt.get("truth_opened") is not False or \
            model_stop_receipt.get("partial_cache") is not None or \
            admission_stop_receipt.get("status") != "STOP_PRESERVED" or \
            admission_stop_receipt.get("attempt_id") != "predict-dev-ab-v03-attempt-01" or \
            admission_stop_receipt.get("model_contact") is not False or \
            admission_stop_receipt.get("truth_opened") is not False or \
            admission_stop_receipt_v04.get("status") != "STOP_PRESERVED" or \
            admission_stop_receipt_v04.get("attempt_id") != "predict-dev-ab-v04-attempt-01" or \
            admission_stop_receipt_v04.get("model_contact") is not False or \
            admission_stop_receipt_v04.get("truth_opened") is not False or \
            host_stop_receipt_v05_r01.get("attempt_id") != "predict-dev-ab-v05-attempt-01" or \
            host_stop_receipt_v05_r01.get("model_contact") is not False or \
            host_stop_receipt_v05_r01.get("truth_opened") is not False or \
            store_stop_receipt_v05_r02.get("attempt_id") != "predict-dev-ab-v05-attempt-02" or \
            store_stop_receipt_v05_r02.get("model_contact") is not True or \
            store_stop_receipt_v05_r02.get("truth_opened") is not False or \
            store_stop_receipt_v05_r02.get("partial_cache", {}).get("bytes_present") != 8_053_063_680 or \
            store_stop_receipt_v05_r02.get("partial_cache", {}).get("sha256") != \
            "6436ee95000d2078aeb4ba12df0194825d68898e455c1c2a3a56f07cc3211b62" or \
            len(prior_model_rows) != 1 or prior_model_rows[0].get("status") != "STOP_RESOURCE_MONITOR" or \
            len(prior_admission_rows) != 1 or prior_admission_rows[0].get("status") != "STOP_HOST_MEMORY_ADMISSION" or \
            len(prior_admission_rows_v04) != 1 or prior_admission_rows_v04[0].get("status") != "STOP_HOST_MEMORY_ADMISSION" or \
            len(prior_host_rows_v05_r01) != 1 or prior_host_rows_v05_r01[0].get("status") != "STOP_HOST_MEMORY_ADMISSION" or \
            len(prior_store_rows_v05_r02) != 1 or prior_store_rows_v05_r02[0].get("status") != "STOP_FEATURE_STORE_BOOKKEEPING":
        raise ValueError("PREDECESSOR_STOP_OR_RESOURCE_IDENTITY")
    plan_path = RUN_DIR / "RUN-PLAN-v02.json"
    plan = read_json(plan_path)
    pop_manifest_path = POPULATION_DIR / "POPULATION-MANIFEST-v02.json"
    pop_audit_path = POPULATION_DIR / "POPULATION-AUDIT-v02.json"
    source_map_path = CAMPAIGN_DIR / "SOURCE-MAP-v01.json"
    contract_files = ["GREENFIELD-I-EXECUTION-CONTRACT-v01.json", "GREENFIELD-I-EXECUTION-CONTRACT-v01.md",
                      "INHERITANCE-MANIFEST-v01.json", "RESOURCE-ALLOCATION-v01.json", "SOURCE-MAP-v01.json",
                      "CONTRACT-SEAL-v01.json", "verify_contract.py", "seal_contract.py"]
    contract_inputs = []
    for relative in contract_files:
        path = CAMPAIGN_DIR / relative
        contract_inputs.append({"path": relative, "bytes": path.stat().st_size, "sha256": sha_file(path)})
    source_entries = []
    for relative in SOURCE_PATHS:
        path = CAMPAIGN_DIR / Path(relative)
        source_entries.append({"path": relative, "bytes": path.stat().st_size, "sha256": sha_file(path)})
    if premodel.get("run_plan_sha256") != sha_file(plan_path) or \
            premodel.get("population_manifest_sha256") != sha_file(pop_manifest_path) or \
            plan.get("contract_root") != seal["contract_root"]:
        raise ValueError("PREMODEL_OR_PLAN_IDENTITY_MISMATCH")
    manifest = {
        "schema": "ff-greenfield-i-engineering-source-manifest-v1",
        "status": "FROZEN_BEFORE_MODEL_CONTACT",
        "campaign": "ff-ub-greenfield-i-relational-engine-v01",
        "contract_root": seal["contract_root"],
        "population_manifest_sha256": sha_file(pop_manifest_path),
        "population_audit_sha256": sha_file(pop_audit_path),
        "source_map_sha256": sha_file(source_map_path),
        "run_plan_sha256": sha_file(plan_path),
        "run_plan_identity": {"path": str(plan_path), "feature_rows_forecast": plan["static_unique_feature_rows"],
                              "encoder_rows_upper_bound": plan["encoder_forecast"]["conservative_dev_ab_upper_bound"],
                              "head_rows_upper_bound": plan["head_forecast"]["conservative_dev_ab_upper_bound"],
                              "feature_cache_max_bytes": plan["feature_cache_max_bytes"]},
        "pre_model_receipt": {"path": str(premodel_path), "bytes": premodel_path.stat().st_size,
                              "sha256": sha_file(premodel_path)},
        "predecessor": {
            "source_manifest_v06_sha256": sha_file(PRIOR_MANIFEST_PATH),
            "source_manifest_v06_status": prior_manifest.get("status"),
            "monitor_stop_path": str(PRIOR_MODEL_STOP),
            "monitor_stop_sha256": sha_file(PRIOR_MODEL_STOP),
            "host_admission_stop_path": str(PRIOR_ADMISSION_STOP),
            "host_admission_stop_sha256": sha_file(PRIOR_ADMISSION_STOP),
            "host_admission_stop_v04_path": str(PRIOR_ADMISSION_STOP_V04),
            "host_admission_stop_v04_sha256": sha_file(PRIOR_ADMISSION_STOP_V04),
            "host_admission_stop_v05_r01_path": str(PRIOR_HOST_STOP_V05_R01),
            "host_admission_stop_v05_r01_sha256": sha_file(PRIOR_HOST_STOP_V05_R01),
            "feature_store_stop_v05_r02_path": str(PRIOR_STORE_STOP_V05_R02),
            "feature_store_stop_v05_r02_sha256": sha_file(PRIOR_STORE_STOP_V05_R02),
            "prior_resource_ledger_sha256": sha_file(RESOURCE_LEDGER_PATH),
            "prior_resource_rows": [prior_model_rows[0], prior_admission_rows[0], prior_admission_rows_v04[0],
                                     prior_host_rows_v05_r01[0], prior_store_rows_v05_r02[0]],
            "v02_source_snapshot_index_sha256": sha_file(SNAPSHOT_V02),
            "v03_source_snapshot_index_sha256": sha_file(SNAPSHOT_V03),
            "v04_source_snapshot_index_sha256": sha_file(SNAPSHOT_V04),
            "v05_source_snapshot_index_sha256": sha_file(SNAPSHOT_V05),
            "v06_source_snapshot_index_sha256": sha_file(SNAPSHOT_V06),
        },
        "contract_inputs": contract_inputs,
        "sources": source_entries,
        "model_and_truth_contact_before_freeze": False,
    }
    with OUTPUT_PATH.open("x", encoding="utf-8", newline="\n") as stream:
        json.dump(manifest, stream, indent=2, sort_keys=True)
        stream.write("\n")
    return {"status": manifest["status"], "path": str(OUTPUT_PATH),
            "sha256": sha_file(OUTPUT_PATH), "source_count": len(source_entries),
            "contract_root": manifest["contract_root"], "run_plan_sha256": manifest["run_plan_sha256"]}


if __name__ == "__main__":
    print(json.dumps(main(), indent=2, sort_keys=True))
