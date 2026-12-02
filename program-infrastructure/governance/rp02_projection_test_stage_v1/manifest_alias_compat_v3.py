"""Validate immutable staged binaries while treating Cargo target as mutable cache."""
from __future__ import annotations

from copy import deepcopy
from pathlib import Path
from typing import Callable

EXPECTED_MAPPING = {
    "schema": "RP02_TARGET_DRIVE_ALIAS_V1",
    "logical_root": "G:\\",
    "physical_root": "D:\\",
    "target_logical": r"G:\codex-runs\rp02-projection-20261021-v1-target",
    "target_physical": r"D:\codex-runs\rp02-projection-20261021-v1-target",
    "mechanism": "SUBST",
}


def _plain_path(path: Path) -> None:
    absolute = path.absolute()
    current = Path(absolute.anchor)
    for part in absolute.parts[1:]:
        current /= part
        try:
            info = current.lstat()
        except FileNotFoundError:
            raise RuntimeError("TARGET_CACHE_PATH_MISSING") from None
        if current.is_symlink() or getattr(info, "st_file_attributes", 0) & 0x400:
            raise RuntimeError("TARGET_CACHE_REPARSE")
    if absolute.resolve(strict=True) != absolute or not absolute.is_file():
        raise RuntimeError("TARGET_CACHE_NOT_FILE")


def _plain_directory(path: Path) -> None:
    absolute = path.absolute()
    current = Path(absolute.anchor)
    for part in absolute.parts[1:]:
        current /= part
        info = current.lstat()
        if current.is_symlink() or getattr(info, "st_file_attributes", 0) & 0x400:
            raise RuntimeError("TARGET_CACHE_REPARSE")
    # A SUBST logical path resolves to its physical drive. The caller checks
    # the exact logical-to-physical pair; this guard checks for reparse points.
    if not absolute.is_dir():
        raise RuntimeError("TARGET_CACHE_NOT_DIRECTORY")


def validate_manifest(
    contract,
    manifest: dict,
    *,
    target_mapping: dict,
    bins_directory: Path,
    dependency_closure: dict,
    root_source_closure: dict,
    digest_file: Callable[[Path], dict],
    validator: Callable | None = None,
) -> tuple[dict[str, dict], dict]:
    """Adapt only G:/D: spelling; never reread a mutable target-cache binary.

    The frozen build manifest and Library receipts bind the original target identity.
    The immutable staged C: binary copy is rehashed by the frozen contract validator.
    """
    if target_mapping != EXPECTED_MAPPING:
        raise RuntimeError("TARGET_ALIAS_MAPPING_MISMATCH")
    logical_root = Path(target_mapping["logical_root"])
    physical_root = Path(target_mapping["physical_root"])
    logical_target = Path(target_mapping["target_logical"])
    physical_target = Path(target_mapping["target_physical"])
    for path in (logical_root, physical_root, logical_target, physical_target):
        _plain_directory(path)
    if (logical_root.resolve(strict=True) != physical_root.resolve(strict=True)
            or logical_target.resolve(strict=True) != physical_target.resolve(strict=True)
            or str(contract.TARGET_DIR) != str(logical_target)):
        raise RuntimeError("TARGET_ALIAS_RESOLUTION_MISMATCH")

    rows = manifest.get("binaries")
    if type(rows) is not list or len(rows) != 6:
        raise RuntimeError("TARGET_ALIAS_BINARY_INVENTORY")
    adapted = deepcopy(manifest)
    seen: set[str] = set()
    cache_paths: list[Path] = []
    for row, adapted_row in zip(rows, adapted["binaries"], strict=True):
        name = row.get("name") if type(row) is dict else None
        if type(name) is not str or name in seen:
            raise RuntimeError("TARGET_ALIAS_BINARY_ROLE")
        seen.add(name)
        source = row.get("source_target_identity")
        staged = {key: row.get(key) for key in ("bytes", "sha256")}
        expected_physical = physical_target / "debug" / (name + ".exe")
        expected_logical = logical_target / "debug" / (name + ".exe")
        if type(source) is not dict or set(source) != {"path", "bytes", "sha256"}:
            raise RuntimeError("TARGET_ALIAS_SOURCE_SCHEMA")
        source_path = Path(source["path"])
        if (source["path"] != str(expected_physical)
                or source_path.resolve(strict=True) != expected_physical.resolve(strict=True)
                or expected_logical.resolve(strict=True) != expected_physical.resolve(strict=True)
                or source.get("bytes") != staged.get("bytes")
                or source.get("sha256") != staged.get("sha256")):
            raise RuntimeError("TARGET_ALIAS_FROZEN_PROVENANCE")
        _plain_path(source_path)
        cache_paths.append(source_path)
        adapted_row["source_target_identity"]["path"] = str(expected_logical)

    validate = validator or contract.validate_manifest
    records = validate(
        adapted,
        bins_directory=bins_directory,
        dependency_closure=dependency_closure,
        root_source_closure=root_source_closure,
        digest_file=digest_file,
    )
    audit = {
        "schema": "RP02_SYNTHETIC_TARGET_ALIAS_REPLAY_V2",
        "logical_target": target_mapping["target_logical"],
        "physical_target": target_mapping["target_physical"],
        "binary_count": len(rows),
        "persisted_manifest_changed": False,
        "source_identity_taken_from_registered_build_manifest": True,
        "mutable_target_cache_binary_bytes_read": False,
        "staged_binary_bytes_and_hashes_verified_by_frozen_contract": True,
        "cache_path_count_checked_for_reparse": len(cache_paths),
        "target_cache_current_content_is_not_authority": True,
    }
    return records, audit
