#!/usr/bin/env python3
"""Source delta inventory for the Casting successor workspace.

Compares every file of the isolated successor workspace (excluding build output)
against the 48-file parent source snapshot recorded at preflight, and against the
parent's own workspace when that path exists. Also reports the thirteen frozen
kernel modules against their original freeze hashes.

Usage:
  casting_source_delta_inventory.py <workspace-dir> <parent-snapshot.json> <out.json> [parent-workspace-dir]
"""

import hashlib
import json
import os
import sys
from pathlib import Path

EXCLUDED_DIRS = {"target", "tmp", ".git"}


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def walk(root: Path):
    found = {}
    for dirpath, dirnames, filenames in os.walk(root):
        dirnames[:] = [d for d in dirnames if d not in EXCLUDED_DIRS]
        for name in filenames:
            full = Path(dirpath) / name
            rel = full.relative_to(root).as_posix()
            found[rel] = full
    return found


def main() -> int:
    if len(sys.argv) not in (4, 5):
        print(__doc__, file=sys.stderr)
        return 1
    workspace = Path(sys.argv[1])
    snapshot = json.loads(Path(sys.argv[2]).read_text(encoding="utf-8"))
    out = Path(sys.argv[3])
    parent_ws = Path(sys.argv[4]) if len(sys.argv) == 5 else None

    snap_files = {f["path"]: f["sha256"] for f in snapshot["files"]}
    freeze = {r["path"]: r for r in snapshot["original_freeze_comparison"]}
    current = walk(workspace)

    modified, added, removed, unchanged = [], [], [], []
    current_hashes = {}
    for rel, full in sorted(current.items()):
        digest = sha256_file(full)
        current_hashes[rel] = digest
        if rel not in snap_files:
            added.append({"path": rel, "bytes": full.stat().st_size, "sha256": digest})
        elif snap_files[rel] != digest:
            modified.append({"path": rel, "bytes": full.stat().st_size,
                             "parent_sha256": snap_files[rel], "sha256": digest})
        else:
            unchanged.append(rel)
    for rel in sorted(snap_files):
        if rel not in current:
            removed.append({"path": rel, "parent_sha256": snap_files[rel]})

    frozen_rows = []
    for rel, row in sorted(freeze.items()):
        digest = current_hashes.get(rel)
        frozen_rows.append({
            "path": rel,
            "original_freeze_sha256": row["original_freeze_sha256"],
            "parent_candidate_sha256": row["parent_sha256"],
            "casting_workspace_sha256": digest,
            "matches_original_freeze": digest == row["original_freeze_sha256"],
            "matches_parent_candidate": digest == row["parent_sha256"],
        })

    parent_check = None
    if parent_ws is not None and parent_ws.is_dir():
        mismatches = []
        for rel, expected in sorted(snap_files.items()):
            candidate = parent_ws / rel
            if not candidate.is_file():
                mismatches.append({"path": rel, "problem": "missing"})
            elif sha256_file(candidate) != expected:
                mismatches.append({"path": rel, "problem": "differs"})
        parent_check = {"parent_workspace": str(parent_ws),
                        "files_checked": len(snap_files),
                        "mismatches": mismatches}

    receipt = {
        "schema": "genesis.foundry.casting.source-delta-inventory/v1",
        "attempt": "genesis-foundry-i-casting-20261205-v01",
        "parent_snapshot_schema": snapshot["schema"],
        "parent_source_release_manifest_sha256": snapshot["source_release_manifest_sha256"],
        "parent_snapshot_file_count": len(snap_files),
        "workspace_file_count": len(current),
        "counts": {
            "unchanged": len(unchanged),
            "modified": len(modified),
            "added": len(added),
            "removed": len(removed),
        },
        "modified": modified,
        "added": added,
        "removed": removed,
        "frozen_modules": frozen_rows,
        "frozen_modules_matching_original_freeze": sum(1 for r in frozen_rows if r["matches_original_freeze"]),
        "frozen_modules_matching_parent_candidate": sum(1 for r in frozen_rows if r["matches_parent_candidate"]),
        "parent_workspace_check": parent_check,
    }
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(receipt["counts"]), "frozen_orig_match=%d" % receipt["frozen_modules_matching_original_freeze"],
          "frozen_parent_match=%d" % receipt["frozen_modules_matching_parent_candidate"])
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
