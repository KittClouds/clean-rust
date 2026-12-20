"""Reproduce frozen FPI second-pass readers without fitting or feature extraction."""
from __future__ import annotations

import argparse
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import sys
from datetime import datetime, timezone

os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
os.environ["OMP_NUM_THREADS"] = "2"
os.environ["MKL_NUM_THREADS"] = "2"

import torch

ROOT = Path(__file__).resolve().parent
REPO = ROOT.parents[1]
SECOND = REPO / "experiments/fpi-binding-transfer-dev-plan-v01"
RUN = Path("D:/codex-runs/fpi-binding-transfer-dev-v03")
V04 = Path("D:/codex-runs/fpi-00-frozen-plastic-interface-v04")
V03_RESULT_SHA = "58d9ad9d9f49ea64c13b8515e3b6778da7e8a6e5ba91279ee83c3a55e07f2e96"
V03_RESCORE_SHA = "3fa85f1b73e5feee7b607f15ab4858b421a57c97b2e1252c6f56a29d66b00c03"


def sha_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def load_second_pass():
    path = SECOND / "second_pass_v03.py"
    spec = importlib.util.spec_from_file_location("fpi_second_pass_v03_frozen", path)
    module = importlib.util.module_from_spec(spec)
    assert spec and spec.loader
    spec.loader.exec_module(module)
    return module


def main(output_path: Path) -> dict:
    torch.set_num_threads(2)
    torch.set_num_interop_threads(1)
    result_path = RUN / "second-pass-v03.json"
    rescore_path = RUN / "second-pass-v03-rescore-v03.json"
    manifest_path = RUN / "second-pass-v03-input-manifest.json"
    result = json.loads(result_path.read_text(encoding="utf-8"))
    rescore = json.loads(rescore_path.read_text(encoding="utf-8"))
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    checks = {
        "v03_result_hash": sha_file(result_path) == V03_RESULT_SHA,
        "v03_rescore_hash": sha_file(rescore_path) == V03_RESCORE_SHA,
        "manifest_hash_matches_result": sha_file(manifest_path) == result["input_manifest"]["sha256"],
        "rescore_integrity_pass": rescore["integrity"]["audit_pass"],
        "input_pins_match": result["dataset_pins"] == manifest["dataset_pins"],
    }
    expected_derived = {(x["seed"], x["split"], x["kind"]): x["sha256"]
        for x in rescore["integrity"]["derived_files"]}
    for seed, entry in result["seed_results"].items():
        for split, block in entry["splits"].items():
            for kind, path_text in block["files"].items():
                path = Path(path_text)
                key = (seed, split, kind)
                checks[f"derived/{seed}/{split}/{kind}"] = (
                    key in expected_derived and sha_file(path) == expected_derived.get(key))
    for split, expected in result["dataset_pins"]["corpus_split_sha256"].items():
        path = V04 / "stage0a2r_corpus" / f"{split.lower()}.jsonl"
        checks[f"corpus/{split}"] = sha_file(path) == expected

    module = load_second_pass()
    reader_results = {}
    if all(checks.values()):
        for seed, entry in result["seed_results"].items():
            for arm_name, arm in entry["readers"].items():
                model = module.PairScorer(interaction=(arm_name == "joint_D"))
                weights = torch.load(arm["weight_file"]["path"], map_location="cpu", weights_only=True)
                model.load_state_dict(weights, strict=True)
                state_ok = module.state_sha(model) == arm["state_sha256"]
                weight_ok = sha_file(Path(arm["weight_file"]["path"])) == arm["weight_file"]["sha256"]
                checks[f"checkpoint/{seed}/{arm_name}"] = state_ok and weight_ok
                for split in ("DEV_B_TUNE", "DEV_B_CONFIRM"):
                    key = f"{seed}/{split}/{arm_name}"
                    replay = module.evaluate(model, entry["splits"][split], split, arm_name)
                    frozen = arm["evaluation"][split]
                    exact_predictions = replay["predictions"] == frozen["predictions"]
                    same_scores = all(replay[name] == frozen[name] for name in (
                        "exact_ordered", "role_scorable", "gold_pair_in_menu", "gold_pair_missing",
                        "correct_abstentions", "full_observation_query_record_exact"))
                    checks[f"prediction_replay/{key}"] = exact_predictions and same_scores
                    reader_results[key] = {
                        "checkpoint_sha256": arm["weight_file"]["sha256"],
                        "state_sha256": arm["state_sha256"],
                        "prediction_rows": len(replay["predictions"]),
                        "exact_ordered": replay["exact_ordered"],
                        "role_scorable": replay["role_scorable"],
                        "prediction_match": exact_predictions,
                        "summary_match": same_scores,
                    }

    output = {
        "identity": "FPI_BINDING_THIRD_PASS_DEV_V01_V03_REPRODUCTION",
        "classification": "opened_development_reproduction_no_fit",
        "created_utc": datetime.now(timezone.utc).isoformat(),
        "source_result": {"path": str(result_path), "sha256": sha_file(result_path)},
        "source_rescore": {"path": str(rescore_path), "sha256": sha_file(rescore_path)},
        "checks": checks,
        "all_checks_pass": all(checks.values()),
        "readers": reader_results,
        "limits": ["No model fitting", "No GPU", "No new feature extraction",
            "V03 CONFIRM remains opened development evidence"],
    }
    output_path.parent.mkdir(parents=True, exist_ok=True)
    with output_path.open("x", encoding="utf-8") as f:
        json.dump(output, f, indent=2, ensure_ascii=False)
        f.write("\n")
    return output


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    print(json.dumps(main(args.output), indent=2, ensure_ascii=False))
