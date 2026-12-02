"""Create-only source freeze and exact operation for the resolve v3 attempt."""
from __future__ import annotations

import hashlib
import io
import json
import os
from pathlib import Path
import zipfile

REPO = Path(r"C:\code land\clean-rust")
GOV = REPO / "program-infrastructure/governance"
INBOX = GOV / "inbox/20261021/rp02-projection-boundary-v2"
ENGINEERING_V1 = GOV / "rp02_projection_engineering_v1"
ENGINEERING_V2 = GOV / "rp02_projection_engineering_v2"
ENGINEERING_V3 = GOV / "rp02_projection_engineering_v3"
OPERATION_V1 = INBOX / "RUST-V3-RESOLVE-OPERATION-v2.json"
OPERATION_V3 = INBOX / "RUST-V3-RESOLVE-OPERATION-v4.json"
CLOSURE_V3 = INBOX / "RUST-V3-SOURCE-CLOSURE-v3.json"
SNAPSHOT_V3 = INBOX / "RUST-V3-SOURCE-SNAPSHOT-v3.zip"
REGISTRATION_V3 = INBOX / "rust-v3-resolve-v3"
OUTPUT_V3 = Path(r"C:\rp02-v3-resolve-evidence-20261021-v3")
ROOTS = (
    REPO / "program-infrastructure/kammi-ledger-rs/engineering/rp02-projection-v3",
    ENGINEERING_V1,
    GOV / "rp02_projection_audit_control_v1",
    GOV / "rp02_projection_boundary_v2",
    GOV / "rp02_projection_completion_v1",
    ENGINEERING_V2,
    ENGINEERING_V3,
)


def canonical(value: object) -> bytes:
    return json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(",", ":"),
                      allow_nan=False).encode("utf-8")


def file_id(path: Path) -> dict:
    absolute = path.absolute()
    resolved = absolute.resolve(strict=True)
    if resolved != absolute or not resolved.is_file() or absolute.is_symlink():
        raise RuntimeError("SOURCE_FILE_IDENTITY")
    with resolved.open("rb") as stream:
        digest = hashlib.file_digest(stream, "sha256").hexdigest()
    return {"path": str(resolved), "bytes": resolved.stat().st_size,
            "sha256": "sha256:" + digest}


def members(root: Path) -> list[Path]:
    root = root.resolve(strict=True)
    result = []
    for current, directories, names in os.walk(root, followlinks=False):
        current_path = Path(current)
        directories[:] = [name for name in sorted(directories)
                          if name not in {".git", "target", "__pycache__"}]
        for name in sorted(names):
            path = current_path / name
            if path.is_symlink() or not path.is_file():
                raise RuntimeError("SOURCE_MEMBER_TYPE")
            result.append(path.resolve(strict=True))
    return sorted(result, key=lambda path: path.relative_to(root).as_posix().casefold())


def main() -> None:
    for path in (OPERATION_V3, CLOSURE_V3, SNAPSHOT_V3, REGISTRATION_V3, OUTPUT_V3):
        if path.exists():
            raise RuntimeError("V3_ATTEMPT_PATH_ALREADY_EXISTS")
    old = json.loads(OPERATION_V1.read_bytes())
    roots = [{"path": str(root.resolve(strict=True)),
              "files": [file_id(path) for path in members(root)]} for root in ROOTS]
    closure = {"schema": "RP02_ROOT_SOURCE_CLOSURE_V2", "roots": roots}
    closure_raw = canonical(closure)

    expected_archive = {}
    for index, record in enumerate(roots):
        root = Path(record["path"])
        for row in record["files"]:
            expected_archive[f"root-{index}/" + Path(row["path"]).relative_to(root).as_posix()] = row
    buffer = io.BytesIO()
    with zipfile.ZipFile(buffer, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as archive:
        for name, row in expected_archive.items():
            raw = Path(row["path"]).read_bytes()
            if len(raw) != row["bytes"] or "sha256:" + hashlib.sha256(raw).hexdigest() != row["sha256"]:
                raise RuntimeError("SOURCE_CHANGED_DURING_SNAPSHOT")
            info = zipfile.ZipInfo(name, date_time=(1980, 1, 1, 0, 0, 0))
            info.compress_type = zipfile.ZIP_DEFLATED
            info.create_system = 3
            info.external_attr = 0o100644 << 16
            archive.writestr(info, raw, compress_type=zipfile.ZIP_DEFLATED, compresslevel=9)
    snapshot_raw = buffer.getvalue()
    with zipfile.ZipFile(io.BytesIO(snapshot_raw), "r") as archive:
        if len(archive.namelist()) != len(set(archive.namelist())) or set(archive.namelist()) != set(expected_archive):
            raise RuntimeError("SOURCE_SNAPSHOT_INVENTORY")
        for name, row in expected_archive.items():
            raw = archive.read(name)
            if len(raw) != row["bytes"] or "sha256:" + hashlib.sha256(raw).hexdigest() != row["sha256"]:
                raise RuntimeError("SOURCE_SNAPSHOT_CONTENT")

    old_paths = {path.casefold() for path in old["source_files"]}
    new_members = [row["path"] for root in roots[5:] for row in root["files"]]
    missing_old_members = [row["path"] for root in roots[:5] for row in root["files"]
                           if row["path"].casefold() not in old_paths]
    if missing_old_members:
        raise RuntimeError("INHERITED_ROOT_MEMBER_NOT_SOURCE_BOUND")
    old_closure = str(INBOX / "RUST-V3-SOURCE-CLOSURE-v1.json").casefold()
    old_snapshot = str(INBOX / "RUST-V3-SOURCE-SNAPSHOT-v1.zip").casefold()
    source_paths = [path for path in old["source_files"]
                    if path.casefold() not in {old_closure, old_snapshot}]
    source_paths.extend((str(CLOSURE_V3), str(SNAPSHOT_V3), *new_members))
    if len(source_paths) != len({path.casefold() for path in source_paths}):
        raise RuntimeError("SOURCE_LIST_DUPLICATE")

    operation = old
    operation["attempt_id"] = "rp02.synthetic.rust-v3-resolve.v3"
    operation["request_prefix"] = "chief-rp02-rust-v3-resolve-20261021-v3"
    operation["registration_root"] = str(REGISTRATION_V3)
    operation["output_root"] = str(OUTPUT_V3)
    command = operation["command"]
    operation["command"] = [command[0], *command[1:6],
                            str(ENGINEERING_V3 / "stage_rust_v5.py"), "resolve",
                            str(REGISTRATION_V3)]
    operation["scope"] = (
        "Exact offline synthetic Rust V3 resolve stage, new attempt v3. The resolver "
        "uses a bounded 120-second timeout for full-source verification. Its versioned "
        "adapter checks the historical V1 dependency closure with that receipt's exact "
        "D-drive target binding, then restores the original G-drive stage target before "
        "Cargo metadata. A new attempt-specific scratch path is used. No historical data, "
        "model, network, deployment or role-isolation execution."
    )
    operation["operation_limits"]["source_closure"] = "sha256:" + hashlib.sha256(closure_raw).hexdigest()
    operation["source_files"] = source_paths
    operation_raw = canonical(operation)

    # All validations complete before these exclusive writes; partial failures
    # remain visible and are never overwritten.
    with CLOSURE_V3.open("xb") as stream:
        stream.write(closure_raw)
    with SNAPSHOT_V3.open("xb") as stream:
        stream.write(snapshot_raw)
    with OPERATION_V3.open("xb") as stream:
        stream.write(operation_raw)
    print(json.dumps({
        "status": "PREPARED_CREATE_ONLY", "operation_path": str(OPERATION_V3),
        "operation_bytes": len(operation_raw),
        "operation_sha256": "sha256:" + hashlib.sha256(operation_raw).hexdigest(),
        "source_count": len(source_paths), "roots": len(roots),
        "root_members": sum(len(root["files"]) for root in roots),
        "new_source_members": len(new_members),
        "closure_sha256": "sha256:" + hashlib.sha256(closure_raw).hexdigest(),
        "snapshot_bytes": len(snapshot_raw),
        "snapshot_sha256": "sha256:" + hashlib.sha256(snapshot_raw).hexdigest(),
        "target_dir_unchanged": operation["operation_limits"]["target_dir"],
    }, sort_keys=True))


if __name__ == "__main__":
    main()
