"""Shared immutable paths, hashing utilities, and custody guards for AE-02A."""

from __future__ import annotations

import hashlib
import json
import sys
from pathlib import Path
from typing import Any, Dict, List

AE02A_ROOT = Path(__file__).resolve().parent.parent.parent
AE01_ROOT = AE02A_ROOT.parent / "alpine-ettin-ae-01-summit-and-descent-v01"
AE01_BANK = Path(r"D:\Kinetic-Kammi\Research-Banks\AE-01")
AE02_BANK = Path(r"D:\Kinetic-Kammi\Research-Banks\AE-02")

AE01_EXPOSED_CONFIRM_PATH = AE01_BANK / "populations" / "confirm_custody" / "ae_confirm.jsonl"
AE01_EXPOSED_CONFIRM_EXPECTED_SHA256 = "8df5dc8bdc28f6c74e8c1904d4ace5401251fc57b01768e423a8731ac1a39e70"


def ensure_ae01_python_on_path() -> None:
    """Attach read-only AE-01 Python source directory for frozen-checkpoint loading."""
    p = str(AE01_ROOT / "python")
    if p not in sys.path:
        sys.path.insert(0, p)


def sha256_file(path: Path) -> str:
    """Compute hex SHA-256 digest of a file without modifying timestamps or contents."""
    h = hashlib.sha256()
    with open(path, "rb") as f:
        while True:
            chunk = f.read(1 << 20)
            if not chunk:
                break
            h.update(chunk)
    return h.hexdigest()


def load_jsonl(path: Path) -> List[Dict[str, Any]]:
    """Load JSONL dataset strictly read-only."""
    if AE02_BANK in path.parents and "confirm_custody" in str(path).lower():
        raise PermissionError(f"CUSTODY BLOCK: AE-02 confirm_custody access denied in AE-02A ({path})")
    with open(path, "r", encoding="utf-8") as f:
        return [json.loads(line) for line in f if line.strip()]


def load_exposed_ae01_confirm() -> List[Dict[str, Any]]:
    """Load AE-01 ae_confirm.jsonl strictly as EXPOSED_REGRESSION_EVIDENCE and verify digest."""
    actual = sha256_file(AE01_EXPOSED_CONFIRM_PATH)
    if actual != AE01_EXPOSED_CONFIRM_EXPECTED_SHA256:
        raise RuntimeError(
            f"AE-01 immutability violation on ae_confirm.jsonl: expected {AE01_EXPOSED_CONFIRM_EXPECTED_SHA256}, got {actual}"
        )
    return load_jsonl(AE01_EXPOSED_CONFIRM_PATH)
