#!/usr/bin/env python3
"""V3 ATLAS gate with a narrowly scoped Cargo bookkeeping exception.

Only the root .global-cache SQLite bookkeeping file may change. All other
cache entries retain the V3 metadata-inventory check. This is not a content
hash of the entire external cache; source and tool bindings remain separate.
"""
from __future__ import annotations

import importlib.util
import hashlib
import json
import os
from pathlib import Path
import stat
import sys

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("atlas_gate_v3", HERE / "atlas_bound_run_v3.py")
if spec is None or spec.loader is None:
    raise RuntimeError("cannot load preserved V3 gate")
v3 = importlib.util.module_from_spec(spec)
spec.loader.exec_module(v3)

POLICY = {"schema": "genesis.atlas.cargo-cache-metadata/v1",
          "mutable_root_file": ".global-cache", "max_bytes": 16 << 20}


def cache_inventory(root: Path) -> tuple[dict, dict]:
    if not root.is_dir():
        raise ValueError("Cargo cache root unavailable")
    entries, total = [], 0
    mutable = None

    def fail(exc):
        raise exc

    for directory, dirs, files in os.walk(root, followlinks=False, onerror=fail):
        base = Path(directory)
        for name in dirs + files:
            path = base / name
            info = path.lstat()
            if stat.S_ISLNK(info.st_mode) or getattr(info, "st_file_attributes", 0) & 0x400:
                raise ValueError(f"unsupported Cargo cache reparse point: {path}")
        for name in files:
            path = base / name
            info = path.lstat()
            if not stat.S_ISREG(info.st_mode):
                raise ValueError(f"non-regular Cargo cache entry: {path}")
            rel = path.relative_to(root).as_posix()
            if rel == POLICY["mutable_root_file"]:
                if info.st_size > POLICY["max_bytes"]:
                    raise ValueError("Cargo bookkeeping file exceeds its bound")
                mutable = {"size": info.st_size, "mtime_ns": info.st_mtime_ns}
                continue
            entries.append((rel, info.st_size, info.st_mtime_ns))
            total += info.st_size
    if mutable is None:
        raise ValueError("expected Cargo bookkeeping file is missing")
    entries.sort(key=lambda item: item[0].encode("utf-8"))
    payload = json.dumps(entries, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    return ({"file_count": len(entries), "bytes": total,
             "metadata_sha256": hashlib.sha256(payload).hexdigest()}, mutable)


def verify_cache(manifest: dict) -> dict:
    if manifest.get("cargo_cache_metadata_policy") != POLICY:
        raise v3.base.GateRefusal("Cargo metadata policy is missing or changed")
    try:
        inventory, _ = cache_inventory(Path(manifest["external_cache_root"]).resolve())
    except (OSError, ValueError) as exc:
        raise v3.base.GateRefusal(str(exc)) from exc
    if inventory != manifest["external_cache_snapshot"]:
        raise v3.base.GateRefusal("non-bookkeeping Cargo cache inventory changed")
    return inventory


def main(argv=None) -> int:
    v3.base.verify_external_cache = verify_cache
    args = sys.argv[1:] if argv is None else argv
    code = v3.main(args)
    if code:
        return code
    if "--dry-run" in args:
        return code
    # Reserve the full mutable-file cap in the aggregate disk qualification.
    path = Path(args[0]).resolve()
    manifest = json.loads(path.read_text(encoding="utf-8"))
    _, rows = v3.base.load_ledger(Path(manifest["ledger"]))
    completed = [r for r in rows if r.get("record_type") == "invocation"]
    if not completed:
        return 5
    high = completed[-1].get("disk_growth_high_water_bytes")
    if (not isinstance(high, int) or high + manifest["resource_offsets"]["disk_bytes"]
            + POLICY["max_bytes"] > v3.base.AUTHORIZED["disk_growth_limit"]):
        print("REFUSED: external bookkeeping reserve exceeds aggregate disk ceiling", file=sys.stderr)
        return 5
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
