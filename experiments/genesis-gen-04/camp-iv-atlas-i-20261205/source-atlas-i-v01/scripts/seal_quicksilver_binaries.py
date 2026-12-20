#!/usr/bin/env python3
"""Rebuild and preserve exact release executables for Quicksilver's measured arms."""

from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path
import shutil
import subprocess


ARMS = {
    "Q0": "idx_p2",
    "Q1": "idx_p2_alchemist",
    "Q2": "idx_p2_quicksilver",
}
BINS = ("alchemist-query-bench", "qs-longprose-bench", "idx_anatomy")


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--manifest", type=Path, required=True)
    parser.add_argument("--target", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()

    manifest = args.manifest.resolve()
    target = args.target.resolve()
    output = args.output.resolve()
    output.mkdir(parents=True, exist_ok=True)
    cargo = shutil.which("cargo")
    if cargo is None:
        raise RuntimeError("cargo is unavailable")
    records = []

    for arm, feature in ARMS.items():
        for binary in BINS:
            build_features = feature
            if binary == "idx_anatomy":
                build_features += ",ig01m_instrument"
            subprocess.run(
                [
                    cargo,
                    "build",
                    "--manifest-path",
                    str(manifest),
                    "--release",
                    "--offline",
                    "--locked",
                    "--features",
                    build_features,
                    "--bin",
                    binary,
                ],
                cwd=manifest.parent,
                check=True,
            )
            built = target / "release" / f"{binary}.exe"
            if not built.is_file():
                raise FileNotFoundError(built)
            sealed = output / f"{arm}-{binary}.exe"
            if sealed.exists():
                raise FileExistsError(sealed)
            shutil.copyfile(built, sealed)
            records.append(
                {
                    "arm": arm,
                    "feature": build_features,
                    "binary": binary,
                    "path": str(sealed),
                    "bytes": sealed.stat().st_size,
                    "sha256": sha256_file(sealed),
                }
            )

    subprocess.run(
        [
            cargo,
            "build",
            "--manifest-path",
            str(manifest),
            "--release",
            "--offline",
            "--locked",
            "--features",
            ARMS["Q2"],
            "--bin",
            "gen-golden",
        ],
        cwd=manifest.parent,
        check=True,
    )
    golden = target / "release" / "gen-golden.exe"
    golden_copy = output / "Q2-gen-golden.exe"
    if golden_copy.exists():
        raise FileExistsError(golden_copy)
    shutil.copyfile(golden, golden_copy)
    records.append(
        {
            "arm": "Q2",
            "feature": ARMS["Q2"],
            "binary": "gen-golden",
            "path": str(golden_copy),
            "bytes": golden_copy.stat().st_size,
            "sha256": sha256_file(golden_copy),
            "responsibility": "7,120-check native golden verification",
        }
    )

    result = {
        "schema": "genesis.monolith.quicksilver-executable-manifest/v1",
        "classification": "developmental_exact_build_identity",
        "manifest_path": str(manifest),
        "target_path": str(target),
        "executables": records,
    }
    report = output / "QS-EXECUTABLE-MANIFEST-V01.json"
    if report.exists():
        raise FileExistsError(report)
    report.write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"manifest": str(report), "executable_count": len(records)}))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
