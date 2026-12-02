"""Exact, reversible quarantine of this attempt's undeclared Windows cache.

Requires its own Chief Library execution grant. No delete, content parsing,
reparse traversal, research paths, or arbitrary path parameters.
"""
from __future__ import annotations
import json
import os
from pathlib import Path
import sys

SOURCE = Path(r"C:\rp02-cargo-home-20261020-v1\AppData")
DESTINATION = Path(r"C:\rp02-build-profile-quarantine-20261020-v1")
OUTPUT = Path(r"C:\rp02-profile-quarantine-evidence-20261020-v1")


def plain(path: Path) -> bool:
    return path.is_absolute() and not path.is_symlink() and not path.lstat().st_file_attributes & 0x400


def main() -> None:
    if len(sys.argv) != 1 or not plain(SOURCE) or not plain(SOURCE.parent) or DESTINATION.exists() or OUTPUT.exists():
        raise RuntimeError("QUARANTINE_SCOPE_REFUSED")
    # Exact absolute target checks before moving the directory. os.rename on
    # this same-volume directory does not enumerate or follow child junctions.
    if SOURCE.resolve(strict=True) != SOURCE or DESTINATION.parent.resolve(strict=True) != Path("C:/"):
        raise RuntimeError("QUARANTINE_PATH_REFUSED")
    before = SOURCE.stat()
    OUTPUT.mkdir(exist_ok=False)
    os.rename(SOURCE, DESTINATION)
    after = DESTINATION.stat()
    if (before.st_dev, before.st_ino) != (after.st_dev, after.st_ino) or SOURCE.exists():
        raise RuntimeError("QUARANTINE_IDENTITY_FAILURE")
    receipt = {"schema": "RP02_OWN_BUILD_CACHE_QUARANTINE_V1", "source": str(SOURCE),
               "destination": str(DESTINATION), "same_object_identity": True,
               "directory_move_no_child_traversal": True, "contents_read": False,
               "deleted": False, "historical_access": False, "synthetic_only": True}
    with (OUTPUT / "MOVE-RECEIPT.json").open("xb") as stream:
        stream.write(json.dumps(receipt, sort_keys=True, separators=(",", ":")).encode())
    print("OWN_BUILD_CACHE_QUARANTINED")


if __name__ == "__main__":
    main()
