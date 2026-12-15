#!/usr/bin/env python3
"""V3 with bounded retries for directory snapshots racing Cargo renames.

No missing file is assigned zero bytes. A failed complete walk is discarded;
the entire snapshot must succeed within the retry limit or supervision stops.
Disk snapshots remain sampled, not cumulative write measurements.
"""
from __future__ import annotations

import hashlib
import importlib.util
from pathlib import Path
import sys
import time

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("atlas_supervisor_preserved_v3", HERE / "atlas_supervisor_v3.py")
if spec is None or spec.loader is None:
    raise RuntimeError("cannot load V3 supervisor")
v3 = importlib.util.module_from_spec(spec)
spec.loader.exec_module(v3)
strict_walk = v3.strict_dir_bytes
MAX_ATTEMPTS = 8


def sampled_dir_bytes(root: Path) -> int:
    for attempt in range(MAX_ATTEMPTS):
        try:
            if not root.is_dir():
                raise FileNotFoundError(f"accounting root unavailable: {root}")
            return strict_walk(root)
        except FileNotFoundError:
            if attempt + 1 == MAX_ATTEMPTS:
                raise
            print(f"ATLAS snapshot retry {attempt + 1}/{MAX_ATTEMPTS}: {root}", file=sys.stderr)
            time.sleep(0.02)
    raise AssertionError("unreachable")


def sampled_roots_bytes(roots: list[Path]) -> int:
    return sum(sampled_dir_bytes(root) for root in roots)


def main() -> int:
    v3.strict_dir_bytes = sampled_dir_bytes
    v3.strict_roots_bytes = sampled_roots_bytes
    v3.SUPERVISOR_VERSION = "atlas-supervisor/v3.1"
    v3.SUPERVISOR_SHA256 = hashlib.sha256(Path(__file__).read_bytes()).hexdigest()
    return v3.main()


if __name__ == "__main__":
    raise SystemExit(main())
