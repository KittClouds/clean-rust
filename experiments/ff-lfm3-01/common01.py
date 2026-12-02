"""Shared utilities for FF-LFM3-01, reusing FF-LFM3-00's frozen model and extractor."""
import sys
import time
from pathlib import Path

import numpy as np
import torch
from torch import nn

HERE = Path(__file__).resolve().parent
FF00_DIR = HERE.parent / "ff-lfm3-00"
ARTIFACTS_DIR = HERE / "artifacts"

# Reuse FF-LFM3-00 common/extractor (sets HF_HOME/HF_MODULES_CACHE inside ff-lfm3-00/.hf_cache
# and disables Triton JIT so Lfm3ShortConv runs cleanly on PyTorch/CUDA nn.Conv1d).
if str(FF00_DIR) not in sys.path:
    sys.path.insert(0, str(FF00_DIR))

import common as ff00_common  # noqa: E402
from common import (  # noqa: E402
    canonical_json,
    classification_metrics,
    eval_linear_probe,
    fit_linear_probe,
    read_json,
    sha256_bytes,
    stable_seed,
    write_json,
)
from extractor import CHECKPOINT_NAMES, LFM3Extractor  # noqa: E402


def ensure_01_dirs():
    ARTIFACTS_DIR.mkdir(parents=True, exist_ok=True)
    ff00_common.ensure_dirs()


def unknown_precision_recall(y_true: np.ndarray, y_pred: np.ndarray, unk_id: int = 2) -> dict:
    y_true = np.asarray(y_true, dtype=np.int64)
    y_pred = np.asarray(y_pred, dtype=np.int64)
    tp = int(np.sum((y_true == unk_id) & (y_pred == unk_id)))
    fp = int(np.sum((y_true != unk_id) & (y_pred == unk_id)))
    fn = int(np.sum((y_true == unk_id) & (y_pred != unk_id)))
    prec = float(tp / (tp + fp)) if (tp + fp) > 0 else 0.0
    rec = float(tp / (tp + fn)) if (tp + fn) > 0 else 0.0
    f1 = float(2 * prec * rec / (prec + rec)) if (prec + rec) > 0 else 0.0
    # Also track false certainty: UNKNOWN misclassified as SUPPORTED or CONTRADICTED.
    unk_as_supp = int(np.sum((y_true == unk_id) & (y_pred == 0)))
    unk_as_cont = int(np.sum((y_true == unk_id) & (y_pred == 1)))
    return {
        "tp": tp,
        "fp": fp,
        "fn": fn,
        "precision": prec,
        "recall": rec,
        "f1": f1,
        "unknown_as_supported": unk_as_supp,
        "unknown_as_contradicted": unk_as_cont,
    }


def fit_mlp_probe(
    X_train: np.ndarray,
    y_train: np.ndarray,
    hidden: int = 64,
    steps: int = 800,
    lr: float = 1e-3,
    weight_decay: float = 1e-2,
    seed: int = 20261117,
):
    """Fit a small TRAIN-only z-scored 1-hidden-layer MLP classifier on CPU/GPU."""
    X_raw = np.asarray(X_train, dtype=np.float64)
    y = np.asarray(y_train, dtype=np.int64)
    n_samples, n_features = X_raw.shape
    n_classes = int(np.max(y)) + 1

    mean = X_raw.mean(axis=0)
    std = np.maximum(X_raw.std(axis=0), 1e-5)
    X_scaled = ((X_raw - mean) / std).astype(np.float32)

    device = "cuda" if torch.cuda.is_available() else "cpu"
    xx = torch.as_tensor(X_scaled, dtype=torch.float32, device=device)
    yy = torch.as_tensor(y, dtype=torch.long, device=device)

    torch.manual_seed(seed)
    net = nn.Sequential(
        nn.Linear(n_features, hidden),
        nn.GELU(),
        nn.Dropout(0.1),
        nn.Linear(hidden, n_classes),
    ).to(device)
    n_params = sum(p.numel() for p in net.parameters())
    opt = torch.optim.AdamW(net.parameters(), lr=lr, weight_decay=weight_decay)

    if device == "cuda":
        torch.cuda.synchronize()
    t0 = time.perf_counter()
    net.train()
    for _ in range(steps):
        opt.zero_grad(set_to_none=True)
        logits = net(xx)
        loss = nn.functional.cross_entropy(logits, yy)
        loss.backward()
        opt.step()
    if device == "cuda":
        torch.cuda.synchronize()
    elapsed = time.perf_counter() - t0

    net.eval()
    with torch.inference_mode():
        train_preds = net(xx).argmax(dim=1).cpu().numpy()

    return {
        "mean": mean,
        "std": std,
        "net": net.cpu(),
        "parameters": int(n_params),
        "steps": steps,
        "train_acc": float(np.mean(train_preds == y)),
        "fit_seconds": elapsed,
    }


def eval_mlp_probe(probe: dict, X: np.ndarray):
    X_raw = np.asarray(X, dtype=np.float64)
    X_scaled = ((X_raw - probe["mean"]) / probe["std"]).astype(np.float32)
    net = probe["net"]
    with torch.inference_mode():
        logits = net(torch.as_tensor(X_scaled, dtype=torch.float32)).numpy().astype(np.float64)
    shift = logits - logits.max(axis=1, keepdims=True)
    exps = np.exp(shift)
    probs = exps / exps.sum(axis=1, keepdims=True)
    preds = logits.argmax(axis=1)
    return preds, probs, logits
