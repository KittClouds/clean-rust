#!/usr/bin/env python3
"""Recompute candidate tree identities for a frozen source tree, to test recorded constants.

The recorded tree identities (5040e206... for source-convergence, b7011582... for
source-convergence-common) have no documented recipe. This tests the plausible recipes and reports
which, if any, reproduces each recorded constant. It writes nothing except optional JSON output.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path


def tree_files(root: Path) -> list[str]:
    out = []
    for dirpath, dirnames, filenames in os.walk(root):
        dirnames[:] = [d for d in dirnames if d != "target"]
        for name in filenames:
            rel = os.path.relpath(os.path.join(dirpath, name), root).replace(os.sep, "/")
            out.append(rel)
    return sorted(out)


def recipes(root: Path, files: list[str]) -> dict[str, str]:
    file_hash = {f: hashlib.sha256((root / f).read_bytes()).hexdigest() for f in files}
    results = {}
    h = hashlib.sha256()
    for f in files:
        h.update(f.encode() + b"\0" + file_hash[f].encode() + b"\n")
    results["path_nul_hash_newline_sorted"] = h.hexdigest()
    h = hashlib.sha256()
    for f in files:
        h.update(file_hash[f].encode() + b"  " + f.encode() + b"\n")
    results["sha256sum_format_sorted"] = h.hexdigest()
    h = hashlib.sha256()
    for f in files:
        h.update((root / f).read_bytes())
    results["concatenated_bytes_sorted"] = h.hexdigest()
    h = hashlib.sha256()
    for f in files:
        h.update(f.encode() + (root / f).read_bytes())
    results["path_then_bytes_sorted"] = h.hexdigest()
    return results


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("root", type=Path)
    parser.add_argument("--recorded", action="append", default=[], help="recorded identity to test (64 hex)")
    parser.add_argument("--json-out", type=Path)
    args = parser.parse_args()
    files = tree_files(args.root)
    candidates = recipes(args.root, files)
    matches = {name: value for name, value in candidates.items() if value in args.recorded}
    report = {
        "root": str(args.root),
        "file_count": len(files),
        "candidates": candidates,
        "recorded": args.recorded,
        "matches": matches,
        "reproduced_any_recorded": bool(matches),
    }
    text = json.dumps(report, indent=2)
    print(text)
    if args.json_out:
        args.json_out.write_text(text, encoding="utf-8")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
