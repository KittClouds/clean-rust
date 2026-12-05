"""Commit one IA01 DEV prediction file without reading DEV targets or source maps."""
from __future__ import annotations

import argparse
import hashlib
import json
import shutil
import sys
from pathlib import Path


ROOT = Path(__file__).resolve().parents[3]
PHASE = ROOT / "experiments" / "kestrel-phase-i-perception-slope-v01"
PILOT = ROOT / "experiments" / "ff-kestrel-00n" / "phase-b-r2-semantic-contract-reconciliation-v01" / "revisions" / "release-13" / "pilot"
HEAVY = Path(r"D:\kestrel-heavy\kestrel-phase-i-perception-slope-v01")
SEEDS = (101, 202, 303)


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


class PilotPathRouter:
    """Route only cache/config reads to the historical pilot; outputs stay isolated."""
    def __init__(self, cache_pilot: Path, output_root: Path) -> None:
        self.cache_pilot = cache_pilot
        self.output_root = output_root

    def __truediv__(self, child: str) -> Path:
        if child in ("features", "DEV_PILOT_CONFIG_R13_V06.json"):
            return self.cache_pilot / child
        return self.output_root / child


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--arm", choices=("uniform_control", "overlap_curriculum"), required=True)
    parser.add_argument("--seed", type=int, choices=SEEDS, required=True)
    args = parser.parse_args()
    arm_root = HEAVY / "runs" / "IA01" / args.arm
    fit_receipt = arm_root / f"seed-{args.seed}" / "TRAINING_RECEIPT.json"
    checkpoint_source = arm_root / f"seed-{args.seed}" / "checkpoint.pt"
    if not fit_receipt.is_file() or not checkpoint_source.is_file():
        raise FileNotFoundError("committed fit receipt/checkpoint is required before prediction")
    receipt = json.loads(fit_receipt.read_text(encoding="utf-8"))
    if sha256(checkpoint_source) != receipt["checkpoint_sha256"]:
        raise RuntimeError("candidate checkpoint hash does not match fit receipt")

    # Path-only correction to v01: the shared arm workspace is intentionally
    # reused across seeds, while each seed's checkpoint and outputs stay unique.
    workspace = arm_root / "prediction_workspace"
    if workspace.exists() and not workspace.is_dir():
        raise FileExistsError(f"prediction workspace path is not a directory: {workspace}")
    prediction_dir = workspace / "predictions" / "K2_PRETRAINED" / f"seed-{args.seed}"
    if prediction_dir.exists():
        raise FileExistsError(f"refusing to overwrite seed prediction directory: {prediction_dir}")
    target_checkpoint = workspace / "checkpoints" / "K2_PRETRAINED" / f"seed-{args.seed}" / "checkpoint.pt"
    if target_checkpoint.exists():
        raise FileExistsError(f"refusing to overwrite staged seed checkpoint: {target_checkpoint}")
    workspace.mkdir(parents=True, exist_ok=True)
    target_checkpoint.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(checkpoint_source, target_checkpoint)
    if sha256(target_checkpoint) != receipt["checkpoint_sha256"]:
        raise RuntimeError("staged prediction checkpoint hash changed during copy")

    sys.path.insert(0, str(PILOT))
    import predict_r13 as predictor  # immutable inference implementation

    predictor.PILOT = PilotPathRouter(PILOT, workspace)
    predictor.DATA = PILOT / "dataset-r13-unique-train-full-dev"
    predictor.run_prediction("K2_PRETRAINED", args.seed, gold_upstream=False)
    lock_path = prediction_dir / "PREDICTION_LOCK.json"
    prediction_path = prediction_dir / "dev-predictions.jsonl"
    lock = json.loads(lock_path.read_text(encoding="utf-8"))
    if lock["dev_targets_read"] or lock["semantic_record_targets_read_as_model_inputs"]:
        raise RuntimeError("primary prediction process crossed the target boundary")
    if lock["checkpoint_sha256"] != receipt["checkpoint_sha256"]:
        raise RuntimeError("prediction lock references an unexpected checkpoint")
    link = {
        "schema": "kestrel-phase-i.ia01-prediction-link.v1",
        "arm": args.arm,
        "seed": args.seed,
        "fit_receipt_sha256": sha256(fit_receipt),
        "checkpoint_sha256": sha256(checkpoint_source),
        "prediction_lock_path": str(lock_path),
        "prediction_lock_sha256": sha256(lock_path),
        "prediction_path": str(prediction_path),
        "prediction_sha256": sha256(prediction_path),
        "prediction_bytes": prediction_path.stat().st_size,
        "dev_targets_read": False,
        "source_family_metadata_read": False,
    }
    link_path = prediction_dir / "IA01_PREDICTION_LINK.json"
    if link_path.exists():
        raise FileExistsError(f"refusing to overwrite prediction link: {link_path}")
    link_path.write_text(json.dumps(link, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(link, sort_keys=True), flush=True)


if __name__ == "__main__":
    main()
