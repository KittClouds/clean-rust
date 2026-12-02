"""Strictly reconcile the frozen G: target contract with its SUBST D: alias."""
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
            break
        if current.is_symlink() or getattr(info, "st_file_attributes", 0) & 0x400:
            raise RuntimeError("TARGET_ALIAS_REPARSE")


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
    """Apply the frozen validator after proving this one exact drive-alias mapping.

    The persisted build manifest remains untouched and keeps its physical D: paths.
    Only a deep copy passed to the frozen validator receives the equivalent G: spelling.
    All source and staged byte counts and SHA-256 values are checked before delegation.
    """
    if target_mapping != EXPECTED_MAPPING:
        raise RuntimeError("TARGET_ALIAS_MAPPING_MISMATCH")

    logical_root = Path(target_mapping["logical_root"])
    physical_root = Path(target_mapping["physical_root"])
    logical_target = Path(target_mapping["target_logical"])
    physical_target = Path(target_mapping["target_physical"])
    for path in (logical_root, physical_root, logical_target, physical_target):
        _plain_path(path)
    if (logical_root.resolve(strict=True) != physical_root.resolve(strict=True)
            or logical_target.resolve(strict=True) != physical_target.resolve(strict=True)
            or str(contract.TARGET_DIR) != str(logical_target)):
        raise RuntimeError("TARGET_ALIAS_RESOLUTION_MISMATCH")

    rows = manifest.get("binaries")
    if type(rows) is not list or len(rows) != 6:
        raise RuntimeError("TARGET_ALIAS_BINARY_INVENTORY")
    adapted = deepcopy(manifest)
    adapted_rows = adapted.get("binaries")
    seen: set[str] = set()
    for row, adapted_row in zip(rows, adapted_rows, strict=True):
        name = row.get("name") if type(row) is dict else None
        if type(name) is not str or name in seen:
            raise RuntimeError("TARGET_ALIAS_BINARY_ROLE")
        seen.add(name)
        source = row.get("source_target_identity")
        staged = {key: row.get(key) for key in ("path", "bytes", "sha256")}
        expected_physical = physical_target / "debug" / (name + ".exe")
        expected_logical = logical_target / "debug" / (name + ".exe")
        if type(source) is not dict or set(source) != {"path", "bytes", "sha256"}:
            raise RuntimeError("TARGET_ALIAS_SOURCE_SCHEMA")
        source_path = Path(source["path"])
        for path in (source_path, expected_physical, expected_logical):
            _plain_path(path)
        if (source["path"] != str(expected_physical)
                or source_path.resolve(strict=True) != expected_physical.resolve(strict=True)
                or expected_logical.resolve(strict=True) != expected_physical.resolve(strict=True)):
            raise RuntimeError("TARGET_ALIAS_SOURCE_PATH")
        actual_source = digest_file(source_path)
        if (actual_source != source or source.get("bytes") != staged.get("bytes")
                or source.get("sha256") != staged.get("sha256")):
            raise RuntimeError("TARGET_ALIAS_SOURCE_CONTENT")
        adapted_row["source_target_identity"]["path"] = str(expected_logical)

    validate = validator or contract.validate_manifest
    validated = validate(
        adapted,
        bins_directory=bins_directory,
        dependency_closure=dependency_closure,
        root_source_closure=root_source_closure,
        digest_file=digest_file,
    )
    audit = {
        "schema": "RP02_SYNTHETIC_TARGET_ALIAS_REPLAY_V1",
        "logical_target": target_mapping["target_logical"],
        "physical_target": target_mapping["target_physical"],
        "binary_count": len(rows),
        "path_spelling_normalized_in_memory_only": True,
        "persisted_manifest_changed": False,
        "byte_counts_and_hashes_unchanged": True,
    }
    return validated, audit
