"""Copy only a002's locked Cargo registry inputs into its capped scratch volume."""

from __future__ import annotations

import hashlib
import json
import os
import pathlib
import shutil
import sys
import tomllib
from datetime import datetime, timezone


ATTEMPT = "genesis-camp-iv-ig01m-20261204-a002"
EXPECTED_CARGO_HOME = pathlib.Path(os.environ["USERPROFILE"]) / ".cargo"
LOCK_FILE = pathlib.Path(
    r"C:\code land\clean-rust\experiments\genesis-gen-04\camp-iv-ig01m-20261204-a002"
    r"\diagnostic-source\Cargo.lock"
)
SCRATCH_ROOT = pathlib.Path("I:/")
DESTINATION = SCRATCH_ROOT / "cargo-home"
OUTPUT_RECEIPT = pathlib.Path(r"J:\output\cargo-inputs-receipt.json")


def sha256_file(path: pathlib.Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as source:
        while chunk := source.read(1024 * 1024):
            digest.update(chunk)
    return digest.hexdigest()


def copy_tree(source: pathlib.Path, destination: pathlib.Path, files: list[dict]) -> None:
    for path in source.rglob("*"):
        if not path.is_file():
            continue
        relative = path.relative_to(source)
        target = destination / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(path, target)
        files.append({
            "relative_path": str(target.relative_to(DESTINATION)),
            "bytes": target.stat().st_size,
            "sha256": sha256_file(target),
        })


def main() -> int:
    if os.name != "nt":
        raise RuntimeError("a002 Cargo input staging is Windows-only")
    if not (SCRATCH_ROOT / "").is_dir() or not (pathlib.Path(r"J:\output")).is_dir():
        raise RuntimeError("verified a002 I:/J: volumes are not mounted")
    if DESTINATION.exists() or OUTPUT_RECEIPT.exists():
        raise RuntimeError("refusing to overwrite a002 Cargo inputs or receipt")
    if not LOCK_FILE.is_file():
        raise RuntimeError("a002 Cargo.lock is missing")

    lock_bytes = LOCK_FILE.read_bytes()
    lock_hash = hashlib.sha256(lock_bytes).hexdigest()
    lock = tomllib.loads(lock_bytes.decode("utf-8"))
    registry_packages = [
        package for package in lock["package"]
        if package.get("source", "").startswith("registry+")
    ]
    registry_root = EXPECTED_CARGO_HOME / "registry"
    source_roots = sorted((registry_root / "src").glob("*"))
    index_roots = sorted((registry_root / "index").glob("*"))
    cache_roots = sorted((registry_root / "cache").glob("*"))
    if not source_roots or not index_roots:
        raise RuntimeError("locked crates.io sources or offline index are unavailable")

    DESTINATION.mkdir(parents=True)
    copied: list[dict] = []
    for index_root in index_roots:
        copy_tree(index_root, DESTINATION / "registry" / "index" / index_root.name, copied)

    missing: list[str] = []
    selected: list[str] = []
    for package in registry_packages:
        package_dir = f"{package['name']}-{package['version']}"
        source = next(
            (root / package_dir for root in source_roots if (root / package_dir).is_dir()),
            None,
        )
        if source is None:
            missing.append(package_dir)
            continue
        root = source.parent
        copy_tree(source, DESTINATION / "registry" / "src" / root.name / package_dir, copied)
        selected.append(package_dir)
        archive_name = f"{package_dir}.crate"
        archive = next(
            (root / archive_name for root in cache_roots if (root / archive_name).is_file()),
            None,
        )
        if archive is not None:
            cache_root = archive.parent
            target = DESTINATION / "registry" / "cache" / cache_root.name / archive.name
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(archive, target)
            copied.append({
                "relative_path": str(target.relative_to(DESTINATION)),
                "bytes": target.stat().st_size,
                "sha256": sha256_file(target),
            })

    if not copied:
        raise RuntimeError("no locked Cargo inputs were staged")
    if hashlib.sha256(LOCK_FILE.read_bytes()).hexdigest() != lock_hash:
        raise RuntimeError("Cargo.lock changed while staging inputs")

    copied.sort(key=lambda row: row["relative_path"].casefold())
    receipt = {
        "schema": "genesis.ig01m.a002.cargo-inputs/v1",
        "attempt_id": ATTEMPT,
        "status": "staged",
        "staged_utc": datetime.now(timezone.utc).isoformat(),
        "cargo_home_source": str(EXPECTED_CARGO_HOME),
        "cargo_home_destination": str(DESTINATION),
        "cargo_lock_path": str(LOCK_FILE),
        "cargo_lock_sha256": lock_hash,
        "locked_registry_package_count": len(registry_packages),
        "cached_locked_registry_package_count": len(selected),
        "not_cached_package_names": missing,
        "registry_index_count": len(index_roots),
        "registry_cache_root_count": len(cache_roots),
        "copied_file_count": len(copied),
        "copied_bytes": sum(row["bytes"] for row in copied),
        "copied_file_manifest": copied,
        "credential_material_copied": False,
        "capped_volume": "I:",
        "offline_build_required": True,
    }
    OUTPUT_RECEIPT.parent.mkdir(parents=True, exist_ok=True)
    with OUTPUT_RECEIPT.open("x", encoding="utf-8", newline="\n") as output:
        json.dump(receipt, output, ensure_ascii=False, indent=2)
        output.write("\n")
        output.flush()
        os.fsync(output.fileno())
    print(json.dumps({key: value for key, value in receipt.items() if key != "copied_file_manifest"}, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
