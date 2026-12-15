"""Create exact synthetic-only V3 Rust stage registrations; does not run them."""
from __future__ import annotations

import hashlib
import importlib.util
import json
import os
from pathlib import Path
import sys
import zipfile

REPO = Path(r"C:\code land\clean-rust")
GOV = REPO / "program-infrastructure/governance"
HERE = Path(__file__).resolve().parent
INBOX = GOV / "inbox/20261021/rp02-projection-boundary-v2"
RUNTIME_MANIFEST = INBOX / "PYTHON-RUNTIME-CLOSURE-v3.json"
_RUNTIME_SPEC = importlib.util.spec_from_file_location(
    "rp02_python_runtime_binding_v3", HERE / "python_runtime_binding_v3.py")
if _RUNTIME_SPEC is None or _RUNTIME_SPEC.loader is None:
    raise RuntimeError("PYTHON_RUNTIME_BINDING_MODULE")
runtime = importlib.util.module_from_spec(_RUNTIME_SPEC)
_RUNTIME_SPEC.loader.exec_module(runtime)
_BINARY_CONTRACT_SPEC = importlib.util.spec_from_file_location(
    "rp02_binary_manifest_contract_v1", HERE / "binary_manifest_contract_v1.py")
if _BINARY_CONTRACT_SPEC is None or _BINARY_CONTRACT_SPEC.loader is None:
    raise RuntimeError("BINARY_MANIFEST_CONTRACT_MODULE")
binary_contract = importlib.util.module_from_spec(_BINARY_CONTRACT_SPEC)
_BINARY_CONTRACT_SPEC.loader.exec_module(binary_contract)
_DISPATCH_SPEC = importlib.util.spec_from_file_location(
    "rp02_local_dispatch_guard_v1",
    GOV / "rp02_projection_engineering_v1" / "rp02_local_dispatch_guard_v1.py")
if _DISPATCH_SPEC is None or _DISPATCH_SPEC.loader is None:
    raise RuntimeError("LOCAL_DISPATCH_GUARD_MODULE")
dispatch_guard = importlib.util.module_from_spec(_DISPATCH_SPEC)
_DISPATCH_SPEC.loader.exec_module(dispatch_guard)
CRATE = REPO / "program-infrastructure/kammi-ledger-rs/engineering/rp02-projection-v3"
CLOSURE = INBOX / "RUST-V3-SOURCE-CLOSURE-v1.json"
SNAPSHOT = INBOX / "RUST-V3-SOURCE-SNAPSHOT-v1.zip"
ROOTS = (CRATE, GOV / "rp02_projection_engineering_v1",
         GOV / "rp02_projection_audit_control_v1", GOV / "rp02_projection_boundary_v2",
         GOV / "rp02_projection_completion_v1")
OUTPUTS = {
    "resolve": Path(r"C:\rp02-v3-resolve-evidence-20261021-v1"),
    "build": Path(r"C:\rp02-v3-build-evidence-20261021-v1"),
    "test": Path(r"C:\rp02-v3-test-evidence-20261021-v1"),
    "fixtures": Path(r"C:\rp02-v3-fixture-evidence-20261021-v1"),
}
BASE = GOV / "inbox/20261020/rp02-projection-completion-v1/LPAC-ACCESSCHECK-OPERATION-v2.json"
ROLE_BUILD = GOV / "inbox/20261020/rp02-projection-engineering-v1/ROLE-BUILD-OPERATION-v3.json"
OLD_RESOLVE = Path(r"C:\rp02-resolve-evidence-20261020-v3")
BUILD_ROOT = Path(r"G:\codex-runs\rp02-projection-20261021-v1-target")
APPLICATION_IMPORT_ROOTS = (
    GOV / "rp02_projection_audit_control_v1",
    GOV / "rp02_projection_engineering_v1",
    GOV / "rp02_projection_completion_v1",
)


def file_id(path: Path) -> dict:
    path = path.resolve(strict=True)
    with path.open("rb") as stream:
        digest = hashlib.file_digest(stream, "sha256").hexdigest()
    return {"path": str(path), "bytes": path.stat().st_size, "sha256": "sha256:" + digest}


def tree(root: Path):
    metadata = root.lstat()
    if root.is_symlink() or getattr(metadata, "st_file_attributes", 0) & 0x400:
        raise RuntimeError("REPARSE_SOURCE_ROOT")
    for current, directories, names in os.walk(root, followlinks=False):
        current = Path(current)
        directories[:] = sorted(n for n in directories if n not in {".git", "target", "__pycache__"})
        for name in directories + names:
            path = current / name
            info = path.lstat()
            if path.is_symlink() or getattr(info, "st_file_attributes", 0) & 0x400:
                raise RuntimeError("REPARSE_IN_SOURCE_ROOT")
        for name in sorted(names):
            yield current / name


def write_exclusive(path: Path, raw: bytes) -> None:
    with path.open("xb") as stream:
        stream.write(raw)
        stream.flush()
        os.fsync(stream.fileno())


def canonical(value: object) -> bytes:
    return json.dumps(value, sort_keys=True, separators=(",", ":"), ensure_ascii=False,
                      allow_nan=False).encode("utf-8")


def freeze_sources() -> None:
    if CLOSURE.exists() or SNAPSHOT.exists():
        raise RuntimeError("SOURCE_FREEZE_ALREADY_EXISTS")
    roots = [{"path": str(root.resolve(strict=True)),
              "files": [file_id(path) for path in tree(root)]} for root in ROOTS]
    for root in roots:
        paths = [item["path"] for item in root["files"]]
        if len(paths) != len(set(paths)):
            raise RuntimeError("DUPLICATE_SOURCE_PATH")
    write_exclusive(CLOSURE, canonical({"schema": "RP02_ROOT_SOURCE_CLOSURE_V2", "roots": roots}))
    with zipfile.ZipFile(SNAPSHOT, "x", compression=zipfile.ZIP_DEFLATED) as archive:
        for index, root in enumerate(roots):
            root_path = Path(root["path"])
            for record in root["files"]:
                path = Path(record["path"])
                if file_id(path) != record:
                    raise RuntimeError("SOURCE_CHANGED_DURING_FREEZE")
                info = zipfile.ZipInfo(f"root-{index}/" + path.relative_to(root_path).as_posix(),
                                       (2026, 10, 21, 0, 0, 0))
                info.compress_type = zipfile.ZIP_DEFLATED
                info.external_attr = 0o100644 << 16
                archive.writestr(info, path.read_bytes())


def verify_freeze() -> dict:
    closure = json.loads(CLOSURE.read_bytes())
    if closure.get("schema") != "RP02_ROOT_SOURCE_CLOSURE_V2" or len(closure.get("roots", [])) != len(ROOTS):
        raise RuntimeError("SOURCE_CLOSURE_SCHEMA")
    for declared, root in zip(closure["roots"], ROOTS, strict=True):
        if Path(declared["path"]).resolve(strict=True) != root.resolve(strict=True):
            raise RuntimeError("SOURCE_ROOT_MISMATCH")
        actual = {str(path.resolve(strict=True)) for path in tree(root)}
        expected = {item["path"] for item in declared["files"]}
        if actual != expected or any(file_id(Path(item["path"])) != item for item in declared["files"]):
            raise RuntimeError("SOURCE_ROOT_CHANGED")
    expected_archive_names = set()
    with zipfile.ZipFile(SNAPSHOT, "r") as archive:
        for index, root in enumerate(closure["roots"]):
            expected = {f"root-{index}/" + Path(item["path"]).relative_to(root["path"]).as_posix(): item
                        for item in root["files"]}
            expected_archive_names.update(expected)
            for name, item in expected.items():
                raw = archive.read(name)
                if len(raw) != item["bytes"] or "sha256:" + hashlib.sha256(raw).hexdigest() != item["sha256"]:
                    raise RuntimeError("SOURCE_SNAPSHOT_CONTENT")
        names = archive.namelist()
        if len(names) != len(set(names)) or set(names) != expected_archive_names:
            raise RuntimeError("SOURCE_SNAPSHOT_MEMBERSHIP")
    return {"path": str(CLOSURE.resolve()), "bytes": CLOSURE.stat().st_size,
            "sha256": "sha256:" + hashlib.sha256(CLOSURE.read_bytes()).hexdigest()}


def expected(mode: str) -> list[str]:
    common = ["README.json", "ROOT-SOURCE-BINDING.json", "STEP-RECEIPTS.json",
              "RUN-RECEIPT.json", "FILE-INVENTORY.json"]
    if mode == "resolve":
        return common + ["cargo-metadata.stdout.txt", "cargo-metadata.stderr.txt",
                         "DEPENDENCY-CLOSURE.json", "Cargo.lock"]
    common += ["DEPENDENCY-SOURCE-BINDING.json"]
    if mode == "build":
        return common + ["BINARY-MANIFEST.json"] + [f"bins/{name}.exe" for name in
            ("collector", "verifier", "boundary", "consumer-probe", "signer", "synthetic-fixtures")] + [
            f"cargo-build-{group}.{stream}.txt" for group in
            ("default-roles", "signer-role", "fixture-role") for stream in ("stdout", "stderr")]
    if mode == "test":
        return common + ["TEST-BINARY-MANIFEST.json", "tests/lib.exe", "tests/integration.exe"] + [
            f"{name}.{stream}.txt" for name in ("cargo-compile-tests", "test-lib", "test-integration")
            for stream in ("stdout", "stderr")]
    return common + ["FIXTURE-MANIFEST.json", "fixture-generator.stdout.txt", "fixture-generator.stderr.txt"]


def operation_sources(mode: str, closure: dict) -> tuple[list[str], dict | None]:
    base = json.loads(BASE.read_bytes())
    base_sources = base.get("source_files")
    if (not isinstance(base_sources, list)
            or len({str(Path(item).resolve(strict=False)).casefold() for item in base_sources}) != len(base_sources)):
        raise RuntimeError("BASE_SOURCE_LIST_DUPLICATE_OR_INVALID")
    sources = {p for p in base["source_files"]
               if "\\rp02-synthetic-" not in p.lower() and "\\rp02-setup-evidence-" not in p.lower()}
    sources.update(item["path"] for root in closure["roots"] for item in root["files"])
    runtime_identity = runtime.ensure_manifest(create=False)
    runtime_closure = runtime._strict_load(RUNTIME_MANIFEST)
    sources.update({str(BASE.resolve()), str(ROLE_BUILD.resolve()), str(CLOSURE.resolve()),
                    str(SNAPSHOT.resolve()), str(RUNTIME_MANIFEST.resolve()),
                    str((OLD_RESOLVE / "DEPENDENCY-CLOSURE.json").resolve()),
                    str((OLD_RESOLVE / "Cargo.lock").resolve())})
    sources.update(item["path"] for item in runtime_closure["files"])
    sources.add(runtime_closure["venv_configuration"]["path"])
    sources.add(runtime_closure["role_runtime_plan"]["path"])
    if runtime_identity["sha256"] != "sha256:" + hashlib.sha256(RUNTIME_MANIFEST.read_bytes()).hexdigest():
        raise RuntimeError("PYTHON_RUNTIME_BINDING_IDENTITY")
    old_dependencies = json.loads((OLD_RESOLVE / "DEPENDENCY-CLOSURE.json").read_bytes())
    old_rows = old_dependencies.get("files")
    old_paths = [str(Path(record["path"]).resolve(strict=False)).casefold() for record in old_rows]
    if len(old_paths) != len(set(old_paths)):
        raise RuntimeError("OLD_DEPENDENCY_DUPLICATE")
    for record in old_rows:
        if file_id(Path(record["path"])) != record:
            raise RuntimeError("OLD_DEPENDENCY_CHANGED")
        sources.add(record["path"])
    role = json.loads(ROLE_BUILD.read_bytes())
    role_sources = role.get("source_files")
    role_paths = [str(Path(path).resolve(strict=False)).casefold() for path in role_sources]
    if len(role_paths) != len(set(role_paths)):
        raise RuntimeError("ROLE_SOURCE_LIST_DUPLICATE")
    sources.update(p for p in role["source_files"] if "\\rp02-synthetic-" not in p.lower()
                   and "\\rp02-setup-evidence-" not in p.lower())
    if mode != "resolve":
        dependency_path = OUTPUTS["resolve"] / "DEPENDENCY-CLOSURE.json"
        dependencies = json.loads(dependency_path.read_bytes())
        dependency_rows = dependencies.get("files")
        dependency_paths = [str(Path(record["path"]).resolve(strict=False)).casefold()
                            for record in dependency_rows]
        if len(dependency_paths) != len(set(dependency_paths)):
            raise RuntimeError("DEPENDENCY_CLOSURE_DUPLICATE")
        sources.add(str(dependency_path.resolve()))
        for record in dependency_rows:
            if file_id(Path(record["path"])) != record:
                raise RuntimeError("DEPENDENCY_SOURCE_CHANGED")
            sources.add(record["path"])
    build_predecessor = None
    if mode in {"test", "fixtures"}:
        manifest_path = OUTPUTS["build"] / "BINARY-MANIFEST.json"
        manifest = json.loads(manifest_path.read_bytes())
        dependency_path = OUTPUTS["resolve"] / "DEPENDENCY-CLOSURE.json"
        rows = binary_contract.validate_manifest(
            manifest, bins_directory=OUTPUTS["build"] / "bins",
            dependency_closure=file_id(dependency_path),
            root_source_closure=file_id(CLOSURE), digest_file=file_id)
        sources.add(str(manifest_path.resolve()))
        for item in rows.values():
            sources.add(str(Path(item["path"]).resolve()))
        (build_binding, build_result, build_finish, build_release,
         build_custody, build_result_body) = build_predecessor_binding(
            manifest, OUTPUTS["build"], dispatch_guard.STAGES["build"]["registration_root"])
        build_predecessor = build_binding
        sources.update(str(path.resolve(strict=True)) for path in tree(OUTPUTS["build"]))
        sources.update({str(build_result.resolve(strict=True)), str(build_finish.resolve(strict=True)),
                        str(build_release.resolve(strict=True)), str(build_custody.resolve(strict=True)),
                        build_result_body["stdout"]["path"], build_result_body["stderr"]["path"]})
    canonical_paths = {}
    for raw_path in sources:
        path = Path(raw_path).resolve(strict=True)
        canonical_paths.setdefault(str(path).casefold(), str(path))
    paths = sorted(canonical_paths.values(), key=str.casefold)
    for path in paths:
        if not Path(path).is_file():
            raise RuntimeError("SOURCE_BINDING_MISSING")
    return paths, build_predecessor


def build_predecessor_binding(
    manifest: dict, output_root: Path, registration_root: Path
) -> tuple[dict, Path, Path, Path, Path, dict]:
    dispatch_guard._no_reparse_components(output_root)
    dispatch_guard._no_reparse_components(registration_root)
    result_path = registration_root / "worker-receipts/RESULT.json"
    finish_path = registration_root / "worker-receipts/FINISH.json"
    release_path = registration_root / "worker-receipts/RELEASE.json"
    custody_path = registration_root / "CHIEF-CUSTODY-CHECK.json"
    dispatch_guard._no_reparse_components(result_path)
    dispatch_guard._no_reparse_components(finish_path)
    dispatch_guard._no_reparse_components(release_path)
    dispatch_guard._no_reparse_components(custody_path)
    result = dispatch_guard._strict_json(result_path.read_bytes())
    finish = dispatch_guard._strict_json(finish_path.read_bytes())
    release = dispatch_guard._strict_json(release_path.read_bytes())
    custody = dispatch_guard._strict_json(custody_path.read_bytes())
    expected_outputs = dispatch_guard.expected_outputs("build")
    receipt_artifact = binary_contract.validate_registered_build_result(
        result, finish, registration_root=registration_root, output_root=output_root,
        expected_outputs=expected_outputs, manifest=manifest,
        digest_file=file_id,
        canonical_id=lambda value: "sha256:" + hashlib.sha256(canonical(value)).hexdigest())
    binary_contract.validate_build_custody_receipt(
        custody, release, result, finish, expected_stage_id=result["stage_id"])
    binding = {
        "attempt_id": result["attempt_id"],
        "stage_id": result["stage_id"],
        "receipt_artifact_id": receipt_artifact,
        "result_file": file_id(result_path),
        "finish_file": file_id(finish_path),
        "release_file": file_id(release_path),
        "custody_file": file_id(custody_path),
    }
    return binding, result_path, finish_path, release_path, custody_path, result


def main() -> None:
    if len(sys.argv) != 2 or sys.argv[1] not in OUTPUTS:
        raise SystemExit("usage: prepare_rust_stages_v3.py resolve|build|test|fixtures")
    mode = sys.argv[1]
    runtime_identity = runtime.ensure_manifest(create=(mode == "resolve"))
    if mode == "resolve":
        freeze_sources()
    closure_id = verify_freeze()
    destination = INBOX / f"RUST-V3-{mode.upper()}-OPERATION-v1.json"
    if destination.exists():
        raise RuntimeError("OPERATION_ALREADY_EXISTS")
    old = json.loads(BASE.read_bytes())
    runtime_closure = runtime._strict_load(RUNTIME_MANIFEST)
    interpreter = runtime_closure["executable"]["path"]
    if Path(old["command"][0]).resolve(strict=True) != Path(interpreter).resolve(strict=True):
        raise RuntimeError("PYTHON_INTERPRETER_BASELINE_MISMATCH")
    source_files, build_predecessor = operation_sources(mode, json.loads(CLOSURE.read_bytes()))
    operation = dict(old)
    operation.update({
        "schema": "RP02_CHIEF_EXACT_SYNTHETIC_OPERATION_V1",
        "stage_id": f"RP02_SYNTHETIC_RUST_V3_{mode.upper()}_V1",
        "attempt_id": f"rp02.synthetic.rust-v3-{mode}.v1",
        "request_prefix": f"chief-rp02-rust-v3-{mode}-20261021-v1",
        "registration_root": str(INBOX / f"rust-v3-{mode}-v1"),
        "output_root": str(OUTPUTS[mode]),
        "chief_scope": {"run_id": "chief.rp02.metadata-projection.synthetic.v1",
                        "actor_id": "chief-rp02-engineering-v1",
                        "resource_id": "cpu.library.local.rp02-synthetic.v1",
                        "required_actions": ["bind_spec", "authorize_stage", "acquire_lease", "execute_local"]},
        "command": [interpreter, "-I", "-S", "-B", "-X",
                    f"pycache_prefix={runtime.EXPECTED_CACHE_PREFIX}",
                    str((HERE / "stage_rust_v3.py").resolve()),
                    mode, str((INBOX / f"rust-v3-{mode}-v1").resolve())],
        "expected_outputs": expected(mode), "timeout_seconds": 1800,
        "max_output_bytes": 134217728,
        "scope": f"Exact offline synthetic Rust V3 {mode} stage. Uses frozen complete V3 source closure {closure_id['sha256']}; separate V2 records remain immutable. No historical data, model, network, deployment or role-isolation execution.",
        "source_files": source_files,
        "python_runtime_binding": runtime_identity,
        "python_application_import_roots": [str(path.resolve(strict=True)) for path in APPLICATION_IMPORT_ROOTS],
        "operation_limits": {"synthetic_only": True, "historical_access": False,
            "model_execution": False, "cargo_jobs": 2, "outer_job_memory_bytes": 8589934592,
            "network": False, "target_dir": str(BUILD_ROOT), "role_process_execution": False,
            "role_launches": mode == "exercise",
            "source_closure": closure_id["sha256"],
            "python_runtime_closure": runtime_identity["sha256"],
            "python_runtime_flags": {"isolated": 1, "no_site": 1, "dont_write_bytecode": 1}}
    })
    if build_predecessor is not None:
        operation["operation_limits"]["build_predecessor"] = build_predecessor
    raw = canonical(operation)
    write_exclusive(destination, raw)
    print(json.dumps({"mode": mode, "operation_sha256": "sha256:" + hashlib.sha256(raw).hexdigest(),
        "source_count": len(operation["source_files"]), "output_count": len(operation["expected_outputs"]),
        "closure_sha256": closure_id["sha256"]}, sort_keys=True))


if __name__ == "__main__":
    main()
