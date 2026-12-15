"""Create-only v2 preparation after preserving the v1 preflight refusal."""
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
ENGINEERING = GOV / "rp02_projection_engineering_v4"
RESOLVE = Path(r"C:\rp02-v3-resolve-evidence-20261021-v3")
RESOLVE_REG = INBOX / "rust-v3-resolve-v3"
RESOLVE_OPERATION = INBOX / "RUST-V3-RESOLVE-OPERATION-v4.json"
CLOSURE = INBOX / "RUST-V3-SOURCE-CLOSURE-v6.json"
SNAPSHOT = INBOX / "RUST-V3-SOURCE-SNAPSHOT-v6.zip"
OPERATION = INBOX / "RUST-V3-BUILD-OPERATION-v3.json"
OUTPUT_ROOT = Path(r"C:\rp02-v3-build-evidence-20261021-v4")
REGISTRATION_ROOT = INBOX / "rust-v3-build-v4"
TARGET_LOGICAL = Path(r"G:\codex-runs\rp02-projection-20261021-v1-target")
TARGET_PHYSICAL = Path(r"D:\codex-runs\rp02-projection-20261021-v1-target")
ROOTS = (
    REPO / "program-infrastructure/kammi-ledger-rs/engineering/rp02-projection-v3",
    GOV / "rp02_projection_engineering_v1",
    GOV / "rp02_projection_audit_control_v1",
    GOV / "rp02_projection_boundary_v2",
    GOV / "rp02_projection_completion_v1",
    GOV / "rp02_projection_engineering_v2",
    GOV / "rp02_projection_engineering_v3",
    ENGINEERING,
)


def canonical(value: object) -> bytes:
    return json.dumps(value, sort_keys=True, separators=(",", ":"),
                      ensure_ascii=False, allow_nan=False).encode("utf-8")


def no_reparse(path: Path) -> None:
    info = path.lstat()
    if path.is_symlink() or getattr(info, "st_file_attributes", 0) & 0x400:
        raise RuntimeError("REPARSE_POINT_REFUSED")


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


def tree(root: Path) -> list[Path]:
    no_reparse(root)
    root = root.resolve(strict=True)
    found = []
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
            found.append(child.resolve(strict=True))
    return found


def archive_snapshot(roots: list[dict]) -> bytes:
    buffer = io.BytesIO()
    with zipfile.ZipFile(buffer, "w", compression=zipfile.ZIP_DEFLATED) as archive:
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
    return buffer.getvalue()


def main() -> None:
    for path in (CLOSURE, SNAPSHOT, OPERATION, OUTPUT_ROOT, REGISTRATION_ROOT):
        if path.exists() or path.is_symlink():
            raise RuntimeError("CREATE_ONLY_SLOT_EXISTS")
    if (Path("G:\\").resolve(strict=True) != Path("D:\\").resolve(strict=True)
            or TARGET_LOGICAL.resolve(strict=False) != TARGET_PHYSICAL.resolve(strict=False)):
        raise RuntimeError("TARGET_ALIAS_UNAVAILABLE")

    prior = json.loads(RESOLVE_OPERATION.read_text(encoding="utf-8"))
    prior_sources = {}
    replaced = {
        str(INBOX / "RUST-V3-SOURCE-CLOSURE-v3.json").casefold(),
        str(INBOX / "RUST-V3-SOURCE-SNAPSHOT-v3.zip").casefold(),
    }
    for path_text in prior["source_files"]:
        if path_text.casefold() in replaced:
            continue
        identity = file_id(Path(path_text))
        prior_sources[identity["path"].casefold()] = identity
    root_records = [{"path": str(root.resolve(strict=True)),
                     "files": [file_id(path) for path in tree(root)]} for root in ROOTS]
    closure_bytes = canonical({"schema": "RP02_ROOT_SOURCE_CLOSURE_V2", "roots": root_records})
    snapshot_bytes = archive_snapshot(root_records)
    closure_id = {"path": str(CLOSURE), "bytes": len(closure_bytes),
                  "sha256": "sha256:" + hashlib.sha256(closure_bytes).hexdigest()}
    snapshot_id = {"path": str(SNAPSHOT), "bytes": len(snapshot_bytes),
                   "sha256": "sha256:" + hashlib.sha256(snapshot_bytes).hexdigest()}

    resolve_outputs = {str(path.resolve(strict=True)).casefold(): file_id(path)
                       for path in tree(RESOLVE)}
    resolve_reg = {str(path.resolve(strict=True)).casefold(): file_id(path)
                   for path in tree(RESOLVE_REG)}
    required = {"DEPENDENCY-CLOSURE.json", "Cargo.lock", "RUN-RECEIPT.json",
                "STEP-RECEIPTS.json", "FILE-INVENTORY.json"}
    if {Path(row["path"]).name for row in resolve_outputs.values()} != required | {
            "cargo-metadata.stdout.txt", "cargo-metadata.stderr.txt", "README.json",
            "ROOT-SOURCE-BINDING.json"}:
        raise RuntimeError("RESOLVE_OUTPUT_INVENTORY_MISMATCH")
    if not resolve_reg or not required.issubset({Path(row["path"]).name for row in resolve_outputs.values()}):
        raise RuntimeError("RESOLVE_PREDECESSOR_INCOMPLETE")

    dependency_path = RESOLVE / "DEPENDENCY-CLOSURE.json"
    dependency_id = file_id(dependency_path)
    dependency = json.loads(dependency_path.read_text(encoding="utf-8"))
    if (dependency.get("schema") != "RP02_SYNTHETIC_DEPENDENCY_CLOSURE_V1"
            or dependency.get("synthetic_only") is not True
            or dependency.get("historical_access") is not False
            or dependency.get("target_dir") != str(TARGET_LOGICAL)):
        raise RuntimeError("RESOLVE_DEPENDENCY_BINDING_MISMATCH")

    source_map = dict(prior_sources)
    for record in root_records:
        for row in record["files"]:
            source_map[row["path"].casefold()] = row
    for row in (closure_id, snapshot_id, *resolve_outputs.values(), *resolve_reg.values()):
        source_map[row["path"].casefold()] = row
    provenance_paths = [RESOLVE_OPERATION]
    for version in range(1, 6):
        provenance_paths.append(INBOX / f"BUILD-PREFLIGHT-FAILURE-v{version}.json")
    provenance_paths.extend([
        INBOX / "RUST-V3-BUILD-OPERATION-v1.json",
        INBOX / "RUST-V3-BUILD-OPERATION-v2.json",
        INBOX / "RUST-V3-SOURCE-CLOSURE-v3.json",
        INBOX / "RUST-V3-SOURCE-SNAPSHOT-v3.zip",
        INBOX / "RUST-V3-SOURCE-CLOSURE-v4.json",
        INBOX / "RUST-V3-SOURCE-SNAPSHOT-v4.zip",
        INBOX / "RUST-V3-SOURCE-CLOSURE-v5.json",
        INBOX / "RUST-V3-SOURCE-SNAPSHOT-v5.zip",
        INBOX / "BUILD-REGISTRATION-FAILURE-v1.json",
        INBOX / "register_build_v1.py",
        INBOX / "register_build_v2.py",
        INBOX / "rust-v3-build-v3" / "CHIEF-EXACT-SCOPE.json",
        INBOX / "rust-v3-build-v3" / "EXECUTION-SPEC.json",
    ])
    for path in provenance_paths:
        row = file_id(path)
        source_map[row["path"].casefold()] = row
    source_files = [row["path"] for _, row in sorted(source_map.items())]
    if len(source_files) != len(set(path.casefold() for path in source_files)):
        raise RuntimeError("SOURCE_IDENTITY_DUPLICATE")

    operation = dict(prior)
    command = prior["command"]
    operation.update({
        "stage_id": "RP02_SYNTHETIC_RUST_V3_BUILD_V2",
        "attempt_id": "rp02.synthetic.rust-v3-build.v4",
        "request_prefix": "chief-rp02-rust-v3-build-20261021-v4",
        "registration_root": str(REGISTRATION_ROOT),
        "output_root": str(OUTPUT_ROOT),
        "command": [*command[:6], str(ENGINEERING / "stage_rust_v7.py"),
                    "build", str(REGISTRATION_ROOT)],
        "expected_outputs": ["README.json", "ROOT-SOURCE-BINDING.json", "STEP-RECEIPTS.json",
            "RUN-RECEIPT.json", "FILE-INVENTORY.json", "DEPENDENCY-SOURCE-BINDING.json",
            "BINARY-MANIFEST.json", *[f"bins/{name}.exe" for name in
            ("collector", "verifier", "boundary", "consumer-probe", "signer", "synthetic-fixtures")],
            *[f"cargo-build-{group}.{stream}.txt" for group in
            ("default-roles", "signer-role", "fixture-role") for stream in ("stdout", "stderr")]],
        "scope": ("One exact-grant offline synthetic Rust V3 build. It consumes only the "
            "verified resolve-v3 dependency closure, compiles the six frozen synthetic "
            "binaries with two Cargo jobs, and stages copies under the create-only C-drive "
            "evidence root. The frozen logical G target maps to physical D through the "
            "session SUBST binding recorded below. No tests, role launches, models, history, "
            "network, protected sources or deployment."),
        "source_files": source_files,
    })
    limits = dict(operation["operation_limits"])
    limits.update({
        "source_closure": closure_id["sha256"],
        "dependency_closure": dependency_id["sha256"],
        "target_dir": str(TARGET_LOGICAL),
        "target_drive_mapping": {
            "schema": "RP02_TARGET_DRIVE_ALIAS_V1", "logical_root": "G:\\",
            "physical_root": "D:\\", "target_logical": str(TARGET_LOGICAL),
            "target_physical": str(TARGET_PHYSICAL), "mechanism": "SUBST",
        },
        "resolve_predecessor": {
            "attempt_id": "rp02.synthetic.rust-v3-resolve.v3",
            "stage_id": "RP02_SYNTHETIC_RUST_V3_RESOLVE_V1",
            "operation": file_id(RESOLVE_OPERATION),
            "output_files": list(resolve_outputs.values()),
            "registration_files": list(resolve_reg.values()),
        },
        "prior_build_attempts": {
            "preflight_failures": [
                {"receipt": file_id(INBOX / f"BUILD-PREFLIGHT-FAILURE-v{version}.json"),
                 "operation": file_id(INBOX / ("RUST-V3-BUILD-OPERATION-v1.json" if version == 1 else "RUST-V3-BUILD-OPERATION-v2.json")),
                 "source_closure": file_id(INBOX / ("RUST-V3-SOURCE-CLOSURE-v4.json" if version == 1 else "RUST-V3-SOURCE-CLOSURE-v5.json")),
                 "snapshot": file_id(INBOX / ("RUST-V3-SOURCE-SNAPSHOT-v4.zip" if version == 1 else "RUST-V3-SOURCE-SNAPSHOT-v5.zip"))}
                for version in range(1, 6)
            ],
            "partial_registration_failure": {
                "receipt": file_id(INBOX / "BUILD-REGISTRATION-FAILURE-v1.json"),
                "operation": file_id(INBOX / "RUST-V3-BUILD-OPERATION-v2.json"),
                "scope": file_id(INBOX / "rust-v3-build-v3" / "CHIEF-EXACT-SCOPE.json"),
                "execution_spec": file_id(INBOX / "rust-v3-build-v3" / "EXECUTION-SPEC.json"),
                "quarantined_stage_id": "RP02_SYNTHETIC_RUST_V3_BUILD_V1",
                "quarantined_attempt_id": "rp02.synthetic.rust-v3-build.v3",
                "quarantined_request_prefix": "chief-rp02-rust-v3-build-20261021-v3",
            },
        },
    })
    operation["operation_limits"] = limits
    operation["timeout_seconds"] = 1800
    operation["max_output_bytes"] = 134217728

    # Recheck the complete prior input set before writing any frozen artifact.
    for key, expected in prior_sources.items():
        if file_id(Path(expected["path"])) != expected:
            raise RuntimeError("PRIOR_SOURCE_CHANGED_DURING_FREEZE")
    for path, payload in ((CLOSURE, closure_bytes), (SNAPSHOT, snapshot_bytes),
                          (OPERATION, canonical(operation))):
        with path.open("xb") as stream:
            stream.write(payload)
    print(json.dumps({"status": "PREPARED", "operation": str(OPERATION),
        "operation_sha256": "sha256:" + hashlib.sha256(OPERATION.read_bytes()).hexdigest(),
        "source_closure": closure_id, "snapshot": snapshot_id,
        "source_count": len(source_files), "expected_outputs": len(operation["expected_outputs"]),
        "dependency_closure": dependency_id, "resolve_predecessor_files":
        {"outputs": len(resolve_outputs), "registration": len(resolve_reg)}}))


if __name__ == "__main__":
    main()
