from __future__ import annotations

import hashlib
import json
import time
from collections import Counter
from pathlib import Path

import numpy as np
import torch
from torch import nn
from torch.nn import functional as F


ROOT = Path(__file__).resolve().parents[4]
II02 = ROOT / "experiments/kestrel-phase-ii-binding-traverse-v01/II02"
HEAVY = Path(r"D:\kestrel-heavy\kestrel-phase-ii-binding-traverse-v01\runs\II02\rcao_pilot\attempt-002")
PILOT_CONTRACT = II02 / "II02-RCAO-PILOT-CONTRACT-V04.json"
LABEL_CONTRACT = II02 / "II02-RCAO-TRAIN-LABELING-CONTRACT-V01.json"
LABEL_MANIFEST = II02 / "II02-RCAO-TRAIN-LABEL-MANIFEST-V01.json"
DECISION_LOCK = II02 / "II02-RCAO-DECISION-LOCK-V01.json"
DEVICE = torch.device("cpu")
UPDATES = 50
SEED = 101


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


def load_split(split: str):
    folder = HEAVY / split / "seed-101"
    arrays = np.load(folder / "candidate_labels.npz", allow_pickle=False)
    return (np.asarray(arrays["features"], dtype=np.float32),
            np.asarray(arrays["labels"], dtype=np.int8),
            np.asarray(arrays["eligible"], dtype=np.bool_),
            np.asarray(arrays["component_ids"], dtype=str),
            folder)


def class_component_weights(labels: np.ndarray, components: np.ndarray) -> np.ndarray:
    weights = np.zeros(labels.shape, dtype=np.float32)
    for cls in (0, 1):
        idx = np.flatnonzero(labels == cls)
        counts = Counter(components[idx].tolist())
        if not counts:
            continue
        per_component = 0.5 / len(counts)
        for i in idx:
            weights[i] = per_component / counts[components[i]]
    return weights


def choose_threshold(scores: np.ndarray, labels: np.ndarray) -> dict:
    candidates = sorted(set(float(v) for v in scores))
    if not candidates:
        raise RuntimeError("no eligible calibration candidates")
    candidates.append(float(np.nextafter(np.float32(max(candidates)), np.float32(np.inf))))
    best = None
    for threshold in candidates:
        pred = scores >= threshold
        tp = int(np.sum(pred & (labels == 1)))
        fp = int(np.sum(pred & (labels == 0)))
        fn = int(np.sum((~pred) & (labels == 1)))
        precision = tp / (tp + fp) if tp + fp else 0.0
        recall = tp / (tp + fn) if tp + fn else 0.0
        f1 = 2 * precision * recall / (precision + recall) if precision + recall else 0.0
        row = {"threshold": threshold, "tp": tp, "fp": fp, "fn": fn,
               "precision": precision, "recall": recall, "f1": f1}
        key = (f1, precision, threshold)
        if best is None or key > best[0]:
            best = (key, row)
    return best[1]


def main() -> None:
    for path in (PILOT_CONTRACT, LABEL_CONTRACT, LABEL_MANIFEST, DECISION_LOCK):
        if not path.is_file():
            raise FileNotFoundError(path)
    decision = json.loads(DECISION_LOCK.read_text(encoding="utf-8"))
    if decision["status"] != "FROZEN_BEFORE_RCAO_OPTIMIZER_UPDATES":
        raise RuntimeError("decision lock is not frozen")
    label_manifest = json.loads(LABEL_MANIFEST.read_text(encoding="utf-8"))
    if sha(LABEL_CONTRACT) != decision["train_label_contract_sha256"] or sha(LABEL_MANIFEST) != decision["train_label_manifest_sha256"]:
        raise RuntimeError("decision lock does not bind TRAIN labels")
    train_x, train_y_all, train_ok, train_components_all, train_folder = load_split("train_validation")
    cal_x, cal_y_all, cal_ok, _, cal_folder = load_split("train_calibration")
    if train_x.shape[1] != 351 or cal_x.shape[1] != 351:
        raise RuntimeError("candidate feature shape differs from frozen 351D contract")
    train_y = train_y_all[train_ok]
    train_components = train_components_all[train_ok]
    cal_y = cal_y_all[cal_ok]
    if set(np.unique(train_y)) != {0, 1} or set(np.unique(cal_y)) != {0, 1}:
        raise RuntimeError("pilot requires both classes in fit and calibration sets")
    if train_x.shape[0] != len(train_y_all) or cal_x.shape[0] != len(cal_y_all):
        raise RuntimeError("labeled feature row alignment mismatch")

    mean = train_x[train_ok].mean(axis=0, dtype=np.float64).astype(np.float32)
    std = train_x[train_ok].std(axis=0, dtype=np.float64).astype(np.float32)
    std[std < 1e-6] = 1.0
    train_z = np.nan_to_num((train_x[train_ok] - mean) / std, nan=0.0, posinf=0.0, neginf=0.0)
    cal_z = np.nan_to_num((cal_x[cal_ok] - mean) / std, nan=0.0, posinf=0.0, neginf=0.0)
    weights = class_component_weights(train_y, train_components)
    if not np.isfinite(train_z).all() or not np.isfinite(cal_z).all() or not np.isfinite(weights).all():
        raise RuntimeError("non-finite standardized features or sample weights")

    torch.manual_seed(SEED)
    torch.use_deterministic_algorithms(True)
    model = RCAO().to(DEVICE)
    optimizer = torch.optim.AdamW(model.parameters(), lr=0.001, weight_decay=0.0001)
    tx = torch.from_numpy(train_z).to(DEVICE)
    ty = torch.from_numpy(train_y.astype(np.float32)).to(DEVICE)
    tw = torch.from_numpy(weights).to(DEVICE)
    started = time.perf_counter()
    trace = []
    model.train()
    for step in range(1, UPDATES + 1):
        optimizer.zero_grad(set_to_none=True)
        logits = model(tx)
        loss = (F.binary_cross_entropy_with_logits(logits, ty, reduction="none") * tw).sum()
        if not torch.isfinite(loss):
            raise RuntimeError(f"non-finite loss at update {step}")
        loss.backward()
        optimizer.step()
        trace.append({"update": step, "weighted_bce": float(loss.detach().cpu())})
    model.eval()
    with torch.inference_mode():
        train_scores = torch.sigmoid(model(tx)).cpu().numpy()
        cal_scores = torch.sigmoid(model(torch.from_numpy(cal_z).to(DEVICE))).cpu().numpy()
    cal_raw = 1.0 / (1.0 + np.exp(-cal_x[cal_ok, 328].astype(np.float64)))
    raw_threshold = choose_threshold(cal_raw, cal_y)
    model_threshold = choose_threshold(cal_scores, cal_y)
    cal_raw_selected = cal_raw >= raw_threshold["threshold"]
    cal_model_selected = cal_scores >= model_threshold["threshold"]
    continuation = (model_threshold["f1"] > raw_threshold["f1"] and
                    model_threshold["recall"] >= raw_threshold["recall"])

    out = HEAVY / "models/seed-101-pilot-50"
    if out.exists():
        raise FileExistsError(f"refusing to overwrite trained pilot: {out}")
    out.mkdir(parents=True)
    checkpoint = out / "rcao.pt"
    torch.save({"state_dict": model.cpu().state_dict(), "feature_mean": mean, "feature_std": std,
                "architecture": "Linear(351,64)-GELU-Linear(64,1)", "seed": SEED,
                "optimizer_updates": UPDATES}, checkpoint)
    np.savez_compressed(out / "standardization.npz", mean=mean, std=std)
    (out / "TRAINING-TRACE.jsonl").write_text("".join(json.dumps(row, sort_keys=True) + "\n" for row in trace), encoding="utf-8")
    receipt = {"schema": "kestrel.ii02.rcao-training-receipt.v1", "status": "PILOT_COMPLETE",
               "pilot_contract_sha256": sha(PILOT_CONTRACT), "train_label_contract_sha256": sha(LABEL_CONTRACT),
               "train_label_manifest_sha256": sha(LABEL_MANIFEST), "decision_lock_sha256": sha(DECISION_LOCK),
               "train_label_receipt_sha256": sha(train_folder / "LABEL-RECEIPT.json"),
               "calibration_label_receipt_sha256": sha(cal_folder / "LABEL-RECEIPT.json"),
               "seed": SEED, "architecture": "Linear(351,64)-GELU-Linear(64,1)",
               "trainable_parameters": sum(p.numel() for p in model.parameters()),
               "optimizer": "AdamW", "learning_rate": 0.001, "weight_decay": 0.0001,
               "batch_size": 1024, "optimizer_updates": UPDATES, "encoder_forwards": 0,
               "fit_examples": int(len(train_y)), "fit_positive": int((train_y == 1).sum()),
               "fit_negative": int((train_y == 0).sum()), "calibration_examples": int(len(cal_y)),
               "calibration_positive": int((cal_y == 1).sum()), "calibration_negative": int((cal_y == 0).sum()),
               "train_balanced_weighted_bce_initial": trace[0]["weighted_bce"],
               "train_balanced_weighted_bce_final": trace[-1]["weighted_bce"],
               "raw_score_calibration": raw_threshold, "rcao_score_calibration": model_threshold,
               "calibration_recall_preserved": model_threshold["recall"] >= raw_threshold["recall"],
               "continuation_gate_satisfied": continuation,
               "continuation_gate_rule":"RCAO calibration candidate F1 > raw-score F1 and recall >= raw-score recall.",
               "elapsed_seconds": round(time.perf_counter() - started, 3),
               "artifact_hashes": {p.name: sha(p) for p in (checkpoint, out / "standardization.npz", out / "TRAINING-TRACE.jsonl")}}
    (out / "TRAINING-RECEIPT.json").write_text(json.dumps(receipt, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(json.dumps(receipt, sort_keys=True))


if __name__ == "__main__":
    main()
