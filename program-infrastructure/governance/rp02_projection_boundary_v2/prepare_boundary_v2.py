"""Create-only, exact V3 synthetic boundary stage preparation; no role launch."""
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
INBOX = GOV / "inbox/20261021/rp02-projection-boundary-v2"
CONTROL = GOV / "rp02_projection_boundary_v2"
RUNTIME_MANIFEST = INBOX / "PYTHON-RUNTIME-CLOSURE-v3.json"
_RUNTIME_SPEC = importlib.util.spec_from_file_location(
    "rp02_python_runtime_binding_v3", CONTROL / "python_runtime_binding_v3.py")
if _RUNTIME_SPEC is None or _RUNTIME_SPEC.loader is None:
    raise RuntimeError("PYTHON_RUNTIME_BINDING_MODULE")
runtime = importlib.util.module_from_spec(_RUNTIME_SPEC)
_RUNTIME_SPEC.loader.exec_module(runtime)
_BINARY_CONTRACT_SPEC = importlib.util.spec_from_file_location(
    "rp02_binary_manifest_contract_v1", CONTROL / "binary_manifest_contract_v1.py")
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
BASE = GOV / "inbox/20261020/rp02-projection-completion-v1/LPAC-ACCESSCHECK-OPERATION-v2.json"
ROLE_BUILD = GOV / "inbox/20261020/rp02-projection-engineering-v1/ROLE-BUILD-OPERATION-v3.json"
RUNTIME_PLAN = GOV / "inbox/20261020/rp02-projection-engineering-v1/RUNTIME-PLAN-v1.json"
CLOSURE = INBOX / "RUST-V3-SOURCE-CLOSURE-v1.json"
SNAPSHOT = INBOX / "RUST-V3-SOURCE-SNAPSHOT-v1.zip"
DEPS = Path(r"C:\rp02-v3-resolve-evidence-20261021-v1\DEPENDENCY-CLOSURE.json")
BUILD = Path(r"C:\rp02-v3-build-evidence-20261021-v1")
FIXTURE_EVIDENCE = Path(r"C:\rp02-v3-fixture-evidence-20261021-v1")
FIXTURES = Path(r"C:\rp02-v3-fixtures-20261021-v1")
ROOT = Path(r"C:\rp02-synthetic-20261021-v4")
SETUP_OUT = Path(r"C:\rp02-v3-boundary-setup-evidence-20261021-v1")
EXERCISE_OUT = Path(r"C:\rp02-v3-boundary-exercise-evidence-20261021-v1")
RUNNER = CONTROL / "boundary_runner_v6.py"
APPLICATION_IMPORT_ROOTS = (GOV / "rp02_projection_engineering_v1",)
EXPECTED_BINARIES = {"collector", "signer", "verifier", "consumer-probe", "boundary", "synthetic-fixtures"}
SOURCE_SCOPE = "sha256:12a563fc0b6fef02033c2605eddb7e58706d8d2f856a656c0b7e8e6a7b264baa"
EXPECTED_ROOTS = (
    REPO / "program-infrastructure/kammi-ledger-rs/engineering/rp02-projection-v3",
    GOV / "rp02_projection_engineering_v1",
    GOV / "rp02_projection_audit_control_v1",
    CONTROL,
    GOV / "rp02_projection_completion_v1",
)


def digest(path: Path) -> dict:
    path = path.resolve(strict=True)
    with path.open("rb") as stream:
        sha = hashlib.file_digest(stream, "sha256").hexdigest()
    return {"path": str(path), "bytes": path.stat().st_size, "sha256": "sha256:" + sha}


def save(path: Path, value: dict) -> None:
    raw = json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(",", ":"),
                     allow_nan=False).encode("utf-8")
    with path.open("xb") as stream:
        stream.write(raw)
        stream.flush()


def load(path: Path) -> dict:
    def pairs(items):
        value = {}
        for key, item in items:
            if key in value:
                raise RuntimeError("DUPLICATE_JSON_KEY")
            value[key] = item
        return value
    value = json.loads(path.read_bytes(), object_pairs_hook=pairs)
    if type(value) is not dict:
        raise RuntimeError("JSON_OBJECT_REQUIRED")
    return value


def tree_files(root: Path) -> list[Path]:
    root = Path(root)
    info = root.lstat()
    if root.is_symlink() or getattr(info, "st_file_attributes", 0) & 0x400:
        raise RuntimeError("REPARSE_ROOT")
    root = root.resolve(strict=True)
    found = []
    for current, directories, names in os.walk(root, followlinks=False):
        current = Path(current)
        kept = []
        for name in sorted(directories):
            path = current / name
            metadata = path.lstat()
            if path.is_symlink() or getattr(metadata, "st_file_attributes", 0) & 0x400:
                raise RuntimeError("REPARSE_DIRECTORY")
            if name not in {".git", "target", "__pycache__"}:
                kept.append(name)
        directories[:] = kept
        for name in sorted(names):
            path = current / name
            metadata = path.lstat()
            if path.is_symlink() or getattr(metadata, "st_file_attributes", 0) & 0x400 or not path.is_file():
                raise RuntimeError("UNSAFE_SOURCE_FILE")
            found.append(path)
    return found


def verify_closure() -> list[str]:
    closure = load(CLOSURE)
    if closure.get("schema") != "RP02_ROOT_SOURCE_CLOSURE_V2" or len(closure.get("roots", [])) != len(EXPECTED_ROOTS):
        raise RuntimeError("SOURCE_CLOSURE_SCHEMA")
    expected_archive = set()
    with zipfile.ZipFile(SNAPSHOT, "r") as archive:
        names = archive.namelist()
        if len(names) != len(set(names)):
            raise RuntimeError("SOURCE_SNAPSHOT_DUPLICATES")
        for index, (root, expected_root) in enumerate(zip(closure["roots"], EXPECTED_ROOTS, strict=True)):
            root_source = Path(root["path"])
            if root_source.resolve(strict=True) != expected_root.resolve(strict=True):
                raise RuntimeError("SOURCE_ROOT_BINDING")
            root_paths = tree_files(root_source)
            root_path = root_source.resolve(strict=True)
            declared = {item["path"] for item in root["files"]}
            actual = {str(path.resolve(strict=True)) for path in root_paths}
            if actual != declared:
                raise RuntimeError("SOURCE_ROOT_MEMBERSHIP")
            if len(declared) != len(root["files"]):
                raise RuntimeError("SOURCE_ROOT_DUPLICATES")
            for item in root["files"]:
                if digest(Path(item["path"])) != item:
                    raise RuntimeError("SOURCE_ROOT_CHANGED")
                name = f"root-{index}/" + Path(item["path"]).relative_to(root["path"]).as_posix()
                raw = archive.read(name)
                if len(raw) != item["bytes"] or "sha256:" + hashlib.sha256(raw).hexdigest() != item["sha256"]:
                    raise RuntimeError("SOURCE_SNAPSHOT_CONTENT")
                expected_archive.add(name)
    if set(names) != expected_archive:
        raise RuntimeError("SOURCE_SNAPSHOT_MEMBERSHIP")
    return [item["path"] for root in closure["roots"] for item in root["files"]]


def build_predecessor_binding(manifest: dict) -> tuple[dict, Path, Path, Path, Path, dict]:
    registration_root = dispatch_guard.STAGES["build"]["registration_root"]
    dispatch_guard._no_reparse_components(BUILD)
    dispatch_guard._no_reparse_components(registration_root)
    result_path = registration_root / "worker-receipts/RESULT.json"
    finish_path = registration_root / "worker-receipts/FINISH.json"
    release_path = registration_root / "worker-receipts/RELEASE.json"
    custody_path = registration_root / "CHIEF-CUSTODY-CHECK.json"
    dispatch_guard._no_reparse_components(result_path)
    dispatch_guard._no_reparse_components(finish_path)
    dispatch_guard._no_reparse_components(release_path)
    dispatch_guard._no_reparse_components(custody_path)
    result = load(result_path)
    finish = load(finish_path)
    release = load(release_path)
    custody = load(custody_path)
    receipt_artifact = binary_contract.validate_registered_build_result(
        result, finish, registration_root=registration_root, output_root=BUILD,
        expected_outputs=dispatch_guard.expected_outputs("build"),
        manifest=manifest, digest_file=digest,
        canonical_id=lambda value: "sha256:" + hashlib.sha256(
            json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(",", ":"),
                       allow_nan=False).encode("utf-8")).hexdigest())
    binary_contract.validate_build_custody_receipt(
        custody, release, result, finish, expected_stage_id=result["stage_id"])
    return ({"attempt_id": result["attempt_id"], "stage_id": result["stage_id"],
             "receipt_artifact_id": receipt_artifact, "result_file": digest(result_path),
             "finish_file": digest(finish_path), "release_file": digest(release_path),
             "custody_file": digest(custody_path)},
            result_path, finish_path, release_path, custody_path, result)


def verify_inputs() -> tuple[list[str], dict]:
    bound = verify_closure()
    runtime_identity = runtime.ensure_manifest(create=False)
    runtime_closure = runtime._strict_load(RUNTIME_MANIFEST)
    dep = load(DEPS)
    if (dep.get("schema") != "RP02_SYNTHETIC_DEPENDENCY_CLOSURE_V1" or dep.get("synthetic_only") is not True
            or dep.get("historical_access") is not False or dep.get("crate") != str(EXPECTED_ROOTS[0])):
        raise RuntimeError("DEPENDENCY_CLOSURE_EMPTY")
    manifest_path = BUILD / "BINARY-MANIFEST.json"
    manifest = load(manifest_path)
    binary_records = binary_contract.validate_manifest(
        manifest, bins_directory=BUILD / "bins", dependency_closure=digest(DEPS),
        root_source_closure=digest(CLOSURE), digest_file=digest)
    expected_paths = {str(Path(row["path"]).resolve(strict=True))
                      for row in binary_records.values()}
    binary_files = tree_files(BUILD / "bins")
    if any(path.parent.resolve(strict=True) != (BUILD / "bins").resolve(strict=True) for path in binary_files):
        raise RuntimeError("BINARY_SUBDIRECTORY")
    actual_paths = {str(path.resolve(strict=True)) for path in binary_files}
    if actual_paths != expected_paths:
        raise RuntimeError("BINARY_DIRECTORY_MEMBERSHIP")
    (build_predecessor, build_result_path, build_finish_path, build_release_path,
     build_custody_path, build_result) = build_predecessor_binding(manifest)
    fixture_manifest = load(FIXTURE_EVIDENCE / "FIXTURE-MANIFEST.json")
    if (set(fixture_manifest) != {"schema", "root", "files"}
            or fixture_manifest.get("schema") != "RP02_SYNTHETIC_FIXTURE_INVENTORY_V1"
            or fixture_manifest.get("root") != str(FIXTURES)):
        raise RuntimeError("FIXTURE_MANIFEST_BINDING")
    expected_fixture_paths = set()
    fixture_rows = fixture_manifest.get("files", [])
    if (not isinstance(fixture_rows, list)
            or len({item.get("path") for item in fixture_rows}) != len(fixture_rows)):
        raise RuntimeError("FIXTURE_DUPLICATE_PATH")
    for item in fixture_rows:
        if digest(Path(item["path"])) != item:
            raise RuntimeError("FIXTURE_CHANGED")
        expected_fixture_paths.add(item["path"])
    if len(expected_fixture_paths) != len(fixture_rows):
        raise RuntimeError("FIXTURE_DUPLICATE_PATH")
    actual_fixture_paths = {str(path.resolve(strict=True)) for path in tree_files(FIXTURES)}
    if actual_fixture_paths != expected_fixture_paths:
        raise RuntimeError("FIXTURE_MEMBERSHIP")
    plan = load(RUNTIME_PLAN)
    if set(plan) != {"schema", "images", "absent_optional_candidates"} or plan.get("schema") != "RP02_CHIEF_PROSPECTIVE_RUNTIME_PLAN_V1":
        raise RuntimeError("RUNTIME_PLAN_SCHEMA")
    image_names = [Path(item["path"]).name for item in plan["images"]]
    absent = plan["absent_optional_candidates"]
    if len(image_names) != len(set(image_names)) or len(absent) != len(set(absent)) or set(image_names) & set(absent):
        raise RuntimeError("RUNTIME_PLAN_DUPLICATE")
    source_paths = set(bound)
    source_paths.update({str(BASE.resolve()), str(ROLE_BUILD.resolve()), str(CLOSURE.resolve()),
                         str(SNAPSHOT.resolve()), str(DEPS.resolve()),
                         str(RUNTIME_MANIFEST.resolve()),
                         str(manifest_path.resolve()), str((FIXTURE_EVIDENCE / "FIXTURE-MANIFEST.json").resolve()),
                         str(RUNTIME_PLAN.resolve()), str(RUNNER.resolve())})
    source_paths.update(expected_paths)
    source_paths.update(str(path.resolve(strict=True)) for path in tree_files(BUILD))
    source_paths.update({str(build_result_path.resolve(strict=True)),
                         str(build_finish_path.resolve(strict=True)),
                         str(build_release_path.resolve(strict=True)),
                         str(build_custody_path.resolve(strict=True))})
    source_paths.update({build_result["stdout"]["path"], build_result["stderr"]["path"]})
    source_paths.update(expected_fixture_paths)
    source_paths.update(item["path"] for item in runtime_closure["files"])
    source_paths.add(runtime_closure["venv_configuration"]["path"])
    source_paths.add(runtime_closure["role_runtime_plan"]["path"])
    source_paths.update(item["path"] for item in plan["images"])
    base = load(BASE)
    base_sources = base.get("source_files")
    if (not isinstance(base_sources, list)
            or len({str(Path(item).resolve(strict=False)).casefold() for item in base_sources}) != len(base_sources)):
        raise RuntimeError("BASE_SOURCE_LIST_DUPLICATE_OR_INVALID")
    source_paths.update(path for path in base_sources if
                        "\\rp02-synthetic-" not in path.lower() and "\\rp02-setup-evidence-" not in path.lower())
    role = load(ROLE_BUILD)
    role_sources = role.get("source_files")
    if (not isinstance(role_sources, list)
            or len({str(Path(item).resolve(strict=False)).casefold() for item in role_sources}) != len(role_sources)):
        raise RuntimeError("ROLE_SOURCE_LIST_DUPLICATE_OR_INVALID")
    source_paths.update(path for path in role_sources if
                        "\\rp02-synthetic-" not in path.lower() and "\\rp02-setup-evidence-" not in path.lower())
    canonical = {}
    for raw in source_paths:
        path = Path(raw).resolve(strict=True)
        canonical.setdefault(str(path).casefold(), str(path))
    return sorted(canonical.values(), key=str.casefold), build_predecessor


def output_names(mode: str) -> list[str]:
    common = ["boundary.stdout.txt", "boundary.stderr.txt", "RUN-RECEIPT.json", "FILE-INVENTORY.json"]
    if mode == "setup":
        return common + ["SETUP-RECEIPT.json", "RUNTIME-ALLOWLIST.json", "RUNTIME-CANDIDATE-STATUS.json"]
    return common + ["EXECUTION-RECEIPT.json", "CANDIDATE-SIGNER-ACL.json", "CANDIDATE-VERIFIER-ACL.json",
                     "PREPUBLICATION.json", "CONSUMER-PROBE.json", "packet/payload.json",
                     "packet/receipt.json", "packet/signature.bin", "packet/envelope.json"]


def main() -> None:
    if len(sys.argv) != 2 or sys.argv[1] not in {"setup", "exercise"}:
        raise SystemExit("usage: prepare_boundary_v2.py setup|exercise")
    mode = sys.argv[1]
    if mode == "exercise" and not (INBOX / "BOUNDARY-EXERCISE-BINDING-v1.json").is_file():
        raise RuntimeError("EXERCISE_BINDING_REQUIRED")
    if not ROOT.exists() and mode == "exercise":
        raise RuntimeError("SETUP_ROOT_REQUIRED")
    if mode == "setup" and ROOT.exists():
        raise RuntimeError("SYNTHETIC_ROOT_ALREADY_EXISTS")
    base = load(BASE)
    sources, build_predecessor = verify_inputs()
    runtime_identity = runtime.ensure_manifest(create=False)
    runtime_closure = runtime._strict_load(RUNTIME_MANIFEST)
    interpreter = runtime_closure["executable"]["path"]
    if Path(base["command"][0]).resolve(strict=True) != Path(interpreter).resolve(strict=True):
        raise RuntimeError("PYTHON_INTERPRETER_BASELINE_MISMATCH")
    if mode == "exercise":
        binding_path = INBOX / "BOUNDARY-EXERCISE-BINDING-v1.json"
        binding = load(binding_path)
        if set(binding) != {"schema", "synthetic_root", "setup_id", "transport_file",
                            "transport_id", "engineering_scope_id"}:
            raise RuntimeError("EXERCISE_BINDING_SCHEMA")
        if binding["schema"] != "RP02_CHIEF_BOUNDARY_EXERCISE_BINDING_V1" or binding["synthetic_root"] != str(ROOT):
            raise RuntimeError("EXERCISE_BINDING_SCOPE")
        setup_identity = digest(SETUP_OUT / "SETUP-RECEIPT.json")
        if binding["setup_id"] != setup_identity["sha256"]:
            raise RuntimeError("SETUP_RECEIPT_BINDING")
        transport = Path(binding["transport_file"])
        if transport.resolve(strict=True) != (INBOX / "SYNTHETIC-EXERCISE-TRANSPORT-v1.json").resolve(strict=True):
            raise RuntimeError("TRANSPORT_PATH_SCOPE")
        if digest(transport)["sha256"] != binding["transport_id"] or binding["engineering_scope_id"] != SOURCE_SCOPE:
            raise RuntimeError("TRANSPORT_BINDING")
        sources = sorted(set(sources) | {str(binding_path.resolve()), str(transport.resolve()),
                                         str((SETUP_OUT / "SETUP-RECEIPT.json").resolve())}, key=str.casefold)
    output = SETUP_OUT if mode == "setup" else EXERCISE_OUT
    operation_path = INBOX / f"BOUNDARY-{mode.upper()}-OPERATION-v1.json"
    if operation_path.exists() or output.exists() or not output.parent.exists():
        raise RuntimeError("OPERATION_OR_OUTPUT_PARENT_EXISTS")
    if mode == "exercise" and not (SETUP_OUT / "SETUP-RECEIPT.json").is_file():
        raise RuntimeError("SETUP_RECEIPT_REQUIRED")
    operation = dict(base)
    operation.update({
        "schema": "RP02_CHIEF_EXACT_SYNTHETIC_OPERATION_V1",
        "stage_id": f"RP02_SYNTHETIC_RUST_V3_BOUNDARY_{mode.upper()}_V1",
        "attempt_id": f"rp02.synthetic.rust-v3-boundary-{mode}.v1",
        "request_prefix": f"chief-rp02-rust-v3-boundary-{mode}-20261021-v1",
        "registration_root": str(INBOX / f"rust-v3-boundary-{mode}-v1"),
        "output_root": str(output),
        "chief_scope": {"run_id": "chief.rp02.metadata-projection.synthetic.v1",
                        "actor_id": "chief-rp02-engineering-v1",
                        "resource_id": "cpu.library.local.rp02-synthetic.v1",
                        "required_actions": ["bind_spec", "authorize_stage", "acquire_lease", "execute_local"]},
        "command": [interpreter, "-I", "-S", "-B", "-X",
                    f"pycache_prefix={runtime.EXPECTED_CACHE_PREFIX}",
                    str(RUNNER.resolve()), mode,
                    str((INBOX / f"rust-v3-boundary-{mode}-v1").resolve())],
        "expected_outputs": output_names(mode), "timeout_seconds": 360,
        "max_output_bytes": 16777216,
        "scope": f"Exact synthetic V3 boundary {mode}; closed source/runtime/binary/fixture binding. No historical, scientific, model, network, or production access.",
        "source_files": sources,
        "python_runtime_binding": runtime_identity,
        "python_application_import_roots": [str(path.resolve(strict=True)) for path in APPLICATION_IMPORT_ROOTS],
        "operation_limits": {
            "synthetic_only": True, "historical_access": False, "model_execution": False,
            "python_runtime_closure": runtime_identity["sha256"],
            "python_runtime_flags": {"isolated": 1, "no_site": 1, "dont_write_bytecode": 1},
            "source_closure": digest(CLOSURE)["sha256"],
            "dependency_closure": digest(DEPS)["sha256"],
            "binary_manifest": digest(BUILD / "BINARY-MANIFEST.json")["sha256"],
            "fixture_manifest": digest(FIXTURE_EVIDENCE / "FIXTURE-MANIFEST.json")["sha256"],
            "kernel_or_security_settings_change": False, "network_policy_change": False,
            "loopback_exemptions_change": False, "role_launches": mode == "exercise",
            "allowed_writes": [str(ROOT), str(output)],
            "profiles": [f"Kammi.RP02.Synthetic.20261021.v4.{role}" for role in
                         ("collector", "signer", "verifier", "consumer")],
            "fresh_nonproduction_signing_key": mode == "setup",
            "parent_mechanism_seal": SOURCE_SCOPE,
            "max_processes": 16, "outer_memory_bytes": 8589934592,
            "job_memory_bytes": 134217728, "role_cpu_rate": 2000,
            "role_cpu_seconds": 5, "role_wall_ms": 15000,
            "resource_and_role_access": mode == "exercise"}
    })
    operation["operation_limits"]["build_predecessor"] = build_predecessor
    save(operation_path, operation)
    print(json.dumps({"mode": mode, "source_count": len(sources), "output_count": len(operation["expected_outputs"]),
                      "operation": str(operation_path)}, sort_keys=True))


if __name__ == "__main__":
    main()
