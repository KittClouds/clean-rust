"""Common read-only predecessor paths, AE-02 bank paths, and hashing utilities."""

from __future__ import annotations

import hashlib
import json
import sys
from pathlib import Path
from typing import Any, Dict, List

AE02_ROOT = Path(__file__).resolve().parent.parent.parent
EXP_PARENT = AE02_ROOT.parent
AE01_ROOT = EXP_PARENT / "alpine-ettin-ae-01-summit-and-descent-v01"
AE02A_ROOT = EXP_PARENT / "alpine-ettin-ae-02a-reconciliation-v01"

AE01_BANK = Path(r"D:\Kinetic-Kammi\Research-Banks\AE-01")
AE02_BANK = Path(r"D:\Kinetic-Kammi\Research-Banks\AE-02")
AE02_OPEN_POP_DIR = AE02_BANK / "open_populations"
AE02_CKPT_DIR = AE02_BANK / "checkpoints"
AE02_CAPSULE_DIR = AE02_BANK / "capsules"


def ensure_ae01_python_on_path() -> None:
    p = str(AE01_ROOT / "python")
    if p not in sys.path:
        sys.path.insert(0, p)


def assert_no_sealed_confirm_read(path: str | Path) -> Path:
    """Enforce pre-freeze non-access to D:\\Kinetic-Kammi\\Research-Banks\\AE-02\\confirm_custody."""
    p = Path(path)
    norm = str(p).replace("\\", "/").lower()
    if "research-banks/ae-02/confirm_custody" in norm or "ae02_confirm" in norm:
        raise PermissionError(f"AE-02 CUSTODY BLOCK: confirmation path access forbidden pre-unlock: {path}")
    return p


def load_jsonl(path: Path) -> List[Dict[str, Any]]:
    assert_no_sealed_confirm_read(path)
    with open(path, "r", encoding="utf-8") as f:
        return [json.loads(line) for line in f if line.strip()]


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        while True:
            chunk = f.read(1 << 20)
            if not chunk:
                break
            h.update(chunk)
    return h.hexdigest()
