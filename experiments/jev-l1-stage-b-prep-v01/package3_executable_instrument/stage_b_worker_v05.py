"""Bound GPU extraction, prediction, and post-seal scoring for Stage B."""

from __future__ import annotations

import argparse
import json
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))

from stage_b_controls_v03 import bound_document, require, sha_file


def cap_gpu(torch):
    require(torch.cuda.is_available(), "Stage B requires CUDA")
    free, total = torch.cuda.mem_get_info(0)
    require(free >= 8704 << 20, "STAGE_B_ADMISSION_DEFERRED_INSUFFICIENT_VRAM")
    require(torch.cuda.get_device_name(0) == "NVIDIA GeForce RTX 3080", "GPU identity mismatch")
    torch.cuda.set_per_process_memory_fraction(min(1.0, (8 << 30) / total), 0)


def extract(dev, grant):
    package = Path(__file__).resolve().parents[1] / "package2_scientific_population"
    sys.path.insert(0, str(package))
    import extract_stage_b_dev_features_v02 as extractor

    require(sha_file(dev / "dev-panel-seal-v01.json") == grant["dev_panel_seal_sha256"], "Extraction panel seal drift")
    for name in (
        "dev-state-features-v01.npy", "dev-candidate-features-v01.npy",
        "dev-feature-cache-seal-v01.json", "dev-feature-repeat-receipt-v01.json",
    ):
        require(not (dev / name).exists(), f"Refusing existing extraction output: {name}")
    cap_gpu(extractor.torch)
    extractor.extract_and_seal(dev)


def score(analyzer, run_dir, prediction_seal, target_path, grant, authority_digest):
    seal, _, _ = analyzer.verify_prediction_seal(prediction_seal)
    require(seal["seal_root_sha256"] == grant["prediction_seal_root_sha256"], "Prediction seal drift")
    require(seal["join_table_sha256"] == grant["join_table_sha256"], "Prediction join drift")
    expected_targets = grant["target_join_sha256"]
    require(sha_file(target_path) == expected_targets, "Scoring target digest drift")
    output = run_dir / "analysis-v01"
    output.mkdir()
    analysis = output / "dev-analysis-v01.json"
    replay = output / "independent-replay-receipt-v01.json"
    analyzer.analyze_sealed_predictions(prediction_seal, target_path, expected_targets, analysis)
    replay_summary = analyzer.independent_replay_verify(prediction_seal, target_path, expected_targets, analysis)
    with replay.open("x", encoding="utf-8") as stream:
        json.dump(replay_summary, stream, indent=2, allow_nan=False)
        stream.write("\n")
    receipt = {
        "schema": "jev-l1-stage-b-score-phase-receipt-v03",
        "status": "STAGE_B_SCORE_AND_REPLAY_PASS",
        "scoring_grant_sha256": authority_digest,
        "library_event": grant["library_event"],
        "prediction_seal_root_sha256": seal["seal_root_sha256"],
        "join_table_sha256": seal["join_table_sha256"],
        "target_join_sha256": expected_targets,
        "analysis_sha256": sha_file(analysis),
        "replay_receipt_sha256": sha_file(replay),
    }
    with (output / "score-phase-receipt-v03.json").open("x", encoding="utf-8") as stream:
        json.dump(receipt, stream, indent=2, allow_nan=False)
        stream.write("\n")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("phase", choices=("ExtractFeatures", "PredictOnly", "ScoreAndReplay"))
    parser.add_argument("root", type=Path)
    parser.add_argument("run_dir", type=Path)
    parser.add_argument("grant_path", type=Path)
    parser.add_argument("grant_digest")
    args = parser.parse_args()
    grant = bound_document(args.grant_path, args.grant_digest)
    dev = args.root / "public/dev"
    if args.phase == "ExtractFeatures":
        extract(dev, grant)
    elif args.phase == "PredictOnly":
        import run_stage_b_native_v05_predict as predictor

        cap_gpu(predictor.torch)
        predictor.run_predict_v02(
            args.run_dir, args.grant_path, Path(grant["blind_comparison_receipt_path"]), dev
        )
    else:
        import stage_b_analyze_and_replay_v01 as analyzer

        score(
            analyzer, args.run_dir,
            args.root / "runs/PredictOnly/predictions-v01/prediction-seal-v01.json",
            args.root / "custody/panel/dev-panel-targets-v01.jsonl",
            grant, args.grant_digest,
        )


if __name__ == "__main__":
    main()
