"""Sealed terminal split generator (`DEFECT-03` part 1) — hard-guarded against unauthorized execution."""
from __future__ import annotations

import argparse
import hashlib
import json
import pathlib
import sys
from typing import Any

from .world_spec import (
    DEV_ONLY_PARTITIONS,
    TRAIN_SPEC_PROFILE,
    TerminalExecutionNotAuthorizedError,
    WorldInstance,
    apply_p2a_surface_transform,
    apply_p2b_presentation_shift,
    generate_authorized_split,
    generate_terminal_partition,
    generate_twin_a_pairs,
    generate_twin_b_pairs,
    twin_b_regime_counts,
    world_from_dict,
    world_to_dict,
)

TERMINAL_QUOTAS = {
    "P1_PARAM": 256,
    "P2a_PURE_REPR": 256,
    "P2b_PRES_SHIFT": 256,
    "P3a_COMP": 256,
    "P3b_MECH_NOVELTY": 128,
    "P4_SHIFT": 128,
    "TWIN_A_TERMINAL": 256,
    "TWIN_B_TERMINAL": 512,
}


def write_worlds_jsonl(path: pathlib.Path, worlds: list[WorldInstance]) -> str:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", encoding="utf-8") as f:
        for w in worlds:
            f.write(json.dumps(world_to_dict(w), sort_keys=True) + "\n")
    return hashlib.sha256(path.read_bytes()).hexdigest()


def write_pairs_jsonl(path: pathlib.Path, pairs: list[tuple[WorldInstance, WorldInstance]]) -> str:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", encoding="utf-8") as f:
        for w0, w1 in pairs:
            f.write(json.dumps({"w0": world_to_dict(w0), "w1": world_to_dict(w1)}, sort_keys=True) + "\n")
    return hashlib.sha256(path.read_bytes()).hexdigest()


def load_worlds_jsonl(path: pathlib.Path) -> list[WorldInstance]:
    return [world_from_dict(json.loads(line)) for line in path.read_text(encoding="utf-8").splitlines() if line.strip()]


def load_pairs_jsonl(path: pathlib.Path) -> list[tuple[WorldInstance, WorldInstance]]:
    out: list[tuple[WorldInstance, WorldInstance]] = []
    for line in path.read_text(encoding="utf-8").splitlines():
        if not line.strip():
            continue
        obj = json.loads(line)
        out.append((world_from_dict(obj["w0"]), world_from_dict(obj["w1"])))
    return out


def generate_dev_dryrun_splits(out_dir: pathlib.Path) -> dict[str, Any]:
    """Generate DEV-only dry-run fixture directory strictly using `DEV`/`DEV_TWIN_*` seeds."""
    out_dir.mkdir(parents=True, exist_ok=True)
    dev_worlds = generate_authorized_split("DEV", 256)
    dev_p2a = [apply_p2a_surface_transform(w, w.spec_profile) for w in dev_worlds]
    dev_p2b = [apply_p2b_presentation_shift(w, w.spec_profile) for w in dev_worlds]
    dev_twin_a = generate_twin_a_pairs("DEV_TWIN_A", 256)
    dev_twin_b = generate_twin_b_pairs("DEV_TWIN_B", 256)

    manifest = {
        "mode": "DEV_DRY_RUN_ONLY",
        "terminal_splits_generated": False,
        "files": {
            "DEV.jsonl": write_worlds_jsonl(out_dir / "DEV.jsonl", dev_worlds),
            "DEV_P2a.jsonl": write_worlds_jsonl(out_dir / "DEV_P2a.jsonl", dev_p2a),
            "DEV_P2b.jsonl": write_worlds_jsonl(out_dir / "DEV_P2b.jsonl", dev_p2b),
            "DEV_TWIN_A.jsonl": write_pairs_jsonl(out_dir / "DEV_TWIN_A.jsonl", dev_twin_a),
            "DEV_TWIN_B.jsonl": write_pairs_jsonl(out_dir / "DEV_TWIN_B.jsonl", dev_twin_b),
        },
        "twin_b_regime_counts": twin_b_regime_counts(dev_twin_b),
    }
    (out_dir / "DRYRUN-CUSTODY-MANIFEST.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    return manifest


def generate_all_terminal_splits(
    out_dir: pathlib.Path,
    confirm_owner_terminal_go: bool,
    owner_go_receipt: str,
) -> dict[str, Any]:
    """Generate all 8 sealed terminal partitions ONLY when explicitly authorized by Owner GO."""
    if not confirm_owner_terminal_go or not owner_go_receipt.strip():
        raise TerminalExecutionNotAuthorizedError(
            "TERMINAL_EXECUTION_NOT_AUTHORIZED: --confirm-owner-terminal-go and non-empty --owner-go-receipt required."
        )

    train_cids = {w.source_cluster_id for w in generate_authorized_split("TRAIN", 1024)}
    dev_cids = {w.source_cluster_id for w in generate_authorized_split("DEV", 256)}
    seen_non_terminal = train_cids | dev_cids

    p1 = generate_terminal_partition("P1_PARAM", TERMINAL_QUOTAS["P1_PARAM"], confirm_owner_terminal_go=True)
    p2a = generate_terminal_partition("P2a_PURE_REPR", TERMINAL_QUOTAS["P2a_PURE_REPR"], confirm_owner_terminal_go=True, parent_worlds=p1)
    p2b = generate_terminal_partition("P2b_PRES_SHIFT", TERMINAL_QUOTAS["P2b_PRES_SHIFT"], confirm_owner_terminal_go=True, parent_worlds=p1)
    p3a = generate_terminal_partition("P3a_COMP", TERMINAL_QUOTAS["P3a_COMP"], confirm_owner_terminal_go=True)
    p3b = generate_terminal_partition("P3b_MECH_NOVELTY", TERMINAL_QUOTAS["P3b_MECH_NOVELTY"], confirm_owner_terminal_go=True)
    p4 = generate_terminal_partition("P4_SHIFT", TERMINAL_QUOTAS["P4_SHIFT"], confirm_owner_terminal_go=True)
    twin_a = generate_twin_a_pairs("TWIN_A_TERMINAL", TERMINAL_QUOTAS["TWIN_A_TERMINAL"], confirm_owner_terminal_go=True)
    twin_b = generate_twin_b_pairs("TWIN_B_TERMINAL", TERMINAL_QUOTAS["TWIN_B_TERMINAL"], confirm_owner_terminal_go=True)

    for name, worlds in (("P1_PARAM", p1), ("P3a_COMP", p3a), ("P3b_MECH_NOVELTY", p3b), ("P4_SHIFT", p4)):
        cids = {w.source_cluster_id for w in worlds}
        assert cids.isdisjoint(seen_non_terminal), f"Cluster overlap detected in {name}!"

    out_dir.mkdir(parents=True, exist_ok=True)
    files = {
        "P1_PARAM.jsonl": write_worlds_jsonl(out_dir / "P1_PARAM.jsonl", p1),
        "P2a_PURE_REPR.jsonl": write_worlds_jsonl(out_dir / "P2a_PURE_REPR.jsonl", p2a),
        "P2b_PRES_SHIFT.jsonl": write_worlds_jsonl(out_dir / "P2b_PRES_SHIFT.jsonl", p2b),
        "P3a_COMP.jsonl": write_worlds_jsonl(out_dir / "P3a_COMP.jsonl", p3a),
        "P3b_MECH_NOVELTY.jsonl": write_worlds_jsonl(out_dir / "P3b_MECH_NOVELTY.jsonl", p3b),
        "P4_SHIFT.jsonl": write_worlds_jsonl(out_dir / "P4_SHIFT.jsonl", p4),
        "TWIN_A_TERMINAL.jsonl": write_pairs_jsonl(out_dir / "TWIN_A_TERMINAL.jsonl", twin_a),
        "TWIN_B_TERMINAL.jsonl": write_pairs_jsonl(out_dir / "TWIN_B_TERMINAL.jsonl", twin_b),
    }
    manifest = {
        "schema": "bank06.terminal_splits_custody.v1.3",
        "owner_go_receipt": owner_go_receipt,
        "terminal_splits_generated": True,
        "quotas": TERMINAL_QUOTAS,
        "twin_b_regime_counts": twin_b_regime_counts(twin_b),
        "files_sha256": files,
    }
    (out_dir / "TERMINAL-SPLITS-CUSTODY-MANIFEST.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    return manifest


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="BANK-06 v1.3 Sealed Terminal Split Generator")
    parser.add_argument("--confirm-owner-terminal-go", action="store_true", help="Explicit Owner GO authorization flag")
    parser.add_argument("--owner-go-receipt", default="", help="Owner GO commitment receipt string")
    parser.add_argument("--out-dir", type=pathlib.Path, default=None, help="Terminal split output directory")
    parser.add_argument("--dev-dry-run-dir", type=pathlib.Path, default=None, help="Safe DEV-only dry-run fixture directory")
    args = parser.parse_args(argv)

    if args.dev_dry_run_dir is not None and not args.confirm_owner_terminal_go:
        manifest = generate_dev_dryrun_splits(args.dev_dry_run_dir)
        print("DEV_DRYRUN_SPLITS_GENERATED:", json.dumps(manifest["twin_b_regime_counts"]))
        return 0

    if not args.confirm_owner_terminal_go or not args.owner_go_receipt.strip() or args.out_dir is None:
        print(
            "TERMINAL_EXECUTION_NOT_AUTHORIZED: --confirm-owner-terminal-go, non-empty --owner-go-receipt, and --out-dir are required.",
            file=sys.stderr,
        )
        return 2

    manifest = generate_all_terminal_splits(args.out_dir, True, args.owner_go_receipt)
    print("TERMINAL_SPLITS_GENERATED:", json.dumps(manifest["quotas"]))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
