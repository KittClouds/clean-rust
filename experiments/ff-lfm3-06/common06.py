"""Shared helpers for FF-LFM3-06, reusing FF-LFM3-00..05 read-only."""
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
FF00_DIR = HERE.parent / "ff-lfm3-00"
FF01_DIR = HERE.parent / "ff-lfm3-01"
FF02_DIR = HERE.parent / "ff-lfm3-02"
FF03_DIR = HERE.parent / "ff-lfm3-03"
FF04_DIR = HERE.parent / "ff-lfm3-04"
FF05_DIR = HERE.parent / "ff-lfm3-05"
ARTIFACTS_DIR = HERE / "artifacts"

for p in (str(FF05_DIR), str(FF04_DIR), str(FF03_DIR), str(FF02_DIR), str(FF01_DIR), str(FF00_DIR)):
    if p not in sys.path:
        sys.path.append(p)

from common import (  # noqa: E402
    classification_metrics,
    eval_linear_probe,
    fit_linear_probe,
    read_json,
    stable_seed,
    write_json,
)
from common01 import unknown_precision_recall  # noqa: E402
from common03 import paired_family_bootstrap  # noqa: E402
from extractor import CHECKPOINT_NAMES, LFM3Extractor  # noqa: E402


def ensure_06_dirs():
    ARTIFACTS_DIR.mkdir(parents=True, exist_ok=True)
