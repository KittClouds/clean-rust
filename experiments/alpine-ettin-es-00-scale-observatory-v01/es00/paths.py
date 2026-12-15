"""Read-only import paths to the admitted predecessor instruments. Nothing under these paths is modified."""
from __future__ import annotations

import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
EXP = ROOT.parent
AE03 = EXP / "alpine-ettin-ae-03-geometry-of-experience-v01"
AE04 = EXP / "alpine-ettin-ae-04-geometry-of-foresight-v01"
AE04R = EXP / "alpine-ettin-ae-04r-geometry-of-transfer-v01"
BANK = Path(r"D:\Kinetic-Kammi\Research-Banks\ETTIN-ES-00")
AE03_CKPT = Path(r"D:\Kinetic-Kammi\Research-Banks\AE-03\checkpoints")
MAN = ROOT / "manifests"
RAW = ROOT / "raw"

for p in (AE04R / "runs", AE04R, AE04 / "runs", AE04, AE03, ROOT):
    if str(p) not in sys.path:
        sys.path.insert(0, str(p))
