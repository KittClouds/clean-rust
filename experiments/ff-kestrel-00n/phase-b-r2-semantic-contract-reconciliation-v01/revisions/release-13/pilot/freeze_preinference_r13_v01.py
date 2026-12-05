"""Seal the R13 developmental pilot contract before any model forward."""
from __future__ import annotations

import hashlib
import json
import shutil
import sys
from datetime import datetime, timezone
from pathlib import Path

import torch
import transformers

PILOT = Path(__file__).resolve().parent
ROOT = PILOT.parent
RELEASE = ROOT
RECEIPTS = ROOT / "receipts"
DATA = PILOT / "dataset-r13-unique-train-full-dev"
SNAPSHOT = Path(
    r"C:\Users\shuga\.cache\huggingface\hub\models--dmis-lab--UltraBERT-150M"
    r"\snapshots\f821af159246ab4ac84669d42533281366bc55ab"
)
OUT = RECEIPTS / "PREINFERENCE_FREEZE_R13_V05.json"


def sha(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def record(path: Path) -> dict:
    return {"path": str(path.resolve()), "bytes": path.stat().st_size, "sha256": sha(path)}


def main() -> None:
    if OUT.exists():
        raise SystemExit(f"refusing to replace existing freeze receipt: {OUT}")
    config = PILOT / "DEV_PILOT_CONFIG_R13_V05.json"
    cfg = json.loads(config.read_text(encoding="utf-8"))
    if cfg["status"] != "prospectively_frozen_before_encoder_forward":
        raise SystemExit("pilot configuration is not prospectively frozen")
    if cfg["training"]["optimizer_updates_per_seed_condition"] != 600:
        raise SystemExit("unexpected update budget")

    data_receipt_path = RECEIPTS / "PILOT_DATA_FREEZE_R13.json"
    data_receipt = json.loads(data_receipt_path.read_text(encoding="utf-8"))
    checks = []
    for split in ("train", "dev"):
        for kind in ("inputs", "targets", "source_map"):
            entry = data_receipt[split]["files"][kind]
            path = Path(entry["path"])
            actual = record(path)
            if actual["sha256"] != entry["sha256"] or actual["bytes"] != entry["bytes"]:
                raise SystemExit(f"frozen dataset mismatch: {split}/{kind}")
            checks.append({"split": split, "kind": kind, **actual})

    policy = ROOT / "ANNOTATION_POLICY_v10.md"
    schema = ROOT / "SEMANTIC_OUTPUT_SCHEMA_v06.json"
    scoring = ROOT / "SCORING_SPECIFICATION_v08.md"
    contract_files = [config, PILOT / "DEV_PILOT_CONTRACT_R13_V05.md", policy, schema, scoring]
    contract_hashes = {p.name: record(p) for p in contract_files}
    expected_contracts = {
        "ANNOTATION_POLICY_v10.md": "47fc784cd56f71361486aed433ff7d8aa30626f7f4d07fc08a44871de7b25513",
        "SEMANTIC_OUTPUT_SCHEMA_v06.json": "901ad9a61b41f3fc53bf7bd4ee5a523baf83e390d190bb0b122ef23420a58174",
        "SCORING_SPECIFICATION_v08.md": "7914a96cd5995af9d55666bf6a5eae379a1de4979d538f79f887e596d2bb0f12",
    }
    for name, expected in expected_contracts.items():
        if contract_hashes[name]["sha256"] != expected:
            raise SystemExit(f"contract hash mismatch: {name}")

    code_names = [
        "runtime_metrics.py", "pilot_tasks.py", "r13_model.py", "build_k0_lex_features.py",
        "encode_r13_features.py", "train_r13.py", "predict_r13.py", "predict_prior_r13.py",
        "score_r13_v02.py", "audit_r13_numerical_stability.py", "freeze_preinference_r13_v01.py",
    ]
    code_hashes = {name: record(PILOT / name) for name in code_names}

    phase_a = ROOT.parents[2] / "phase-a-substrate-qualification-v01"
    phase_a_files = [phase_a / "MODEL_MANIFEST.json", phase_a / "REFERENCE_PROBE_RECEIPT.json"]
    phase_a_hashes = {p.name: record(p) for p in phase_a_files}
    model_manifest = json.loads((phase_a / "MODEL_MANIFEST.json").read_text(encoding="utf-8"))
    if model_manifest["model"]["revision"] != cfg["model"]["revision"]:
        raise SystemExit("Phase A model revision differs from pilot configuration")

    model_files = {}
    for item in model_manifest["model"]["files"]:
        path = SNAPSHOT / item["name"]
        actual = record(path)
        if actual["sha256"] != item["sha256"] or actual["bytes"] != item["bytes"]:
            raise SystemExit(f"snapshot does not match Phase A manifest: {item['name']}")
        model_files[item["name"]] = actual

    prior = RECEIPTS / "TASK_PRIOR_CENSUS_R13_V03.json"
    smoke = RECEIPTS / "HEAD_INTERFACE_SMOKE_R13_V02.json"
    scorer_check = RECEIPTS / "SCORER_GOLD_SELF_CHECK_R13_V01.json"
    tokenizer = RECEIPTS / "TOKENIZER_AUDIT_R13.json"
    support_receipts = {p.name: record(p) for p in (data_receipt_path, prior, smoke, scorer_check, tokenizer)}
    self_check = json.loads(scorer_check.read_text(encoding="utf-8"))
    if self_check["status"] != "engineering_self_check_pass" or self_check["model_contact"]:
        raise SystemExit("head smoke receipt is not an engineering-only pass")
    prior_data = json.loads(prior.read_text(encoding="utf-8"))
    if not prior_data["train_only"] or prior_data["dev_targets_read"]:
        raise SystemExit("task prior census is not TRAIN-only")
    score_data = json.loads(scorer_check.read_text(encoding="utf-8"))
    if score_data["model_contact"] or score_data["model_predictions_read"]:
        raise SystemExit("scorer self-check unexpectedly involved model results")

    output_dirs = [PILOT / "features", PILOT / "checkpoints", PILOT / "predictions"]
    existing = [str(p) for p in output_dirs if p.exists()]
    if existing:
        raise SystemExit(f"refusing freeze after output directories already exist: {existing}")

    receipt = {
        "schema": "ff-kestrel-00n.r13-preinference-freeze.v1",
        "run_id": cfg["run_id"],
        "status": "sealed_before_first_model_forward",
        "frozen_at_utc": datetime.now(timezone.utc).isoformat(),
        "configuration": contract_hashes[config.name],
        "contract_hashes": contract_hashes,
        "code_hashes": code_hashes,
        "dataset_files_verified_against_freeze": checks,
        "support_receipts": support_receipts,
        "phase_a": {
            "manifest_and_probe_receipts": phase_a_hashes,
            "model_revision": cfg["model"]["revision"],
            "loaded_encoder_parameters": model_manifest["model"]["loaded_encoder_parameters"],
            "phase_a_probe_sha256": "9a8b6906a9690bd539b43d6059e4ef9ea75074893f31f5b10b29475a104c52c1",
            "snapshot_files": model_files,
        },
        "runtime": {
            "python": sys.version,
            "torch": torch.__version__,
            "transformers": transformers.__version__,
            "cuda_available": torch.cuda.is_available(),
            "device": torch.cuda.get_device_name(0) if torch.cuda.is_available() else None,
            "device_total_memory_bytes": torch.cuda.get_device_properties(0).total_memory if torch.cuda.is_available() else None,
            "pilot_declared_precision": "FP32; TF32 disabled; deterministic algorithms; cuDNN benchmark disabled",
            "disk_free_bytes": shutil.disk_usage(PILOT).free,
        },
        "scope": {
            "dev_targets_read_by_training": False,
            "primary_predictions_committed_before_dev_scoring": True,
            "gold_upstream_diagnostic_after_all_primary_locks": True,
            "qual_generated_or_accessed": False,
            "protected_data_accessed": False,
            "backbone_or_lora_updates": 0,
            "frozen_encoder_parameter_count": 151032576,
            "maximum_added_trainable_parameters": 1609095,
            "optimizer_updates_per_learned_lane_seed": 600,
            "seeds": [101, 202, 303],
            "post_dev_tuning_or_threshold_selection": "forbidden",
        },
        "precontact_state": {
            "encoder_forward_calls": 0,
            "optimizer_updates": 0,
            "dev_model_predictions": 0,
            "output_directories_absent": True,
            "all_source_code_and_contract_hashes_frozen": True,
        },
    }
    receipt["freeze_script_sha256"] = sha(Path(__file__))
    RECEIPTS.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps(receipt, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"path": str(OUT), "sha256": sha(OUT), "status": receipt["status"]}, sort_keys=True))


if __name__ == "__main__":
    main()
