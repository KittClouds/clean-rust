"""Shared workspace-local paths, deterministic hashing, I/O, and CPU FP64 LBFGS probe helpers."""
import hashlib
import json
import os
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
MODEL_DIR = HERE / "model"
ARTIFACTS_DIR = HERE / "artifacts"
HF_CACHE_DIR = HERE / ".hf_cache"

# Must be set before importing transformers or huggingface_hub so all cache and
# dynamic trust_remote_code modules remain inside the workspace sandbox.
os.environ["HF_HOME"] = str(HF_CACHE_DIR)
os.environ["HF_HUB_CACHE"] = str(HF_CACHE_DIR / "hub")
os.environ["HF_MODULES_CACHE"] = str(HF_CACHE_DIR / "modules")
os.environ["TRANSFORMERS_CACHE"] = str(HF_CACHE_DIR / "hub")

import numpy as np
import torch
import torch.nn.functional as F
import transformers.utils as _tf_utils
import transformers.utils.import_utils as _tf_import_utils

# Keep Lfm3ShortConv on native PyTorch/CUDA nn.Conv1d (_conv) without spawning tcc.exe.
_tf_import_utils._triton_available = False
_tf_utils.is_triton_available = lambda: False


def ensure_dirs():
    ARTIFACTS_DIR.mkdir(parents=True, exist_ok=True)
    (HF_CACHE_DIR / "hub").mkdir(parents=True, exist_ok=True)
    (HF_CACHE_DIR / "modules").mkdir(parents=True, exist_ok=True)


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with Path(path).open("rb") as f:
        while True:
            chunk = f.read(1024 * 1024)
            if not chunk:
                break
            h.update(chunk)
    return h.hexdigest()


def canonical_json(obj) -> str:
    return json.dumps(obj, sort_keys=True, ensure_ascii=True, separators=(",", ":"))


def stable_seed(*parts) -> int:
    digest = hashlib.sha256(canonical_json(list(parts)).encode("utf-8")).digest()
    return int.from_bytes(digest[:8], "big")


def read_json(path: Path):
    return json.loads(Path(path).read_text(encoding="utf-8"))


def write_json(path: Path, obj):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(obj, indent=2, sort_keys=True) + "\n", encoding="utf-8")


def read_jsonl(path: Path):
    rows = []
    with Path(path).open("r", encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if line:
                rows.append(json.loads(line))
    return rows


def write_jsonl(path: Path, rows):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", encoding="utf-8", newline="\n") as f:
        for row in rows:
            f.write(json.dumps(row, sort_keys=True) + "\n")


def fit_linear_probe(X_train: np.ndarray, y_train: np.ndarray, c_reg: float = 1.0, balanced: bool = False):
    """Fit a multinomial logistic probe on CPU float64 with TRAIN-only z-score scaling."""
    X_raw = np.asarray(X_train, dtype=np.float64)
    y = np.asarray(y_train, dtype=np.int64)
    classes = np.unique(y)
    assert len(classes) >= 2 and np.array_equal(classes, np.arange(len(classes))), f"Unexpected classes: {classes}"
    n_samples, n_features = X_raw.shape
    n_classes = len(classes)

    mean = X_raw.mean(axis=0)
    std = np.maximum(X_raw.std(axis=0), 1e-5)
    X_scaled = (X_raw - mean) / std

    xx = torch.as_tensor(X_scaled, dtype=torch.float64, device="cpu")
    yy = torch.as_tensor(y, dtype=torch.long, device="cpu")
    counts = np.bincount(y, minlength=n_classes)
    if balanced:
        cw = torch.as_tensor(n_samples / (n_classes * counts.astype(np.float64)), dtype=torch.float64)
    else:
        cw = torch.ones(n_classes, dtype=torch.float64)

    weight = torch.zeros((n_classes, n_features), dtype=torch.float64, requires_grad=True)
    bias = torch.zeros(n_classes, dtype=torch.float64, requires_grad=True)

    opt = torch.optim.LBFGS(
        [weight, bias],
        lr=1.0,
        max_iter=1000,
        max_eval=1250,
        tolerance_grad=1e-7,
        tolerance_change=1e-9,
        history_size=100,
        line_search_fn="strong_wolfe",
    )
    calls = [0]
    started = time.perf_counter()

    def closure():
        opt.zero_grad(set_to_none=True)
        logits = xx @ weight.t() + bias
        per_row = F.cross_entropy(logits, yy, reduction="none")
        sample_w = cw[yy]
        ce = (sample_w * per_row).sum() / sample_w.sum()
        loss = ce + 0.5 * weight.square().sum() / (c_reg * n_samples)
        loss.backward()
        calls[0] += 1
        return loss

    opt.step(closure)
    final_loss = float(closure().detach())
    elapsed = time.perf_counter() - started
    with torch.no_grad():
        logits = (xx @ weight.t() + bias).numpy()
        preds = logits.argmax(axis=1)
        train_acc = float(np.mean(preds == y))
    grad_l2 = float(torch.sqrt(weight.grad.square().sum() + bias.grad.square().sum()).detach())
    n_iter = int(opt.state[weight].get("n_iter", 0))

    return {
        "mean": mean,
        "std": std,
        "weight": weight.detach().numpy().copy(),
        "bias": bias.detach().numpy().copy(),
        "n_classes": n_classes,
        "n_features": n_features,
        "parameters": int(n_classes * n_features + n_classes),
        "c_reg": float(c_reg),
        "train_acc": train_acc,
        "final_loss": final_loss,
        "grad_l2": grad_l2,
        "lbfgs_iters": n_iter,
        "objective_calls": calls[0],
        "fit_seconds": elapsed,
    }


def eval_linear_probe(probe: dict, X: np.ndarray):
    """Evaluate a fitted probe; returns (preds, probs, logits)."""
    X_raw = np.asarray(X, dtype=np.float64)
    X_scaled = (X_raw - probe["mean"]) / probe["std"]
    logits = X_scaled @ probe["weight"].T + probe["bias"]
    logits_shift = logits - logits.max(axis=1, keepdims=True)
    exp_l = np.exp(logits_shift)
    probs = exp_l / exp_l.sum(axis=1, keepdims=True)
    preds = logits.argmax(axis=1)
    return preds, probs, logits


def classification_metrics(y_true: np.ndarray, y_pred: np.ndarray, n_classes: int):
    y_true = np.asarray(y_true, dtype=np.int64)
    y_pred = np.asarray(y_pred, dtype=np.int64)
    cm = np.zeros((n_classes, n_classes), dtype=np.int64)
    for t, p in zip(y_true, y_pred):
        cm[int(t), int(p)] += 1
    recalls = [
        float(cm[i, i] / cm[i].sum()) if cm[i].sum() > 0 else None
        for i in range(n_classes)
    ]
    valid_recalls = [r for r in recalls if r is not None]
    return {
        "n": int(len(y_true)),
        "accuracy": float(np.mean(y_true == y_pred)) if len(y_true) else 0.0,
        "balanced_accuracy": float(np.mean(valid_recalls)) if valid_recalls else 0.0,
        "per_class_recall": recalls,
        "confusion": cm.tolist(),
    }
