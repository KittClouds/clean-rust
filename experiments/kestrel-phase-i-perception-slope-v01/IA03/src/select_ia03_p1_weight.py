"""Select the P1 existence weight using only the frozen TRAIN-validation score files."""
from __future__ import annotations

import hashlib
import json
from pathlib import Path


ROOT = Path(__file__).resolve().parents[4]
PHASE = ROOT / "experiments/kestrel-phase-i-perception-slope-v01"
RESULTS = PHASE / "IA03/results/train_validation/P1"
OUT = PHASE / "IA03/results/IA03-P1-LAMBDA-SELECTION.json"
WEIGHTS = (1.5, 2.0, 3.0)


def sha(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main() -> None:
    if OUT.exists():
        raise FileExistsError(f"refusing to overwrite P1 selection: {OUT}")
    rows = []
    for weight in WEIGHTS:
        path = RESULTS / f"lambda-{weight:g}" / "seed-101-SCORED.json"
        record = json.loads(path.read_text(encoding="utf-8"))
        if record.get("mode") != "P1" or record.get("split") != "train_validation" or record.get("seed") != 101:
            raise RuntimeError(f"ineligible P1 selection score: {path}")
        rows.append({"lambda_exist": weight,
                     "exact_typed_span_f1": record["exact_typed_span"]["f1"],
                     "exact_typed_span": record["exact_typed_span"],
                     "score_sha256": sha(path)})
    best = max(row["exact_typed_span_f1"] for row in rows)
    tied = [row for row in rows if best - row["exact_typed_span_f1"] < 1e-4]
    selected = min(tied, key=lambda row: row["lambda_exist"])
    result = {"schema": "kestrel.ia03.p1-weight-selection.v1", "status": "selected_on_train_validation_only",
              "selection_split": "train_validation", "selection_seed": 101,
              "selection_metric": "micro exact typed-span F1 at fixed candidate argmax and 20-mention decoder cap",
              "tie_rule": "Among values within 1e-4 of the maximum, choose the lower lambda_exist.",
              "candidate_rows": rows, "selected_lambda_exist": selected["lambda_exist"],
              "selected_score_sha256": selected["score_sha256"],
              "dev_labels_read": False, "calibration_labels_read": False,
              "replicate_selected_weight_with_seeds": [202, 303]}
    OUT.write_text(json.dumps(result, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(json.dumps(result, sort_keys=True))


if __name__ == "__main__":
    main()
