from __future__ import annotations

import hashlib
import json
from pathlib import Path

import numpy as np
import torch
from torch import nn


ROOT = Path(__file__).resolve().parents[4]
II02 = ROOT / "experiments/kestrel-phase-ii-binding-traverse-v01/II02"
HEAVY = Path(r"D:\kestrel-heavy\kestrel-phase-ii-binding-traverse-v01\runs\II02\rcao_pilot\attempt-002")
DECISION_LOCK = II02 / "II02-RCAO-DECISION-LOCK-V01.json"
TRAINING_RECEIPT = HEAVY / "models/seed-101-pilot-50/TRAINING-RECEIPT.json"
CHECKPOINT = HEAVY / "models/seed-101-pilot-50/rcao.pt"
DEV_DIR = HEAVY / "dev_continuity/seed-101"
OUT = HEAVY / "decisions/seed-101"


class RCAO(nn.Module):
    def __init__(self) -> None:
        super().__init__()
        self.net = nn.Sequential(nn.Linear(351, 64), nn.GELU(), nn.Linear(64, 1))

    def forward(self, x: torch.Tensor) -> torch.Tensor:
        return self.net(x).squeeze(-1)


def sha(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def read_jsonl(path: Path) -> list[dict]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line]


def eligible(record: dict) -> bool:
    return all(p.get("resolution_status") == "resolved" and p.get("entity_cluster_id") is not None
               for p in record.get("participants", []))


def main() -> None:
    decision = json.loads(DECISION_LOCK.read_text(encoding="utf-8"))
    receipt = json.loads(TRAINING_RECEIPT.read_text(encoding="utf-8"))
    prediction_manifest = json.loads((DEV_DIR / "PREDICTION-MANIFEST.json").read_text(encoding="utf-8"))
    if decision["status"] != "FROZEN_BEFORE_RCAO_OPTIMIZER_UPDATES":
        raise RuntimeError("decision contract is not frozen")
    if receipt["status"] != "PILOT_COMPLETE" or receipt["optimizer_updates"] != 50:
        raise RuntimeError("missing expected 50-update training receipt")
    if prediction_manifest["status"] != "CANDIDATES_COMMITTED_BEFORE_TARGET_LABEL_READ" or prediction_manifest["target_files_opened"]:
        raise RuntimeError("DEV candidates are not committed before label access")
    if OUT.exists():
        raise FileExistsError(f"refusing to overwrite RCAO DEV decisions: {OUT}")

    features = np.load(DEV_DIR / "candidate_features.f32.npy", mmap_mode="r")
    metadata = read_jsonl(DEV_DIR / "candidate_meta.jsonl")
    input_rows = {r["document_id"]: r for r in read_jsonl(DEV_DIR / "predictions.jsonl")}
    if len(features) != len(metadata) or len(metadata) != prediction_manifest["candidate_rows"]:
        raise RuntimeError("DEV candidate feature/meta alignment failure")
    artifact = torch.load(CHECKPOINT, map_location="cpu", weights_only=False)
    model = RCAO().eval()
    model.load_state_dict(artifact["state_dict"], strict=True)
    mean = np.asarray(artifact["feature_mean"], dtype=np.float32)
    std = np.asarray(artifact["feature_std"], dtype=np.float32)
    if mean.shape != (351,) or std.shape != (351,) or not np.isfinite(std).all() or np.any(std <= 0):
        raise RuntimeError("invalid frozen RCAO standardization arrays")
    z = np.nan_to_num((np.asarray(features, dtype=np.float32) - mean) / std, nan=0.0, posinf=0.0, neginf=0.0)
    with torch.inference_mode():
        compatibility = torch.sigmoid(model(torch.from_numpy(z))).numpy()
    raw = 1.0 / (1.0 + np.exp(-np.asarray(features[:, 328], dtype=np.float64)))
    t_raw = float(receipt["raw_score_calibration"]["threshold"])
    t_rcao = float(receipt["rcao_score_calibration"]["threshold"])

    by_doc: dict[str, list[int]] = {}
    for i, row in enumerate(metadata):
        by_doc.setdefault(row["document_id"], []).append(i)
    decisions = []
    outputs = {"R0": [], "R1": [], "RCAO1": []}
    counts = {m: {"retained": 0, "removed": 0, "unresolved_passthrough": 0} for m in outputs}
    for doc_id, base_row in input_rows.items():
        records = list(base_row["prediction"]["semantic_records"])
        if len(records) != len(by_doc.get(doc_id, [])):
            raise RuntimeError(f"record/candidate alignment mismatch for {doc_id}")
        indices = by_doc.get(doc_id, [])
        keep = {name: [] for name in outputs}
        for j, i in enumerate(indices):
            record = records[j]
            meta_record = metadata[i]["record"]
            if record != meta_record:
                raise RuntimeError("committed prediction and candidate metadata diverged")
            is_eligible = eligible(record)
            keep_r1 = (raw[i] >= t_raw) if is_eligible else True
            keep_rcao = (compatibility[i] >= t_rcao) if is_eligible else True
            keep["R0"].append(record)
            if keep_r1:
                keep["R1"].append(record)
                counts["R1"]["retained"] += 1
            else:
                counts["R1"]["removed"] += 1
            if keep_rcao:
                keep["RCAO1"].append(record)
                counts["RCAO1"]["retained"] += 1
            else:
                counts["RCAO1"]["removed"] += 1
            if not is_eligible:
                counts["R1"]["unresolved_passthrough"] += 1
                counts["RCAO1"]["unresolved_passthrough"] += 1
            decisions.append({"document_id": doc_id, "candidate_index": j,
                              "predicate": record["predicate"], "resolved_participants": is_eligible,
                              "raw_predicate_probability": float(raw[i]),
                              "rcao_compatibility_score": float(compatibility[i]),
                              "R1_keep": bool(keep_r1), "RCAO1_keep": bool(keep_rcao),
                              "record_id": record.get("record_id"), "event_id": record.get("event_id")})
        counts["R0"]["retained"] += len(keep["R0"])
        counts["R0"]["removed"] += 0
        for method in outputs:
            row = json.loads(json.dumps(base_row))
            row["prediction"]["semantic_records"] = keep[method]
            row["diagnostics"]["rcao_pilot_method"] = method
            outputs[method].append(row)

    OUT.mkdir(parents=True)
    for method, rows in outputs.items():
        path = OUT / f"{method}-predictions.jsonl"
        path.write_text("".join(json.dumps(r, ensure_ascii=False, separators=(",", ":")) + "\n" for r in rows), encoding="utf-8")
    decisions_path = OUT / "candidate-decisions.jsonl"
    decisions_path.write_text("".join(json.dumps(r, sort_keys=True, separators=(",", ":")) + "\n" for r in decisions), encoding="utf-8")
    manifest = {"schema": "kestrel.ii02.rcao-dev-decision-manifest.v1",
                "status": "ALL_DEV_PREDICTIONS_COMMITTED_BEFORE_DEV_TARGET_SCORING",
                "decision_lock_sha256": sha(DECISION_LOCK), "training_receipt_sha256": sha(TRAINING_RECEIPT),
                "checkpoint_sha256": sha(CHECKPOINT), "base_candidate_manifest_sha256": sha(DEV_DIR / "PREDICTION-MANIFEST.json"),
                "candidate_count": len(decisions), "documents": len(input_rows),
                "thresholds": {"raw_predicate_probability": t_raw, "rcao_compatibility_score": t_rcao},
                "target_files_opened": False, "encoder_forwards": 0, "optimizer_updates_during_decision": 0,
                "counts": counts,
                "outputs": {p.name: {"sha256": sha(p), "bytes": p.stat().st_size} for p in OUT.glob("*.jsonl")}}
    manifest_path = OUT / "DECISION-MANIFEST.json"
    manifest_path.write_text(json.dumps(manifest, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(json.dumps(manifest, sort_keys=True))


if __name__ == "__main__":
    main()
