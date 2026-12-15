"""Shared helpers for FF-LFM3-08: Evidence-to-Applicability Composition."""
from pathlib import Path
import sys

HERE = Path(__file__).resolve().parent
FF00_DIR = HERE.parent / "ff-lfm3-00"
FF01_DIR = HERE.parent / "ff-lfm3-01"
FF02_DIR = HERE.parent / "ff-lfm3-02"
FF03_DIR = HERE.parent / "ff-lfm3-03"
FF04_DIR = HERE.parent / "ff-lfm3-04"
FF05_DIR = HERE.parent / "ff-lfm3-05"
FF06_DIR = HERE.parent / "ff-lfm3-06"
FF07_DIR = HERE.parent / "ff-lfm3-07"
ARTIFACTS_DIR = HERE / "artifacts"
D2_CKPT_PATH = FF07_DIR / "artifacts" / "ckpt_ArmD2_DirectRole_AuxSpan.pt"

for p in (
    str(FF07_DIR),
    str(FF06_DIR),
    str(FF05_DIR),
    str(FF04_DIR),
    str(FF03_DIR),
    str(FF02_DIR),
    str(FF01_DIR),
    str(FF00_DIR),
):
    if p not in sys.path:
        sys.path.append(p)

from arbiter07 import CoordArbiter  # noqa: E402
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
from common07 import (  # noqa: E402
    CanonicalTokCache,
    LFM3Extractor,
    contiguous_span_indices,
    extract_07_features,
    word_spans,
)

ACTION_LABELS = ("APPLICABLE", "BLOCKED", "UNKNOWN")
PREMISE_LABELS = ("SUPPORTED", "CONTRADICTED", "UNKNOWN")


def ensure_08_dirs():
    ARTIFACTS_DIR.mkdir(parents=True, exist_ok=True)
