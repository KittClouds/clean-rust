#!/usr/bin/env python3
"""ATLAS source-tree manifest (ATLAS-00 V03): a deterministic identity computed from file bytes.

This is a NEW identity for the ATLAS source. It is not proof that the historical constants were right or
wrong, and it does not reproduce them. The historical constants are preserved below as unresolved:
    5040e20630da6f49ec55dcba25497703703f5be71394ccf4ed522220484ccd8a  source-convergence (recorded)
    b7011582d05a47ee1dcddf48bb5ad035a391bad2c84acc2ea01450383039bb7e  source-convergence-common (recorded)
scripts/atlas_tree_identity.py tested the plausible recipes and none reproduced either constant.

Rules, identifier ATLAS-TREE-V1:
  1. Walk the tree recursively. Exclude every directory named exactly "target" (cargo build output) and
     do not descend into it. Excluded directories are counted and listed in the manifest.
  2. Keep regular files only. A symlink or junction is refused (exit 4) rather than followed.
  3. Path: POSIX-style, relative to the root, ASCII only. A non-ASCII name, or a path containing a tab or
     newline, is refused so the serialization stays unambiguous.
  4. Size: exact byte length. Digest: SHA-256 over the file's bytes, read in full.
  5. Serialization: the line "atlas-source-tree/v1\n", then one line per file, sorted by path bytes
     (ASCII byte order), each "PATH\tSIZE\tSHA256\n" with SIZE in decimal and SHA256 lowercase hex.
  6. Tree digest = SHA-256 of those serialized bytes.

Writes two receipts only: the source manifest and the predecessor comparison. It never writes into a source
tree. Usage: python scripts/atlas_source_manifest.py
"""
from __future__ import annotations

import hashlib
import json
import os
from pathlib import Path
import sys
from datetime import datetime, timezone

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
GEN = ROOT.parent
RECEIPTS = ROOT / "receipts"
IDENTIFIER = "ATLAS-TREE-V1"
EXCLUDED_DIR_NAME = "target"

ATLAS_SOURCE = GEN / "camp-iv-monolith-convergence-20261205" / "source-convergence"
PREDECESSORS = {
    "source-convergence-common": GEN / "camp-iv-monolith-convergence-20261205" / "source-convergence-common",
    "source-cv03-rescue-v01": GEN / "camp-iv-monolith-convergence-20261205" / "source-cv03-rescue-v01",
    "source-ct1-candidate": GEN / "camp-iv-monolith-cartographer-20261205" / "source-ct1-candidate",
}
HISTORICAL = {
    "source-convergence": {
        "recorded_identity": "5040e20630da6f49ec55dcba25497703703f5be71394ccf4ed522220484ccd8a",
        "status": "preserved; derivation unresolved; not reproduced by any tested recipe",
    },
    "source-convergence-common": {
        "recorded_identity": "b7011582d05a47ee1dcddf48bb5ad035a391bad2c84acc2ea01450383039bb7e",
        "status": "preserved; derivation unresolved; preflight records it as a byte-copy of source-ct1-candidate",
    },
}


class TreeRefusal(Exception):
    pass


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def build_manifest(root: Path) -> dict:
    if not root.is_dir():
        raise TreeRefusal(f"not a directory: {root}")
    entries: list[dict] = []
    excluded: list[str] = []
    for dirpath, dirnames, filenames in os.walk(root, followlinks=False):
        kept = []
        for name in dirnames:
            full = Path(dirpath) / name
            if full.is_symlink():
                raise TreeRefusal(f"symlink or junction refused: {full}")
            if name == EXCLUDED_DIR_NAME:
                excluded.append(full.relative_to(root).as_posix())
            else:
                kept.append(name)
        dirnames[:] = kept
        for name in filenames:
            full = Path(dirpath) / name
            if full.is_symlink():
                raise TreeRefusal(f"symlink refused: {full}")
            rel = full.relative_to(root).as_posix()
            if not rel.isascii():
                raise TreeRefusal(f"non-ASCII path refused: {rel!r}")
            if "\t" in rel or "\n" in rel:
                raise TreeRefusal(f"path with tab or newline refused: {rel!r}")
            entries.append({"path": rel, "size": full.stat().st_size, "sha256": sha256_file(full)})
    entries.sort(key=lambda e: e["path"].encode("utf-8"))
    serialized = "atlas-source-tree/v1\n" + "".join(
        f"{e['path']}\t{e['size']}\t{e['sha256']}\n" for e in entries)
    return {
        "identifier": IDENTIFIER,
        "root_label": root.name,
        "file_count": len(entries),
        "total_bytes": sum(e["size"] for e in entries),
        "excluded_target_directories": sorted(excluded),
        "tree_digest_sha256": hashlib.sha256(serialized.encode("utf-8")).hexdigest(),
        "entries": entries,
    }


def compare(a: dict, b: dict) -> dict:
    ea = {e["path"]: e["sha256"] for e in a["entries"]}
    eb = {e["path"]: e["sha256"] for e in b["entries"]}
    only_a = sorted(set(ea) - set(eb))
    only_b = sorted(set(eb) - set(ea))
    both = set(ea) & set(eb)
    changed = sorted(p for p in both if ea[p] != eb[p])
    same = sorted(p for p in both if ea[p] == eb[p])
    return {
        "identical_digest": a["tree_digest_sha256"] == b["tree_digest_sha256"],
        "files_same": len(same),
        "files_changed": len(changed),
        "changed_paths": changed,
        "only_in_first": only_a,
        "only_in_second": only_b,
    }


def main() -> int:
    stamp = datetime.now(timezone.utc).isoformat(timespec="seconds")
    try:
        atlas = build_manifest(ATLAS_SOURCE)
        preds = {name: build_manifest(path) for name, path in PREDECESSORS.items()}
    except TreeRefusal as refusal:
        print(f"REFUSED: {refusal}", file=sys.stderr)
        return 4

    RECEIPTS.mkdir(parents=True, exist_ok=True)
    cargo_checks = {}
    for name in ("Cargo.toml", "Cargo.lock"):
        target = ATLAS_SOURCE / name
        cargo_checks[name] = sha256_file(target) if target.exists() else None
    manifest_receipt = {
        "schema": "genesis.atlas.source-tree-manifest/v1",
        "stage": "ATLAS-00",
        "identifier": IDENTIFIER,
        "source_label": "camp-iv-monolith-convergence-20261205/source-convergence",
        "historical_identity": HISTORICAL["source-convergence"],
        "new_identity_is_not_proof_of_historical_constant": True,
        "cargo_manifest_sha256": cargo_checks,
        "manifest": atlas,
        "generated_utc": stamp,
    }
    (RECEIPTS / "ATLAS-SOURCE-TREE-MANIFEST-V01.json").write_text(
        json.dumps(manifest_receipt, indent=2), encoding="utf-8")

    comparison = {
        "schema": "genesis.atlas.source-tree-predecessor-compare/v1",
        "stage": "ATLAS-00",
        "atlas_source": {"label": "source-convergence", "tree_digest_sha256": atlas["tree_digest_sha256"],
                         "file_count": atlas["file_count"]},
        "predecessors": {},
        "generated_utc": stamp,
    }
    for name, manifest in preds.items():
        record = {"tree_digest_sha256": manifest["tree_digest_sha256"], "file_count": manifest["file_count"],
                  "compared_with_atlas_source": compare(atlas, manifest)}
        if name in HISTORICAL:
            record["historical_identity"] = HISTORICAL[name]
        comparison["predecessors"][name] = record
    if "source-convergence-common" in preds and "source-ct1-candidate" in preds:
        comparison["common_vs_ct1_candidate"] = compare(preds["source-convergence-common"], preds["source-ct1-candidate"])
    (RECEIPTS / "ATLAS-SOURCE-TREE-PREDECESSOR-COMPARE-V01.json").write_text(
        json.dumps(comparison, indent=2), encoding="utf-8")

    print(f"atlas source: {atlas['file_count']} files, {atlas['total_bytes']} bytes, "
          f"digest {atlas['tree_digest_sha256']}")
    print(f"excluded target directories: {atlas['excluded_target_directories']}")
    for name, manifest in preds.items():
        cmp = comparison["predecessors"][name]["compared_with_atlas_source"]
        print(f"{name}: {manifest['file_count']} files; vs atlas same={cmp['files_same']} "
              f"changed={cmp['files_changed']} only_atlas={len(cmp['only_in_first'])} "
              f"only_predecessor={len(cmp['only_in_second'])}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
