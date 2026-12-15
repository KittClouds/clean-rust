"""Create-only builder for the exact synthetic Rust V3 resolve v2 package."""
from __future__ import annotations

import hashlib
import json
import os
from pathlib import Path
import zipfile

REPO = Path(r"C:\code land\clean-rust")
GOV = REPO / "program-infrastructure/governance"
INBOX = GOV / "inbox/20261021/rp02-projection-boundary-v2"
ENGINEERING_V1 = GOV / "rp02_projection_engineering_v1"
ENGINEERING_V2 = GOV / "rp02_projection_engineering_v2"
OPERATION_V1 = INBOX / "RUST-V3-RESOLVE-OPERATION-v2.json"
OPERATION_V2 = INBOX / "RUST-V3-RESOLVE-OPERATION-v3.json"
CLOSURE_V2 = INBOX / "RUST-V3-SOURCE-CLOSURE-v2.json"
SNAPSHOT_V2 = INBOX / "RUST-V3-SOURCE-SNAPSHOT-v2.zip"
SOURCE_ROOTS = (
    REPO / "program-infrastructure/kammi-ledger-rs/engineering/rp02-projection-v3",
    ENGINEERING_V1,
    GOV / "rp02_projection_audit_control_v1",
    GOV / "rp02_projection_boundary_v2",
    GOV / "rp02_projection_completion_v1",
    ENGINEERING_V2,
)


def _canonical(value: object) -> bytes:
    return json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(",", ":"),
                      allow_nan=False).encode("utf-8")


def _no_reparse(path: Path) -> None:
    absolute = path.absolute()
    current = Path(absolute.anchor)
    for component in absolute.parts[1:]:
        current /= component
        try:
            info = current.lstat()
        except FileNotFoundError:
            break
        if current.is_symlink() or getattr(info, "st_file_attributes", 0) & 0x400:
            raise RuntimeError("SOURCE_REPARSE_POINT")


def _file_id(path: Path) -> dict:
    _no_reparse(path)
    absolute = path.absolute()
    resolved = absolute.resolve(strict=True)
    if resolved != absolute or not resolved.is_file():
        raise RuntimeError("SOURCE_FILE_IDENTITY")
    with resolved.open("rb") as stream:
        digest = hashlib.file_digest(stream, "sha256").hexdigest()
    return {"path": str(resolved), "bytes": resolved.stat().st_size,
            "sha256": "sha256:" + digest}


def _root_members(root: Path) -> list[Path]:
    _no_reparse(root)
    resolved_root = root.resolve(strict=True)
    if resolved_root != root.absolute() or not resolved_root.is_dir():
        raise RuntimeError("SOURCE_ROOT_IDENTITY")
    members: list[Path] = []
    for current, directories, names in os.walk(resolved_root, followlinks=False):
        current_path = Path(current)
        kept: list[str] = []
        for name in sorted(directories):
            if name in {".git", "target", "__pycache__"}:
                continue
            child = current_path / name
            _no_reparse(child)
            kept.append(name)
        directories[:] = kept
        for name in sorted(names):
            child = current_path / name
            _no_reparse(child)
            if not child.is_file() or child.is_symlink():
                raise RuntimeError("SOURCE_MEMBER_TYPE")
            members.append(child.resolve(strict=True))
    return sorted(members, key=lambda path: path.relative_to(resolved_root).as_posix().casefold())


def _archive_bytes(closure: dict) -> bytes:
    import io

    output = io.BytesIO()
    with zipfile.ZipFile(output, mode="w", compression=zipfile.ZIP_DEFLATED,
                         compresslevel=9) as archive:
        for index, root_record in enumerate(closure["roots"]):
            root = Path(root_record["path"])
            for row in root_record["files"]:
                path = Path(row["path"])
                raw = path.read_bytes()
                if len(raw) != row["bytes"] or "sha256:" + hashlib.sha256(raw).hexdigest() != row["sha256"]:
                    raise RuntimeError("SOURCE_CHANGED_DURING_SNAPSHOT")
                name = f"root-{index}/" + path.relative_to(root).as_posix()
                info = zipfile.ZipInfo(name, date_time=(1980, 1, 1, 0, 0, 0))
                info.compress_type = zipfile.ZIP_DEFLATED
                info.create_system = 3
                info.external_attr = 0o100644 << 16
                archive.writestr(info, raw, compress_type=zipfile.ZIP_DEFLATED, compresslevel=9)
    return output.getvalue()


def main() -> None:
    for output in (OPERATION_V2, CLOSURE_V2, SNAPSHOT_V2):
        if output.exists():
            raise RuntimeError("VERSIONED_OUTPUT_ALREADY_EXISTS")
    if not OPERATION_V1.is_file():
        raise RuntimeError("FROZEN_V1_OPERATION_MISSING")

    roots = []
    for root in SOURCE_ROOTS:
        files = [_file_id(path) for path in _root_members(root)]
        roots.append({"path": str(root.resolve(strict=True)), "files": files})
    closure = {"schema": "RP02_ROOT_SOURCE_CLOSURE_V2", "roots": roots}
    closure_raw = _canonical(closure)
    snapshot_raw = _archive_bytes(closure)

    # Reopen the archive and verify exact member inventory and bytes before
    # freezing the operation that names these two new identities.
    expected = {}
    for index, record in enumerate(roots):
        root = Path(record["path"])
        for row in record["files"]:
            expected[f"root-{index}/" + Path(row["path"]).relative_to(root).as_posix()] = row
    with zipfile.ZipFile(__import__("io").BytesIO(snapshot_raw), "r") as archive:
        if set(archive.namelist()) != set(expected) or len(archive.namelist()) != len(expected):
            raise RuntimeError("SOURCE_SNAPSHOT_INVENTORY")
        for name, row in expected.items():
            raw = archive.read(name)
            if len(raw) != row["bytes"] or "sha256:" + hashlib.sha256(raw).hexdigest() != row["sha256"]:
                raise RuntimeError("SOURCE_SNAPSHOT_CONTENT")

    # Exclusive create preserves any partial failure for diagnosis and refuses
    # to overwrite an existing frozen identity.
    with CLOSURE_V2.open("xb") as stream:
        stream.write(closure_raw)
    with SNAPSHOT_V2.open("xb") as stream:
        stream.write(snapshot_raw)

    operation = json.loads(OPERATION_V1.read_bytes())
    if (operation.get("stage_id") != "RP02_SYNTHETIC_RUST_V3_RESOLVE_V1"
            or operation.get("synthetic_only") is not True
            or operation.get("historical_access") is not False
            or operation.get("model_execution") is not False):
        raise RuntimeError("FROZEN_STAGE_SCOPE_MISMATCH")

    operation["attempt_id"] = "rp02.synthetic.rust-v3-resolve.v2"
    operation["request_prefix"] = "chief-rp02-rust-v3-resolve-20261021-v2"
    operation["registration_root"] = str(INBOX / "rust-v3-resolve-v2")
    operation["output_root"] = r"C:\rp02-v3-resolve-evidence-20261021-v2"
    operation["command"] = [
        operation["command"][0], *operation["command"][1:6],
        str(ENGINEERING_V2 / "stage_rust_v4.py"), "resolve",
        str(INBOX / "rust-v3-resolve-v2"),
    ]
    operation["scope"] = (
        "Exact offline synthetic Rust V3 resolve stage, new attempt v2. The sole "
        "execution-path change is a bounded 120-second timeout for the live full-source "
        "hash resolve call; all stage semantics, source content, command behavior and "
        "output inventory remain frozen. No historical data, model, network, deployment "
        "or role-isolation execution."
    )
    operation["operation_limits"]["source_closure"] = "sha256:" + hashlib.sha256(closure_raw).hexdigest()
    operation["operation_limits"]["target_dir"] = r"G:\codex-runs\rp02-projection-20261021-v2-target"

    old_closure = str(INBOX / "RUST-V3-SOURCE-CLOSURE-v1.json").casefold()
    old_snapshot = str(INBOX / "RUST-V3-SOURCE-SNAPSHOT-v1.zip").casefold()
    paths = [path for path in operation["source_files"]
             if path.casefold() not in {old_closure, old_snapshot}]
    paths.extend((str(CLOSURE_V2), str(SNAPSHOT_V2)))
    paths.extend(row["path"] for record in roots for row in record["files"])
    if len(paths) != len({path.casefold() for path in paths}):
        raise RuntimeError("SOURCE_LIST_DUPLICATE")
    operation["source_files"] = paths

    operation_raw = _canonical(operation)
    with OPERATION_V2.open("xb") as stream:
        stream.write(operation_raw)
    print(json.dumps({
        "status": "PREPARED_CREATE_ONLY",
        "operation": {"path": str(OPERATION_V2), "bytes": len(operation_raw),
                      "sha256": "sha256:" + hashlib.sha256(operation_raw).hexdigest()},
        "closure": {"path": str(CLOSURE_V2), "bytes": len(closure_raw),
                    "sha256": "sha256:" + hashlib.sha256(closure_raw).hexdigest(),
                    "roots": len(roots), "members": sum(len(row["files"]) for row in roots)},
        "snapshot": {"path": str(SNAPSHOT_V2), "bytes": len(snapshot_raw),
                     "sha256": "sha256:" + hashlib.sha256(snapshot_raw).hexdigest()},
        "source_count": len(paths),
    }, sort_keys=True))


if __name__ == "__main__":
    main()
