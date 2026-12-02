"""Shared workspace helpers for FF-LFM3-02 (isolated from FF-LFM3-00 and FF-LFM3-01)."""
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
FF00_DIR = HERE.parent / "ff-lfm3-00"
FF01_DIR = HERE.parent / "ff-lfm3-01"
ARTIFACTS_DIR = HERE / "artifacts"

# Append ff-lfm3-01 and ff-lfm3-00 after HERE so ff-lfm3-02 modules resolve first,
# while reusing LFM3Extractor, model weights, and .hf_cache read-only.
for p in (str(FF01_DIR), str(FF00_DIR)):
    if p not in sys.path:
        sys.path.append(p)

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
from common01 import unknown_precision_recall  # noqa: E402
from extractor import CHECKPOINT_NAMES, LFM3Extractor  # noqa: E402


def ensure_02_dirs():
    ARTIFACTS_DIR.mkdir(parents=True, exist_ok=True)
