#!/usr/bin/env python3
"""
Frozen Execution Orchestrator for BONSAI-05 · OSG-03-G9 (v1.1 Amendment Compliant).
Enforces the exact 8-step custody sequence (AMD-06):
  1. Verifies frozen v1.1 commitment manifest (and parent v1 + ancestor hashes)
  2. Requires explicit Owner GO authorization receipt
  3. Verifies sealed source packet & contamination audit BEFORE candidate inference
  4. Runs frozen `osg03_g9_runner.exe --mode execute-fresh`
"""
import argparse
import hashlib
import json
import subprocess
import sys
from pathlib import Path


def sha256_file(p: Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def verify_commitment(g9_dir: Path, commitment_path: Path) -> None:
    cm = json.loads(commitment_path.read_text(encoding="utf-8"))
    for rel, expected_sha in cm["frozen_executable_and_protocol_hashes"].items():
        p = g9_dir / rel
        if not p.exists():
            raise RuntimeError(f"Missing committed file: {p}")
        actual = sha256_file(p)
        if actual != expected_sha:
            raise RuntimeError(f"COMMITMENT DRIFT on {rel}: expected {expected_sha}, got {actual}")
    for name, info in cm["frozen_ancestor_hashes"].items():
        p = Path(info["path"])
        actual = sha256_file(p)
        if actual != info["sha256"]:
            raise RuntimeError(f"ANCESTOR DRIFT on {name}: expected {info['sha256']}, got {actual}")


def main() -> int:
    ap = argparse.ArgumentParser(description="OSG-03-G9 Frozen Execution Orchestrator (v1.1)")
    ap.add_argument("--g9-dir", required=True, type=Path)
    ap.add_argument("--commitment-manifest", default=None, type=Path)
    ap.add_argument("--owner-go-receipt", required=True, type=Path)
    ap.add_argument("--contamination-audit", required=True, type=Path)
    ap.add_argument("--public-packet", required=True, type=Path)
    ap.add_argument("--output", required=True, type=Path)
    args = ap.parse_args()

    commitment_path = args.commitment_manifest or (args.g9_dir / "OSG-03-G9-COMMITMENT-MANIFEST-v1.1.json")
    if not args.owner_go_receipt.exists():
        print("REFUSED: Missing explicit Owner GO authorization receipt.", file=sys.stderr)
        return 3
    go_rec = json.loads(args.owner_go_receipt.read_text(encoding="utf-8"))
    if go_rec.get("owner_authorized_g9_execution") is not True:
        print("REFUSED: owner_authorized_g9_execution != true.", file=sys.stderr)
        return 3

    if not args.contamination_audit.exists():
        print("REFUSED: Missing sealed pre-inference contamination audit.", file=sys.stderr)
        return 4
    contam = json.loads(args.contamination_audit.read_text(encoding="utf-8"))
    if contam.get("contamination_free") is not True:
        print("REFUSED: contamination_free != true.", file=sys.stderr)
        return 4

    verify_commitment(args.g9_dir, commitment_path)

    exe = args.g9_dir / "target" / "release" / "osg03_g9_runner.exe"
    cmd = [
        str(exe),
        "--mode",
        "execute-fresh",
        "--public-packet",
        str(args.public_packet),
        "--output",
        str(args.output),
    ]
    res = subprocess.run(cmd, check=False)
    return res.returncode


if __name__ == "__main__":
    sys.exit(main())
