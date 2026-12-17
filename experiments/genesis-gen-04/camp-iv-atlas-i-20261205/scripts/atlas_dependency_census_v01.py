#!/usr/bin/env python3
"""Snapshot the two declared path crates and their workspace manifests."""
from pathlib import Path
import json
import sys

import atlas_source_manifest as tree
import prepare_atlas_bounded_controls_v3 as common

ROOT = common.ROOT.parents[2]
CRATES = (ROOT / "experiments/neon-standalone/crates/neon_lexical_substrate",
          ROOT / "phoenix-native/crates/phoenix-lexical-qps")
WORKSPACES = (ROOT / "experiments/neon-standalone/Cargo.toml", ROOT / "phoenix-native/Cargo.toml")
RECEIPT = common.RECEIPTS / "ATLAS-PATH-DEPENDENCY-CENSUS-V01.json"


def census():
    trees = []
    for root in CRATES:
        actual = tree.build_manifest(root)
        trees.append({"path": str(root), **{k: actual[k] for k in
                      ("identifier", "file_count", "total_bytes", "tree_digest_sha256")}})
    return {"schema": "genesis.atlas.path-dependency-census/v1", "trees": trees,
            "workspace_manifests": [{"path": str(p), "sha256": common.digest(p)} for p in WORKSPACES]}


if __name__ == "__main__":
    if len(sys.argv) != 2 or sys.argv[1] != "snapshot":
        raise SystemExit("usage: atlas_dependency_census_v01.py snapshot")
    common.write_new(RECEIPT, census())
    print(json.dumps({"path": str(RECEIPT), "sha256": common.digest(RECEIPT)}))
