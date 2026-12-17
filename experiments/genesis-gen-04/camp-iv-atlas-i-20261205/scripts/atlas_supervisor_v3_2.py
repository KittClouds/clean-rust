#!/usr/bin/env python3
"""V3 sampled retained-byte walks resilient to deleted build intermediates.

An entry that vanishes before stat is absent from that observation; count such
races explicitly. This is not an atomic peak or cumulative-write measurement.
The Job Object write counter and limits remain independent. Other errors fail
closed, and accounting roots themselves must remain available.
"""
from __future__ import annotations

import hashlib
import importlib.util
import os
from pathlib import Path
import stat
import sys

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("atlas_supervisor_v3_preserved", HERE / "atlas_supervisor_v3.py")
if spec is None or spec.loader is None:
    raise RuntimeError("cannot load V3 supervisor")
v3 = importlib.util.module_from_spec(spec)
spec.loader.exec_module(v3)


def sampled_dir_bytes(root: Path) -> int:
    pending = [root]
    total = vanished = 0
    while pending:
        directory = pending.pop()
        try:
            with os.scandir(directory) as entries:
                for entry in entries:
                    try:
                        info = entry.stat(follow_symlinks=False)
                    except FileNotFoundError:
                        vanished += 1
                        continue
                    if stat.S_ISLNK(info.st_mode) or getattr(info, "st_file_attributes", 0) & 0x400:
                        raise OSError(f"unaccounted reparse point: {entry.path}")
                    if stat.S_ISDIR(info.st_mode):
                        pending.append(Path(entry.path))
                    elif stat.S_ISREG(info.st_mode):
                        total += info.st_size
                    else:
                        raise OSError(f"unsupported accounting entry: {entry.path}")
        except FileNotFoundError:
            if directory == root:
                raise
            vanished += 1
    if vanished:
        print(f"ATLAS non-atomic snapshot: {vanished} vanished entries under {root}", file=sys.stderr)
    return total


def sampled_roots_bytes(roots: list[Path]) -> int:
    return sum(sampled_dir_bytes(root) for root in roots)


def main() -> int:
    v3.strict_dir_bytes = sampled_dir_bytes
    v3.strict_roots_bytes = sampled_roots_bytes
    v3.SUPERVISOR_VERSION = "atlas-supervisor/v3.2"
    v3.SUPERVISOR_SHA256 = hashlib.sha256(Path(__file__).read_bytes()).hexdigest()
    return v3.main()


if __name__ == "__main__":
    raise SystemExit(main())
