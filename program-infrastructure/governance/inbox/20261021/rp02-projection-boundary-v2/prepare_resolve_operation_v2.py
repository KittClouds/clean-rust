"""Create the exact v2 resolve operation from preserved v1 inputs and v2 closure."""
from __future__ import annotations

import hashlib
import json
from pathlib import Path
import zipfile

INBOX = Path(r"C:\code land\clean-rust\program-infrastructure\governance\inbox\20261021\rp02-projection-boundary-v2")
ENGINEERING_V2 = Path(r"C:\code land\clean-rust\program-infrastructure\governance\rp02_projection_engineering_v2")
OLD_OPERATION = INBOX / "RUST-V3-RESOLVE-OPERATION-v2.json"
NEW_OPERATION = INBOX / "RUST-V3-RESOLVE-OPERATION-v3.json"
OLD_CLOSURE = INBOX / "RUST-V3-SOURCE-CLOSURE-v1.json"
OLD_SNAPSHOT = INBOX / "RUST-V3-SOURCE-SNAPSHOT-v1.zip"
NEW_CLOSURE = INBOX / "RUST-V3-SOURCE-CLOSURE-v2.json"
NEW_SNAPSHOT = INBOX / "RUST-V3-SOURCE-SNAPSHOT-v2.zip"
NEW_REGISTRATION = INBOX / "rust-v3-resolve-v2"
NEW_OUTPUT = Path(r"C:\rp02-v3-resolve-evidence-20261021-v2")
EXPECTED_OLD_OPERATION_SHA256 = "d85d0d85d7022e61b089fc696efba704d149be5c5b02c1329c01d5968e094a62"


def require(condition: bool, code: str) -> None:
    if not condition:
        raise RuntimeError(code)


def canonical(value: object) -> bytes:
    return json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(",", ":"),
                      allow_nan=False).encode("utf-8")


def main() -> None:
    require(not NEW_OPERATION.exists(), "VERSIONED_OPERATION_ALREADY_EXISTS")
    for path in (OLD_OPERATION, OLD_CLOSURE, OLD_SNAPSHOT, NEW_CLOSURE, NEW_SNAPSHOT):
        require(path.is_file(), "REQUIRED_FROZEN_INPUT_MISSING")
    require(not NEW_REGISTRATION.exists() and not NEW_OUTPUT.exists(), "NEW_ATTEMPT_PATH_ALREADY_EXISTS")

    old_raw = OLD_OPERATION.read_bytes()
    require(hashlib.sha256(old_raw).hexdigest() == EXPECTED_OLD_OPERATION_SHA256,
            "PRESERVED_V1_OPERATION_IDENTITY_CHANGED")
    old = json.loads(old_raw)
    closure_raw = NEW_CLOSURE.read_bytes()
    closure = json.loads(closure_raw)
    require(closure.get("schema") == "RP02_ROOT_SOURCE_CLOSURE_V2"
            and len(closure.get("roots", [])) == 6, "V2_CLOSURE_SCHEMA")
    roots = closure["roots"]
    expected_root_names = [
        r"C:\code land\clean-rust\program-infrastructure\kammi-ledger-rs\engineering\rp02-projection-v3",
        r"C:\code land\clean-rust\program-infrastructure\governance\rp02_projection_engineering_v1",
        r"C:\code land\clean-rust\program-infrastructure\governance\rp02_projection_audit_control_v1",
        r"C:\code land\clean-rust\program-infrastructure\governance\rp02_projection_boundary_v2",
        r"C:\code land\clean-rust\program-infrastructure\governance\rp02_projection_completion_v1",
        str(ENGINEERING_V2),
    ]
    require([row.get("path") for row in roots] == expected_root_names, "V2_CLOSURE_ROOT_ORDER")

    old_paths = {path.casefold() for path in old["source_files"]}
    new_root_paths = [item["path"] for item in roots[-1]["files"]]
    require(len(new_root_paths) == 4 and set(p.casefold() for p in new_root_paths)
            == {str(p).casefold() for p in ENGINEERING_V2.glob("*.py")}, "V2_ROOT_MEMBERSHIP")
    for root in roots[:-1]:
        for row in root["files"]:
            require(row["path"].casefold() in old_paths, "V1_SOURCE_MEMBER_NOT_INHERITED")

    expected_archive: dict[str, dict] = {}
    for index, root in enumerate(roots):
        root_path = Path(root["path"])
        for row in root["files"]:
            expected_archive[f"root-{index}/" + Path(row["path"]).relative_to(root_path).as_posix()] = row
    with zipfile.ZipFile(NEW_SNAPSHOT, "r") as archive:
        names = archive.namelist()
        require(len(names) == len(set(names)) and set(names) == set(expected_archive),
                "V2_SNAPSHOT_MEMBERSHIP")
        for name, row in expected_archive.items():
            raw = archive.read(name)
            require(len(raw) == row["bytes"]
                    and "sha256:" + hashlib.sha256(raw).hexdigest() == row["sha256"],
                    "V2_SNAPSHOT_CONTENT")

    operation = old
    operation["attempt_id"] = "rp02.synthetic.rust-v3-resolve.v2"
    operation["request_prefix"] = "chief-rp02-rust-v3-resolve-20261021-v2"
    operation["registration_root"] = str(NEW_REGISTRATION)
    operation["output_root"] = str(NEW_OUTPUT)
    old_command = operation["command"]
    require(old_command[0].casefold().endswith(r"\python.exe")
            and old_command[1:6] == ["-I", "-S", "-B", "-X", f"pycache_prefix={old_command[0]}"],
            "FROZEN_RUNTIME_COMMAND_CHANGED")
    operation["command"] = [old_command[0], *old_command[1:6],
                            str(ENGINEERING_V2 / "stage_rust_v4.py"), "resolve",
                            str(NEW_REGISTRATION)]
    operation["scope"] = (
        "Exact offline synthetic Rust V3 resolve stage, new attempt v2. The sole "
        "execution-path change is a bounded 120-second timeout for the live full-source "
        "hash resolve call; all stage semantics, source content, command behavior and "
        "output inventory remain frozen. No historical data, model, network, deployment "
        "or role-isolation execution."
    )
    operation["operation_limits"]["source_closure"] = "sha256:" + hashlib.sha256(closure_raw).hexdigest()
    operation["operation_limits"]["target_dir"] = r"G:\codex-runs\rp02-projection-20261021-v2-target"

    remove = {str(OLD_CLOSURE).casefold(), str(OLD_SNAPSHOT).casefold()}
    paths = [path for path in operation["source_files"] if path.casefold() not in remove]
    paths.extend((str(NEW_CLOSURE), str(NEW_SNAPSHOT), *new_root_paths))
    require(len(paths) == len({path.casefold() for path in paths}), "V2_OPERATION_SOURCE_DUPLICATE")
    operation["source_files"] = paths
    operation_raw = canonical(operation)
    with NEW_OPERATION.open("xb") as stream:
        stream.write(operation_raw)
    print(json.dumps({
        "status": "PREPARED_CREATE_ONLY",
        "operation_path": str(NEW_OPERATION),
        "operation_bytes": len(operation_raw),
        "operation_sha256": "sha256:" + hashlib.sha256(operation_raw).hexdigest(),
        "source_count": len(paths),
        "inherited_source_members": sum(len(root["files"]) for root in roots[:-1]),
        "new_package_members": len(new_root_paths),
        "closure_sha256": "sha256:" + hashlib.sha256(closure_raw).hexdigest(),
        "snapshot_bytes": NEW_SNAPSHOT.stat().st_size,
        "snapshot_sha256": "sha256:" + hashlib.sha256(NEW_SNAPSHOT.read_bytes()).hexdigest(),
    }, sort_keys=True))


if __name__ == "__main__":
    main()
