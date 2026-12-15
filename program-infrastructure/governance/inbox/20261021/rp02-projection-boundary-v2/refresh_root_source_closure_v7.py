"""Create a versioned exact source closure after the runtime binder changed."""
from __future__ import annotations

import hashlib
import importlib.util
import io
import json
import os
from pathlib import Path
import zipfile

INBOX = Path(r"C:\code land\clean-rust\program-infrastructure\governance\inbox\20261021\rp02-projection-boundary-v2")
DISPATCH = Path(r"C:\code land\clean-rust\program-infrastructure\governance\rp02_projection_test_stage_v1\dispatch_guard_v17.py")
PRIOR_CLOSURE = INBOX / "RUST-V3-SOURCE-CLOSURE-v6.json"
PRIOR_SNAPSHOT = INBOX / "RUST-V3-SOURCE-SNAPSHOT-v6.zip"
CLOSURE = INBOX / "RUST-V3-SOURCE-CLOSURE-v7.json"
SNAPSHOT = INBOX / "RUST-V3-SOURCE-SNAPSHOT-v7.zip"
PROVENANCE = INBOX / "RUST-V3-SOURCE-CLOSURE-REFRESH-v1.json"


def canonical(value: object) -> bytes:
    return json.dumps(value, sort_keys=True, separators=(",", ":"),
                      ensure_ascii=False, allow_nan=False).encode("utf-8")


def no_reparse(path: Path) -> None:
    info = path.lstat()
    if path.is_symlink() or getattr(info, "st_file_attributes", 0) & 0x400:
        raise RuntimeError("SOURCE_REPARSE_POINT_REFUSED")


def file_id(path: Path) -> dict:
    original = path.absolute()
    no_reparse(original)
    resolved = original.resolve(strict=True)
    if resolved != original:
        raise RuntimeError("SOURCE_PATH_ALIAS")
    with resolved.open("rb") as stream:
        digest = hashlib.file_digest(stream, "sha256").hexdigest()
    return {"path": str(resolved), "bytes": resolved.stat().st_size,
            "sha256": "sha256:" + digest}


def source_tree(root: Path) -> list[dict]:
    no_reparse(root)
    root = root.resolve(strict=True)
    rows = []
    for current, directories, names in os.walk(root, followlinks=False):
        current_path = Path(current)
        kept = []
        for name in sorted(directories):
            if name in {".git", "target", "__pycache__"}:
                continue
            child = current_path / name
            no_reparse(child)
            kept.append(name)
        directories[:] = kept
        for name in sorted(names):
            child = current_path / name
            no_reparse(child)
            if not child.is_file():
                raise RuntimeError("SOURCE_MEMBER_TYPE")
            rows.append(file_id(child))
    return rows


def archive_snapshot(roots: list[dict]) -> bytes:
    output = io.BytesIO()
    with zipfile.ZipFile(output, "w", compression=zipfile.ZIP_DEFLATED) as archive:
        for index, record in enumerate(roots):
            root = Path(record["path"])
            for row in record["files"]:
                path = Path(row["path"])
                if file_id(path) != row:
                    raise RuntimeError("SOURCE_CHANGED_DURING_FREEZE")
                info = zipfile.ZipInfo(
                    f"root-{index}/" + path.relative_to(root).as_posix(),
                    (2026, 10, 21, 0, 0, 0))
                info.compress_type = zipfile.ZIP_DEFLATED
                info.external_attr = 0o100644 << 16
                archive.writestr(info, path.read_bytes())
    return output.getvalue()


def identity(path: Path, payload: bytes) -> dict:
    return {"path": str(path.resolve(strict=False)), "bytes": len(payload),
            "sha256": "sha256:" + hashlib.sha256(payload).hexdigest()}


def write_create_only(path: Path, payload: bytes) -> None:
    descriptor = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    with os.fdopen(descriptor, "wb") as stream:
        stream.write(payload)
        stream.flush()
        os.fsync(stream.fileno())


def main() -> None:
    for path in (CLOSURE, SNAPSHOT, PROVENANCE):
        if path.exists() or path.is_symlink():
            raise RuntimeError("CREATE_ONLY_SLOT_EXISTS")
    spec = importlib.util.spec_from_file_location("rp02_dispatch_v17_closure", DISPATCH)
    if spec is None or spec.loader is None:
        raise RuntimeError("DISPATCH_UNAVAILABLE")
    dispatch = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(dispatch)
    roots = [{"path": str(root.resolve(strict=True)), "files": source_tree(root)}
             for root in dispatch.SOURCE_ROOTS]
    closure_payload = canonical({"schema": "RP02_ROOT_SOURCE_CLOSURE_V2", "roots": roots})
    snapshot_payload = archive_snapshot(roots)
    closure_id = identity(CLOSURE, closure_payload)
    snapshot_id = identity(SNAPSHOT, snapshot_payload)

    prior = json.loads(PRIOR_CLOSURE.read_text(encoding="utf-8"))
    prior_roots = {row["path"].casefold(): row for row in prior["roots"]}
    added, removed = [], []
    for root in roots:
        previous = prior_roots[root["path"].casefold()]
        old = {row["path"].casefold(): row for row in previous["files"]}
        now = {row["path"].casefold(): row for row in root["files"]}
        added.extend(now[key] for key in sorted(now.keys() - old.keys()))
        removed.extend(old[key] for key in sorted(old.keys() - now.keys()))
    if len(roots) != len(prior["roots"]):
        raise RuntimeError("SOURCE_ROOT_SET_CHANGED")
    if removed:
        raise RuntimeError("SOURCE_REMOVAL_REQUIRES_SEPARATE_REVIEW")

    provenance_payload = canonical({
        "schema": "RP02_ROOT_SOURCE_CLOSURE_REFRESH_V1",
        "prior_closure": file_id(PRIOR_CLOSURE),
        "prior_snapshot": file_id(PRIOR_SNAPSHOT),
        "current_closure": closure_id,
        "current_snapshot": snapshot_id,
        "binary_build_source_closure": file_id(PRIOR_CLOSURE),
        "root_count": len(roots),
        "current_source_count": sum(len(row["files"]) for row in roots),
        "added_source_members": added,
        "removed_source_member_count": 0,
        "synthetic_only": True,
        "historical_access": False,
        "model_execution": False,
    })
    for record in roots:
        for row in record["files"]:
            if file_id(Path(row["path"])) != row:
                raise RuntimeError("SOURCE_CHANGED_BEFORE_PUBLICATION")
    for path, payload in ((CLOSURE, closure_payload), (SNAPSHOT, snapshot_payload),
                          (PROVENANCE, provenance_payload)):
        write_create_only(path, payload)
    print(json.dumps({"status": "SOURCE_CLOSURE_V7_CREATED",
                      "closure": closure_id, "snapshot": snapshot_id,
                      "provenance_sha256": "sha256:" + hashlib.sha256(provenance_payload).hexdigest(),
                      "roots": len(roots), "source_count": sum(len(row["files"]) for row in roots),
                      "added_members": len(added), "removed_members": len(removed),
                      "synthetic_only": True, "historical_access": False,
                      "model_execution": False}, sort_keys=True))


if __name__ == "__main__":
    main()
