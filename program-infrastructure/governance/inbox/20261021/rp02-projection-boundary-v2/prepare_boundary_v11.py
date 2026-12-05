"""Prepare one exact RP02 synthetic boundary stage; never execute the stage."""
from __future__ import annotations

import hashlib
import importlib.util
import json
import os
import sys
from pathlib import Path

REPO = Path(r"C:\code land\clean-rust")
GOV = REPO / "program-infrastructure/governance"
INBOX = GOV / "inbox/20261021/rp02-projection-boundary-v2"
HERE = GOV / "rp02_projection_test_stage_v1"
ENGINEERING = GOV / "rp02_projection_engineering_v4"
REGISTRAR = INBOX / "register_boundary_v11.py"
PREPARER = INBOX / "prepare_boundary_v11.py"
DISPATCH = HERE / "dispatch_guard_v20.py"
RUNNER = HERE / "boundary_stage_v11.py"
ALIAS = HERE / "manifest_alias_compat_v3.py"
RUNTIME_BINDING = GOV / "rp02_projection_boundary_v2/python_runtime_binding_v4.py"
PREVIOUS_RUNTIME_PLAN = GOV / "inbox/20261020/rp02-projection-engineering-v1/RUNTIME-PLAN-v1.json"
INTERMEDIATE_RUNTIME_PLAN = INBOX / "RUNTIME-PLAN-v2.json"
RUNTIME_PLAN = INBOX / "RUNTIME-PLAN-v3.json"
RUNTIME_PLAN_PROVENANCE = INBOX / "RUNTIME-PLAN-REFRESH-PROVENANCE-v1.json"
RUNTIME_MANIFEST = INBOX / "PYTHON-RUNTIME-CLOSURE-v4.json"
SOURCE_CLOSURE = INBOX / "RUST-V3-SOURCE-CLOSURE-v7.json"
SOURCE_SNAPSHOT = INBOX / "RUST-V3-SOURCE-SNAPSHOT-v7.zip"
SOURCE_CLOSURE_PROVENANCE = INBOX / "RUST-V3-SOURCE-CLOSURE-REFRESH-v1.json"
SOURCE_CLOSURE_REFRESHER = INBOX / "refresh_root_source_closure_v7.py"
BINARY_BUILD_CLOSURE = INBOX / "RUST-V3-SOURCE-CLOSURE-v6.json"
BINARY_BUILD_SNAPSHOT = INBOX / "RUST-V3-SOURCE-SNAPSHOT-v6.zip"
BUILD_OPERATION = INBOX / "RUST-V3-BUILD-OPERATION-v3.json"
TEST_OPERATION = INBOX / "RUST-V3-TEST-OPERATION-v9.json"
TEST_REGISTRATION = INBOX / "rust-v3-test-v9"
TEST_OUTPUT = Path(r"C:\rp02-v3-test-evidence-20261021-v9")
BUILD_OUTPUT = Path(r"C:\rp02-v3-build-evidence-20261021-v4")
BUILD_REGISTRATION = INBOX / "rust-v3-build-v4"
RESOLVE_OUTPUT = Path(r"C:\rp02-v3-resolve-evidence-20261021-v3")
BASE_DISPATCH = GOV / "rp02_projection_engineering_v3/rp02_local_dispatch_guard_v3.py"
STAGE_REGISTRAR = GOV / "rp02_projection_engineering_v1/register_stage.py"
BINARY_CONTRACT = GOV / "rp02_projection_boundary_v2/binary_manifest_contract_v1.py"
FIXTURE_ROOT = Path(r"C:\rp02-v3-fixtures-20261021-v11")
FIXTURE_OUTPUT = Path(r"C:\rp02-v3-fixture-evidence-20261021-v11")
BOUNDARY_ROOT = Path(r"C:\rp02-synthetic-20261021-v11")
SETUP_OUTPUT = Path(r"C:\rp02-v3-boundary-setup-evidence-20261021-v11")
EXERCISE_OUTPUT = Path(r"C:\rp02-v3-boundary-exercise-evidence-20261021-v11")
V1_OPERATION = INBOX / "FIXTURES-OPERATION-v1.json"
V1_PIN = INBOX / "FIXTURES-OPERATION-PIN-v1.json"
V1_REFUSAL = INBOX / "FIXTURES-PREFLIGHT-REFUSAL-v1.json"
V2_OPERATION = INBOX / "FIXTURES-OPERATION-v2.json"
V2_PIN = INBOX / "FIXTURES-OPERATION-PIN-v2.json"
V2_REFUSAL = INBOX / "FIXTURES-PREFLIGHT-REFUSAL-v2.json"
V3_OPERATION = INBOX / "FIXTURES-OPERATION-v3.json"
V3_PIN = INBOX / "FIXTURES-OPERATION-PIN-v3.json"
V3_INTERRUPTION = INBOX / "FIXTURES-AUTHORIZATION-INTERRUPTION-v3.json"
V3_REGISTRATION = INBOX / "rust-v3-fixture-v3"
V3_REGISTRATION_FILES = (V3_REGISTRATION / "CHIEF-EXACT-SCOPE.json",
                          V3_REGISTRATION / "EXECUTION-SPEC.json")
V4_OPERATION = INBOX / "FIXTURES-OPERATION-v4.json"
V4_PIN = INBOX / "FIXTURES-OPERATION-PIN-v4.json"
V4_INTERRUPTION = INBOX / "FIXTURES-REGISTRATION-INTERRUPTION-v4.json"
V4_REGISTRATION = INBOX / "rust-v3-fixture-v4"
V4_REGISTRATION_FILES = (V4_REGISTRATION / "CHIEF-EXACT-SCOPE.json",
                          V4_REGISTRATION / "EXECUTION-SPEC.json")
V5_OPERATION = INBOX / "FIXTURES-OPERATION-v5.json"
V5_PIN = INBOX / "FIXTURES-OPERATION-PIN-v5.json"
V5_REFUSAL = INBOX / "FIXTURES-PREFLIGHT-REFUSAL-v5.json"
V5_SUPPLEMENT = INBOX / "FIXTURES-PREFLIGHT-REFUSAL-v5-SUPPLEMENT-v1.json"
V5_REGISTRATION = INBOX / "rust-v3-fixture-v5"
V6_OPERATION = INBOX / "FIXTURES-OPERATION-v6.json"
V6_PIN = INBOX / "FIXTURES-OPERATION-PIN-v6.json"
V6_REFUSAL = INBOX / "FIXTURES-PREFLIGHT-REFUSAL-v6.json"
V6_REGISTRATION = INBOX / "rust-v3-fixture-v6"
V7_OPERATION = INBOX / "FIXTURES-OPERATION-v7.json"
V7_PIN = INBOX / "FIXTURES-OPERATION-PIN-v7.json"
V7_REFUSAL = INBOX / "FIXTURES-PREFLIGHT-REFUSAL-v7.json"
V7_REGISTRATION = INBOX / "rust-v3-fixture-v7"
V7_FIXTURE_ROOT = Path(r"C:\rp02-v3-fixtures-20261021-v7")
V8_OPERATION = INBOX / "FIXTURES-OPERATION-v8.json"
V8_PIN = INBOX / "FIXTURES-OPERATION-PIN-v8.json"
V8_REFUSAL = INBOX / "FIXTURES-PREFLIGHT-REFUSAL-v8.json"
V8_REGISTRATION = INBOX / "rust-v3-fixture-v8"
V8_FIXTURE_ROOT = Path(r"C:\rp02-v3-fixtures-20261021-v8")
V9_FIXTURE_REGISTRATION = INBOX / "rust-v3-fixture-v9"
V9_FIXTURE_OPERATION = INBOX / "FIXTURES-OPERATION-v9.json"
V9_FIXTURE_PIN = INBOX / "FIXTURES-OPERATION-PIN-v9.json"
V9_FIXTURE_REFUSAL = INBOX / "FIXTURES-PREFLIGHT-REFUSAL-v9.json"
V9_EXECUTION_DIAGNOSTIC = INBOX / "FIXTURES-EXECUTION-DIAGNOSTIC-v9.json"
V9_DIAGNOSTIC_SUPPLEMENT = INBOX / "FIXTURES-EXECUTION-DIAGNOSTIC-v9-SUPPLEMENT-v1.json"
V10_OPERATION = INBOX / "FIXTURES-OPERATION-v10.json"
V10_PIN = INBOX / "FIXTURES-OPERATION-PIN-v10.json"
V10_REFUSAL = INBOX / "FIXTURES-PREFLIGHT-REFUSAL-v10.json"
V10_REGISTRATION = INBOX / "rust-v3-fixture-v10"
PRIOR_ATTEMPT_PATHS = (V1_OPERATION, V1_PIN, V1_REFUSAL,
                       V2_OPERATION, V2_PIN, V2_REFUSAL,
                       V3_OPERATION, V3_PIN, V3_INTERRUPTION,
                       *V3_REGISTRATION_FILES, V4_OPERATION, V4_PIN,
                       V4_INTERRUPTION, *V4_REGISTRATION_FILES,
                       V5_OPERATION, V5_PIN, V5_REFUSAL, V5_SUPPLEMENT,
                       V6_OPERATION, V6_PIN, V6_REFUSAL,
                       V7_OPERATION, V7_PIN, V7_REFUSAL,
                       V8_OPERATION, V8_PIN, V8_REFUSAL,
                       V9_FIXTURE_OPERATION, V9_FIXTURE_PIN, V9_FIXTURE_REFUSAL,
                       V9_EXECUTION_DIAGNOSTIC, V9_DIAGNOSTIC_SUPPLEMENT,
                       V10_OPERATION, V10_PIN, V10_REFUSAL,
                       HERE / "dispatch_guard_v19.py", HERE / "boundary_stage_v10.py",
                       INBOX / "prepare_boundary_v10.py", INBOX / "register_boundary_v10.py")
EXPECTED_TEST_OPERATION = "17383d2d41fbf7c3f84b2bd65188af8bf772f01f7ca95e4985ab0dd0fff2d7a0"
CHIEF_SCOPE = {
    "run_id": "chief.rp02.metadata-projection.synthetic.v1",
    "actor_id": "chief-rp02-engineering-v1",
    "resource_id": "cpu.library.local.rp02-synthetic.v1",
    "required_actions": ["bind_spec", "authorize_stage", "acquire_lease", "execute_local"],
}

STAGE_FILES = {
    "fixtures": ("RP02_SYNTHETIC_RUST_V3_FIXTURE_V11", "rp02.synthetic.rust-v3-fixture.v11",
                 "chief-rp02-rust-v3-fixture-20261021-v11", "rust-v3-fixture-v11", FIXTURE_OUTPUT),
    "setup": ("RP02_SYNTHETIC_RUST_V3_BOUNDARY_SETUP_V11", "rp02.synthetic.rust-v3-boundary-setup.v11",
              "chief-rp02-rust-v3-boundary-setup-20261021-v11", "rust-v3-boundary-setup-v11", SETUP_OUTPUT),
    "exercise": ("RP02_SYNTHETIC_RUST_V3_BOUNDARY_EXERCISE_V11", "rp02.synthetic.rust-v3-boundary-exercise.v11",
                 "chief-rp02-rust-v3-boundary-exercise-20261021-v11", "rust-v3-boundary-exercise-v11", EXERCISE_OUTPUT),
}


def require(ok: bool, code: str) -> None:
    if not ok:
        raise RuntimeError(code)


def no_reparse(path: Path) -> None:
    absolute = path.absolute()
    current = Path(absolute.anchor)
    for part in absolute.parts[1:]:
        current /= part
        try:
            info = current.lstat()
        except FileNotFoundError:
            break
        require(not current.is_symlink() and not (getattr(info, "st_file_attributes", 0) & 0x400),
                "REPARSE_PATH_REFUSED")


def file_id(path: Path) -> dict:
    absolute = path.absolute()
    no_reparse(absolute)
    resolved = absolute.resolve(strict=True)
    require(resolved == absolute, "PATH_ALIAS_REFUSED")
    with resolved.open("rb") as stream:
        digest = hashlib.file_digest(stream, "sha256").hexdigest()
    return {"path": str(resolved), "bytes": resolved.stat().st_size, "sha256": "sha256:" + digest}


def strict(path: Path):
    def pairs(items):
        result = {}
        for key, value in items:
            require(key not in result, "DUPLICATE_JSON_KEY")
            result[key] = value
        return result
    return json.loads(path.read_bytes(), object_pairs_hook=pairs,
                      parse_constant=lambda _: (_ for _ in ()).throw(RuntimeError("NONFINITE_JSON")))


def canonical(value) -> bytes:
    return json.dumps(value, sort_keys=True, separators=(",", ":"), ensure_ascii=False,
                      allow_nan=False).encode("utf-8")


def load_module(name: str, path: Path):
    spec = importlib.util.spec_from_file_location(name, path.resolve(strict=True))
    require(spec is not None and spec.loader is not None, "DISPATCH_UNAVAILABLE")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def tree(root: Path, excluded: set[str] | None = None) -> list[Path]:
    no_reparse(root)
    omitted = excluded or {".git", "target", "__pycache__"}
    found = []
    for current, directories, names in os.walk(root, followlinks=False):
        base = Path(current)
        keep = []
        for name in sorted(directories):
            child = base / name
            no_reparse(child)
            if name not in omitted:
                keep.append(name)
        directories[:] = keep
        for name in sorted(names):
            child = base / name
            no_reparse(child)
            require(child.is_file(), "NONFILE_TREE_MEMBER")
            found.append(child.resolve(strict=True))
    return sorted(found, key=lambda item: str(item).casefold())


def add(sources: dict[str, dict], path: Path) -> None:
    row = file_id(path)
    key = row["path"].casefold()
    require(key not in sources or sources[key] == row, "DUPLICATE_SOURCE_IDENTITY")
    sources[key] = row


def verify_v9() -> tuple[dict, dict, list[dict]]:
    raw = TEST_OPERATION.read_bytes()
    require(hashlib.sha256(raw).hexdigest() == EXPECTED_TEST_OPERATION, "V9_OPERATION_IDENTITY")
    operation = strict(TEST_OPERATION)
    require(operation.get("stage_id") == "RP02_SYNTHETIC_RUST_V3_TEST_V9"
            and operation.get("synthetic_only") is True
            and operation.get("historical_access") is False
            and operation.get("model_execution") is False, "V9_SCOPE")
    run = strict(TEST_OUTPUT / "RUN-RECEIPT.json")
    inventory = strict(TEST_OUTPUT / "FILE-INVENTORY.json")
    custody = strict(TEST_REGISTRATION / "CHIEF-CUSTODY-CHECK.json")
    result = strict(TEST_REGISTRATION / "worker-receipts/RESULT.json")
    finish = strict(TEST_REGISTRATION / "worker-receipts/FINISH.json")
    require(run.get("code") == "COMPLETE" and run.get("mode") == "test"
            and run.get("synthetic_only") is True and run.get("historical_access") is False,
            "V9_RUN_NOT_COMPLETE")
    require(custody.get("schema") == "RP02_SYNTHETIC_STAGE_CUSTODY_CHECK_V1"
            and custody.get("historical_access") is False and custody.get("model_execution") is False,
            "V9_CUSTODY_SCHEMA")
    require(custody.get("original_outputs_verified") is True and custody.get("exact_inventory") is True
            and custody.get("released_fence_invalid") is True, "V9_CUSTODY_NOT_CLOSED")
    require(result.get("status") == "OUTPUTS_REGISTERED" and result.get("exit_code") == 0
            and result.get("stage_id") == operation["stage_id"]
            and result.get("attempt_id") == operation["attempt_id"]
            and finish.get("outcome") == "COMPLETE", "V9_ATTEMPT_NOT_COMPLETE")
    sources = [file_id(Path(value)) for value in operation["source_files"]]
    require(len({row["path"].casefold() for row in sources}) == len(sources), "V9_SOURCE_DUPLICATE")
    output_rows = inventory.get("files")
    require(inventory.get("schema") == "RP02_RUST_V2_INVENTORY_V1"
            and inventory.get("inventory_excludes_self") is True and isinstance(output_rows, list),
            "V9_OUTPUT_INVENTORY_SCHEMA")
    expected_outputs = set(operation["expected_outputs"]) - {"FILE-INVENTORY.json"}
    actual_rows = {}
    for row in output_rows:
        require(isinstance(row, dict) and set(row) == {"path", "bytes", "sha256"},
                "V9_OUTPUT_ROW_SCHEMA")
        path = Path(row["path"])
        require(file_id(path) == row, "V9_OUTPUT_BYTE_IDENTITY")
        relative = path.relative_to(TEST_OUTPUT.resolve(strict=True)).as_posix()
        require(relative not in actual_rows, "V9_OUTPUT_DUPLICATE")
        actual_rows[relative] = row
    actual_names = {path.relative_to(TEST_OUTPUT.resolve(strict=True)).as_posix()
                    for path in tree(TEST_OUTPUT, set())}
    require(set(actual_rows) == expected_outputs
            and actual_names == expected_outputs | {"FILE-INVENTORY.json"}, "V9_OUTPUT_MEMBERSHIP")
    require(set(custody.get("result", {}).get("outputs", {})) == set(operation["expected_outputs"]),
            "V9_REGISTERED_OUTPUT_MEMBERSHIP")
    for name, row in actual_rows.items():
        registered = custody["result"]["outputs"].get(name)
        require(isinstance(registered, dict) and registered.get("artifact_id") == row["sha256"]
                and registered.get("bytes") == row["bytes"], "V9_LIBRARY_OUTPUT_BINDING")
    lib_stdout = (TEST_OUTPUT / "test-lib.stdout.txt").read_text(encoding="utf-8")
    integration_stdout = (TEST_OUTPUT / "test-integration.stdout.txt").read_text(encoding="utf-8")
    require("test result: ok. 9 passed" in lib_stdout
            and "test result: ok. 15 passed" in integration_stdout, "V9_TEST_SUMMARY_NOT_PASS")
    return operation, {"run": run, "inventory": inventory, "custody": custody,
                       "result": result, "finish": finish}, sources


def verify_v3_interruption() -> None:
    receipt = strict(V3_INTERRUPTION)
    operation_identity = file_id(V3_OPERATION)
    pin = strict(V3_PIN)
    require(pin == {"schema": "RP02_CHIEF_EXACT_OPERATION_PIN_V1", "mode": "fixtures",
                    "operation": str(V3_OPERATION), "bytes": operation_identity["bytes"],
                    "sha256": operation_identity["sha256"]}, "V3_OPERATION_PIN")
    require({path.resolve(strict=True).as_posix().casefold() for path in tree(V3_REGISTRATION)}
            == {path.resolve(strict=True).as_posix().casefold() for path in V3_REGISTRATION_FILES},
            "V3_REGISTRATION_MEMBERSHIP")
    require(receipt.get("schema") == "RP02_SYNTHETIC_STAGE_AUTHORIZATION_INTERRUPTION_V1"
            and receipt.get("stage_id") == "RP02_SYNTHETIC_RUST_V3_FIXTURE_V3"
            and receipt.get("attempt_id") == "rp02.synthetic.rust-v3-fixture.v3"
            and receipt.get("operation") == operation_identity
            and receipt.get("disposition") == "PRESERVED_INTERRUPTION_DO_NOT_RESUME_AS_SAME_ATTEMPT",
            "V3_INTERRUPTION_IDENTITY")
    expected = [file_id(path) for path in V3_REGISTRATION_FILES]
    require(receipt.get("registration_artifacts") == expected, "V3_INTERRUPTION_REGISTRATION_IDENTITY")
    observed = receipt.get("observed_state", {})
    require(observed.get("authorization_conferred") is False
            and observed.get("active_lease_resources") == []
            and observed.get("worker_request_present") is False
            and observed.get("output_root_present") is False
            and observed.get("fixture_root_present") is False
            and receipt.get("stage_authorization_conferred") is False
            and receipt.get("resource_lease_active") is False
            and receipt.get("worker_execution_started") is False
            and receipt.get("fixture_generation_started") is False,
            "V3_INTERRUPTION_NOT_CLOSED")


def verify_v4_interruption() -> None:
    receipt = strict(V4_INTERRUPTION)
    operation_identity = file_id(V4_OPERATION)
    pin = strict(V4_PIN)
    require(pin == {"schema": "RP02_CHIEF_EXACT_OPERATION_PIN_V1", "mode": "fixtures",
                    "operation": str(V4_OPERATION), "bytes": operation_identity["bytes"],
                    "sha256": operation_identity["sha256"]}, "V4_OPERATION_PIN")
    expected_tree = {path.resolve(strict=True).as_posix().casefold() for path in V4_REGISTRATION_FILES}
    require({path.resolve(strict=True).as_posix().casefold() for path in tree(V4_REGISTRATION)}
            == expected_tree, "V4_REGISTRATION_MEMBERSHIP")
    expected_registration = [file_id(path) for path in V4_REGISTRATION_FILES]
    require(receipt.get("schema") == "RP02_SYNTHETIC_STAGE_REGISTRATION_INTERRUPTION_V1"
            and receipt.get("stage_id") == "RP02_SYNTHETIC_RUST_V3_FIXTURE_V4"
            and receipt.get("attempt_id") == "rp02.synthetic.rust-v3-fixture.v4"
            and receipt.get("operation") == operation_identity
            and receipt.get("operation_pin") == file_id(V4_PIN)
            and receipt.get("registration_tree") == expected_registration,
            "V4_INTERRUPTION_IDENTITY")
    require("NO SYNTHETIC FIXTURE EXECUTION" in receipt.get("classification", "")
            and receipt.get("fixture_root_exists") is False
            and receipt.get("output_root_exists") is False
            and receipt.get("lease") == "NO_ACTIVE_LEASE_OBSERVED"
            and receipt.get("worker_execution", "").startswith("NOT_STARTED:")
            and "NOT_ISSUED_BY_THIS_REGISTRAR_ATTEMPT" in receipt.get("stage_authorization", ""),
            "V4_INTERRUPTION_NOT_CLOSED")


def verify_v5_preflight_refusal() -> None:
    operation = strict(V5_OPERATION)
    pin = strict(V5_PIN)
    refusal = strict(V5_REFUSAL)
    supplement = strict(V5_SUPPLEMENT)
    operation_id = file_id(V5_OPERATION)
    require(pin == {"schema": "RP02_CHIEF_EXACT_OPERATION_PIN_V1", "mode": "fixtures",
                    "operation": str(V5_OPERATION), "bytes": operation_id["bytes"],
                    "sha256": operation_id["sha256"]}, "V5_OPERATION_PIN")
    expected_registrar = next(row for row in operation["operation_limits"]["implementation_source_identities"]
                              if row["path"].casefold().endswith("register_boundary_v5.py"))
    require(refusal.get("schema") == "RP02_SYNTHETIC_STAGE_PREFLIGHT_REFUSAL_V1"
            and refusal.get("stage_id") == operation["stage_id"]
            and refusal.get("attempt_id") == operation["attempt_id"]
            and refusal.get("operation") == operation_id
            and refusal.get("operation_pin") == file_id(V5_PIN)
            and refusal.get("mode") == "check-only"
            and refusal.get("phase") == "implementation_and_prior_attempt_binding"
            and refusal.get("error") == "V3_INTERRUPTED_REGISTRATION_MEMBERSHIP"
            and refusal.get("library_calls_made") is False
            and refusal.get("stage_authorization_issued") is False
            and refusal.get("resource_lease_acquired") is False
            and refusal.get("worker_request_created") is False
            and refusal.get("output_root_created") is False
            and refusal.get("fixture_root_created") is False,
            "V5_PREFLIGHT_REFUSAL_IDENTITY")
    require(supplement.get("schema") == "RP02_SYNTHETIC_PREFLIGHT_REFUSAL_SUPPLEMENT_V1"
            and supplement.get("prior_receipt") == file_id(V5_REFUSAL)
            and supplement.get("operation") == operation_id
            and supplement.get("operation_pin") == file_id(V5_PIN)
            and supplement.get("checked_registrar_identity") == expected_registrar
            and supplement.get("original_refusal_preserved") is True
            and supplement.get("library_calls_made") is False,
            "V5_PREFLIGHT_SUPPLEMENT_IDENTITY")
    require(not V5_REGISTRATION.exists() and not V5_REGISTRATION.is_symlink()
            and not Path(operation["output_root"]).exists()
            and not Path(operation["output_root"]).is_symlink()
            and not FIXTURE_ROOT.with_name(FIXTURE_ROOT.name.replace("v9", "v5")).exists(),
            "V5_REFUSAL_HAS_NO_EXECUTION_OUTPUTS")


def verify_v6_preflight_refusal() -> None:
    operation = strict(V6_OPERATION)
    refusal = strict(V6_REFUSAL)
    operation_id = file_id(V6_OPERATION)
    pin = strict(V6_PIN)
    require(pin == {"schema": "RP02_CHIEF_EXACT_OPERATION_PIN_V1", "mode": "fixtures",
                    "operation": str(V6_OPERATION), "bytes": operation_id["bytes"],
                    "sha256": operation_id["sha256"]}, "V6_OPERATION_PIN")
    registrar_identity = next(row for row in operation["operation_limits"]["implementation_source_identities"]
                              if row["path"].casefold().endswith("register_boundary_v6.py"))
    require(refusal.get("schema") == "RP02_SYNTHETIC_STAGE_PREFLIGHT_REFUSAL_V1"
            and refusal.get("operation") == operation_id
            and refusal.get("operation_pin") == file_id(V6_PIN)
            and refusal.get("registrar_identity") == registrar_identity
            and refusal.get("phase") == "stage_dependencies_and_runtime"
            and refusal.get("error") == "PYTHON_RUNTIME_CLOSURE_SOURCE_SET_MISMATCH"
            and refusal.get("library_calls_made") is False
            and refusal.get("stage_authorization_issued") is False
            and refusal.get("resource_lease_acquired") is False
            and refusal.get("worker_request_created") is False
            and refusal.get("output_root_created") is False
            and refusal.get("fixture_root_created") is False,
            "V6_PREFLIGHT_REFUSAL_IDENTITY")
    require(not V6_REGISTRATION.exists() and not V6_REGISTRATION.is_symlink()
            and not Path(operation["output_root"]).exists()
            and not Path(operation["output_root"]).is_symlink(),
            "V6_REFUSAL_HAS_NO_EXECUTION_OUTPUTS")


def verify_v7_preflight_refusal() -> None:
    operation = strict(V7_OPERATION)
    refusal = strict(V7_REFUSAL)
    operation_id = file_id(V7_OPERATION)
    pin = strict(V7_PIN)
    require(pin == {"schema": "RP02_CHIEF_EXACT_OPERATION_PIN_V1", "mode": "fixtures",
                    "operation": str(V7_OPERATION), "bytes": operation_id["bytes"],
                    "sha256": operation_id["sha256"]}, "V7_OPERATION_PIN")
    registrar_identity = next(row for row in operation["operation_limits"]["implementation_source_identities"]
                              if row["path"].casefold().endswith("register_boundary_v7.py"))
    require(refusal.get("schema") == "RP02_SYNTHETIC_STAGE_PREFLIGHT_REFUSAL_V1"
            and refusal.get("operation") == operation_id
            and refusal.get("operation_pin") == file_id(V7_PIN)
            and refusal.get("registrar_identity") == registrar_identity
            and refusal.get("mode") == "check-only"
            and refusal.get("phase") == "complete_source_closure"
            and refusal.get("error") == "FileNotFoundError"
            and refusal.get("library_calls_made") is False
            and refusal.get("stage_authorization_issued") is False
            and refusal.get("resource_lease_acquired") is False
            and refusal.get("worker_request_created") is False
            and refusal.get("output_root_created") is False
            and refusal.get("fixture_root_created") is False,
            "V7_PREFLIGHT_REFUSAL_IDENTITY")
    require(not V7_REGISTRATION.exists() and not V7_REGISTRATION.is_symlink()
            and not Path(operation["output_root"]).exists()
            and not Path(operation["output_root"]).is_symlink()
            and not V7_FIXTURE_ROOT.exists() and not V7_FIXTURE_ROOT.is_symlink(),
            "V7_REFUSAL_HAS_NO_EXECUTION_OUTPUTS")


def verify_v8_preflight_refusal() -> None:
    operation = strict(V8_OPERATION)
    refusal = strict(V8_REFUSAL)
    operation_id = file_id(V8_OPERATION)
    pin = strict(V8_PIN)
    require(pin == {"schema": "RP02_CHIEF_EXACT_OPERATION_PIN_V1", "mode": "fixtures",
                    "operation": str(V8_OPERATION), "bytes": operation_id["bytes"],
                    "sha256": operation_id["sha256"]}, "V8_OPERATION_PIN")
    registrar_identity = next(row for row in operation["operation_limits"]["implementation_source_identities"]
                              if row["path"].casefold().endswith("register_boundary_v8.py"))
    require(refusal.get("schema") == "RP02_SYNTHETIC_STAGE_PREFLIGHT_REFUSAL_V1"
            and refusal.get("operation") == operation_id
            and refusal.get("operation_pin") == file_id(V8_PIN)
            and refusal.get("registrar_identity") == registrar_identity
            and refusal.get("mode") == "check-only"
            and refusal.get("phase") == "complete_source_closure"
            and refusal.get("error") == "ValueError"
            and refusal.get("library_calls_made") is False
            and refusal.get("stage_authorization_issued") is False
            and refusal.get("resource_lease_acquired") is False
            and refusal.get("worker_request_created") is False
            and refusal.get("output_root_created") is False
            and refusal.get("fixture_root_created") is False,
            "V8_PREFLIGHT_REFUSAL_IDENTITY")
    require(not V8_REGISTRATION.exists() and not V8_REGISTRATION.is_symlink()
            and not Path(operation["output_root"]).exists()
            and not Path(operation["output_root"]).is_symlink()
            and not V8_FIXTURE_ROOT.exists() and not V8_FIXTURE_ROOT.is_symlink(),
            "V8_REFUSAL_HAS_NO_EXECUTION_OUTPUTS")



def verify_fixture_v9_failure() -> None:
    operation = strict(V9_FIXTURE_OPERATION)
    op_id = file_id(V9_FIXTURE_OPERATION)
    pin = strict(V9_FIXTURE_PIN)
    refusal = strict(V9_FIXTURE_REFUSAL)
    diagnostic = strict(V9_EXECUTION_DIAGNOSTIC)
    supplement = strict(V9_DIAGNOSTIC_SUPPLEMENT)
    receipts = V9_FIXTURE_REGISTRATION / "worker-receipts"
    result = strict(receipts / "RESULT.json")
    finish = strict(receipts / "FINISH.json")
    release = strict(receipts / "RELEASE.json")
    require(op_id["sha256"] == "sha256:fa77be66d435a56722082153809d325929ab21119458c43e539da8897aa03a3f"
            and operation.get("stage_id") == "RP02_SYNTHETIC_RUST_V3_FIXTURE_V9"
            and operation.get("synthetic_only") is True and operation.get("historical_access") is False
            and operation.get("model_execution") is False, "V9_OPERATION_IDENTITY")
    require(pin == {"schema": "RP02_CHIEF_EXACT_OPERATION_PIN_V1", "mode": "fixtures",
                    "operation": str(V9_FIXTURE_OPERATION), "bytes": op_id["bytes"],
                    "sha256": op_id["sha256"]}, "V9_OPERATION_PIN")
    require(refusal.get("operation") == op_id and refusal.get("mode") == "check-only"
            and refusal.get("error") == "TARGET_CACHE_NOT_DIRECTORY"
            and refusal.get("library_calls_made") is False
            and refusal.get("stage_authorization_issued") is False
            and refusal.get("resource_lease_acquired") is False
            and refusal.get("worker_request_created") is False, "V9_REFUSAL_CUSTODY")
    require(diagnostic.get("schema") == "RP02_SYNTHETIC_STAGE_FAILURE_DIAGNOSTIC_V1"
            and supplement.get("schema") == "RP02_SYNTHETIC_STAGE_FAILURE_DIAGNOSTIC_SUPPLEMENT_V1"
            and supplement.get("prior_diagnostic") == file_id(V9_EXECUTION_DIAGNOSTIC)
            and supplement.get("corrected_cause") == "OUTPUT_ROOT_UNAVAILABLE_GUARD_PREVENTED_STAGE_BODY"
            and supplement.get("retry_authorized_under_v9_identity") is False, "V9_DIAGNOSTIC_CUSTODY")
    require(result.get("status") == "STOPPED" and result.get("exit_code") == 2
            and result.get("outputs") == {} and finish.get("outcome") == "STOPPED"
            and isinstance(release.get("event_id"), str), "V9_RESULT_CUSTODY")
    require((receipts / "stdout.log").read_bytes() == b""
            and (receipts / "stderr.log").read_bytes() == b"BOUNDARY_STAGE_REFUSED\r\n",
            "V9_LOG_IDENTITY")
    require(not Path(operation["output_root"]).exists()
            and not Path(r"C:\rp02-v3-fixtures-20261021-v9").exists(), "V9_OUTPUT_ABSENT")


def verify_v10_preflight_refusal() -> None:
    operation = strict(V10_OPERATION)
    op_id = file_id(V10_OPERATION)
    pin = strict(V10_PIN)
    refusal = strict(V10_REFUSAL)
    registrar_identity = next(row for row in operation["operation_limits"]["implementation_source_identities"]
                              if row["path"].casefold().endswith("register_boundary_v10.py"))
    require(op_id["sha256"] == "sha256:0426aff174deaff229cd47e5057af507141efbe362305b74a3cfa50405bfc57c"
            and operation.get("stage_id") == "RP02_SYNTHETIC_RUST_V3_FIXTURE_V10"
            and pin == {"schema":"RP02_CHIEF_EXACT_OPERATION_PIN_V1","mode":"fixtures","operation":str(V10_OPERATION),"bytes":op_id["bytes"],"sha256":op_id["sha256"]}
            and refusal.get("schema") == "RP02_SYNTHETIC_STAGE_PREFLIGHT_REFUSAL_V1"
            and refusal.get("operation") == op_id and refusal.get("operation_pin") == file_id(V10_PIN)
            and refusal.get("registrar_identity") == registrar_identity and refusal.get("mode") == "check-only"
            and refusal.get("phase") == "operation_and_pin" and refusal.get("error") == "UnboundLocalError"
            and refusal.get("library_calls_made") is False and refusal.get("stage_authorization_issued") is False
            and refusal.get("resource_lease_acquired") is False and refusal.get("worker_request_created") is False
            and refusal.get("output_root_created") is False and refusal.get("fixture_root_created") is False,
            "V10_PREFLIGHT_REFUSAL_IDENTITY")
    require(not V10_REGISTRATION.exists() and not Path(operation["output_root"]).exists()
            and not Path(r"C:\rp02-v3-fixtures-20261021-v10").exists(), "V10_REFUSAL_LEFT_OUTPUTS")

def verify_source_closure_refresh() -> None:
    closure = strict(SOURCE_CLOSURE)
    provenance = strict(SOURCE_CLOSURE_PROVENANCE)
    added = provenance.get("added_source_members")
    expected_added = file_id(RUNTIME_BINDING)
    require(closure.get("schema") == "RP02_ROOT_SOURCE_CLOSURE_V2"
            and len(closure.get("roots", [])) == 8
            and provenance.get("schema") == "RP02_ROOT_SOURCE_CLOSURE_REFRESH_V1"
            and provenance.get("prior_closure") == file_id(BINARY_BUILD_CLOSURE)
            and provenance.get("prior_snapshot") == file_id(BINARY_BUILD_SNAPSHOT)
            and provenance.get("current_closure") == file_id(SOURCE_CLOSURE)
            and provenance.get("current_snapshot") == file_id(SOURCE_SNAPSHOT)
            and provenance.get("binary_build_source_closure") == file_id(BINARY_BUILD_CLOSURE)
            and provenance.get("root_count") == 8
            and provenance.get("current_source_count") == 78
            and added == [expected_added]
            and provenance.get("removed_source_member_count") == 0
            and provenance.get("synthetic_only") is True
            and provenance.get("historical_access") is False
            and provenance.get("model_execution") is False,
            "SOURCE_CLOSURE_REFRESH_BINDING")


def expected_stage(mode: str, dispatch) -> dict:
    stage_id, attempt_id, request_prefix, folder, output = STAGE_FILES[mode]
    registration = INBOX / folder
    require(not registration.exists() and not registration.is_symlink(), "REGISTRATION_SLOT_NOT_ABSENT")
    require(not output.exists() and not output.is_symlink(), "OUTPUT_SLOT_NOT_ABSENT")
    expected = {"stage_id": stage_id, "attempt_id": attempt_id, "request_prefix": request_prefix,
                "registration_root": registration, "output_root": output, "runner": RUNNER}
    actual = dispatch.STAGES[mode]
    require(all(actual.get(key) == value for key, value in expected.items()), "DISPATCH_BINDING_MISMATCH")
    if mode == "fixtures":
        require(not FIXTURE_ROOT.exists() and not FIXTURE_ROOT.is_symlink(), "FIXTURE_ROOT_NOT_ABSENT")
    elif mode == "setup":
        require(FIXTURE_ROOT.is_dir() and not BOUNDARY_ROOT.exists() and not BOUNDARY_ROOT.is_symlink(),
                "BOUNDARY_SETUP_PREREQUISITE")
    else:
        require(BOUNDARY_ROOT.is_dir() and (SETUP_OUTPUT / "SETUP-RECEIPT.json").is_file(),
                "BOUNDARY_EXERCISE_PREREQUISITE")
    return expected


def create_exercise_bindings() -> None:
    setup_path = SETUP_OUTPUT / "SETUP-RECEIPT.json"
    setup_raw = setup_path.read_bytes()
    setup = strict(setup_path)
    setup_id = "sha256:" + hashlib.sha256(setup_raw).hexdigest()
    require(setup.get("schema") == "RP02_SYNTHETIC_WINDOWS_SETUP_V1"
            and setup.get("synthetic_root") == str(BOUNDARY_ROOT)
            and setup.get("setup_only_no_process_launches") is True
            and setup.get("loopback_exemptions_absent") is True, "SETUP_BINDING_SOURCE")
    paths = (INBOX / "BOUNDARY-EXERCISE-SCOPE-v11.json",
             INBOX / "BOUNDARY-EXERCISE-BINDING-v11.json",
             INBOX / "SYNTHETIC-EXERCISE-TRANSPORT-v11.json")
    require(all(not path.exists() and not path.is_symlink() for path in paths),
            "EXERCISE_BINDING_CREATE_ONLY")
    scope_body = {
        "schema": "RP02_SYNTHETIC_BOUNDARY_EXERCISE_SCOPE_V1",
        "synthetic_root": str(BOUNDARY_ROOT),
        "setup_id": setup_id,
        "fixture_manifest_sha256": file_id(FIXTURE_OUTPUT / "FIXTURE-MANIFEST.json")["sha256"],
        "binary_manifest_sha256": file_id(BUILD_OUTPUT / "BINARY-MANIFEST.json")["sha256"],
        "runtime_allowlist_sha256": setup["runtime_allowlist_sha256"],
        "dependency_closure_sha256": file_id(RESOLVE_OUTPUT / "DEPENDENCY-CLOSURE.json")["sha256"],
        "source_closure_sha256": file_id(SOURCE_CLOSURE)["sha256"],
        "principals": ["collector", "signer", "verifier", "consumer"],
        "probes": ["source", "candidate-before-verification", "CAS", "private-logs",
                   "admin-credential", "signing-seed", "process-memory", "child-shell",
            "path-traversal", "junction-escape", "IPv4-TCP", "IPv9-TCP", "UDP4", "UDP6"],
        "network_targets": "Inert localhost endpoints only; no external network.",
        "synthetic_only": True,
        "historical_access": False,
        "model_execution": False,
        "resource": "cpu.library.local.rp02-synthetic.v1",
    }
    scope_id = "sha256:" + hashlib.sha256(canonical(scope_body)).hexdigest()
    scope = dict(scope_body, scope_id=scope_id)
    transport = {"schema": "RP02_SYNTHETIC_WINDOWS_EXECUTION_TRANSPORT_V1",
                 "engineering_scope_id": scope_id, "setup_id": setup_id,
                 "synthetic_execution_authorized": True}
    transport_raw = canonical(transport)
    transport_id = "sha256:" + hashlib.sha256(transport_raw).hexdigest()
    binding = {"schema": "RP02_CHIEF_BOUNDARY_EXERCISE_BINDING_V1",
               "synthetic_root": str(BOUNDARY_ROOT), "setup_id": setup_id,
               "transport_file": str(paths[2]), "transport_id": transport_id,
               "engineering_scope_id": scope_id}
    for path, raw in ((paths[0], canonical(scope)), (paths[1], canonical(binding)),
                      (paths[2], transport_raw)):
        with path.open("xb") as stream:
            stream.write(raw)
            stream.flush()
            os.fsync(stream.fileno())
    print(json.dumps({"status": "EXERCISE_BINDINGS_PREPARED",
                      "scope_id": scope_id, "setup_id": setup_id,
                      "transport_id": transport_id, "synthetic_execution_authority": "LIBRARY_GRANT_REQUIRED",
                      "historical_access": False, "model_execution": False}, sort_keys=True))


def main() -> None:
    require(len(sys.argv) == 2 and (sys.argv[1] in STAGE_FILES or sys.argv[1] == "exercise-bindings"),
            "MODE_REQUIRED")
    if sys.argv[1] == "exercise-bindings":
        create_exercise_bindings()
        return
    mode = sys.argv[1]
    dispatch = load_module("rp02_boundary_dispatch_v20_prepare", DISPATCH)
    verify_v3_interruption()
    verify_v4_interruption()
    verify_v5_preflight_refusal()
    verify_v6_preflight_refusal()
    verify_v7_preflight_refusal()
    verify_v8_preflight_refusal()
    verify_fixture_v9_failure()
    verify_v10_preflight_refusal()
    verify_source_closure_refresh()
    binding = expected_stage(mode, dispatch)
    test_op, test_evidence, prior_sources = verify_v9()
    sources: dict[str, dict] = {row["path"].casefold(): row for row in prior_sources}
    add(sources, BUILD_OPERATION)
    add(sources, TEST_OPERATION)
    for path in PRIOR_ATTEMPT_PATHS:
        add(sources, path)
    for path in tree(V3_REGISTRATION):
        add(sources, path)
    for path in tree(V4_REGISTRATION):
        add(sources, path)
    for path in tree(V9_FIXTURE_REGISTRATION):
        add(sources, path)
    for root in (BUILD_OUTPUT, BUILD_REGISTRATION, TEST_OUTPUT, TEST_REGISTRATION):
        for path in tree(root):
            add(sources, path)
    for path in (DISPATCH, RUNNER, ALIAS, REGISTRAR, PREPARER, RUNTIME_BINDING,
                 PREVIOUS_RUNTIME_PLAN, INTERMEDIATE_RUNTIME_PLAN, RUNTIME_PLAN,
                 RUNTIME_PLAN_PROVENANCE, RUNTIME_MANIFEST, SOURCE_CLOSURE,
                 SOURCE_SNAPSHOT, SOURCE_CLOSURE_PROVENANCE, SOURCE_CLOSURE_REFRESHER,
                 BINARY_BUILD_CLOSURE, BINARY_BUILD_SNAPSHOT):
        add(sources, path)
    runtime_plan = strict(RUNTIME_PLAN)
    plan_provenance = strict(RUNTIME_PLAN_PROVENANCE)
    require(runtime_plan.get("schema") == "RP02_CHIEF_PROSPECTIVE_RUNTIME_PLAN_V1"
            and plan_provenance.get("schema") == "RP02_RUNTIME_PLAN_REFRESH_PROVENANCE_V1"
            and plan_provenance.get("prior_plan") == file_id(PREVIOUS_RUNTIME_PLAN)
            and plan_provenance.get("intermediate_plan") == file_id(INTERMEDIATE_RUNTIME_PLAN)
            and plan_provenance.get("current_plan") == file_id(RUNTIME_PLAN)
            and plan_provenance.get("changed_images_from_prior") == 44
            and isinstance(runtime_plan.get("images"), list)
            and 0 < len(runtime_plan["images"]) <= 96, "RUNTIME_PLAN_SCHEMA")
    for row in runtime_plan["images"]:
        actual = file_id(Path(row["path"]))
        require(set(row) == {"path", "bytes", "sha256"}
                and row["path"].casefold() == actual["path"].casefold()
                and row["bytes"] == actual["bytes"] and row["sha256"] == actual["sha256"],
                "RUNTIME_PLAN_IMAGE_CHANGED")
        add(sources, Path(row["path"]))
    if mode in {"setup", "exercise"}:
        for path in tree(FIXTURE_ROOT, set()):
            add(sources, path)
        for path in tree(FIXTURE_OUTPUT):
            add(sources, path)
    if mode == "exercise":
        for path in tree(SETUP_OUTPUT):
            add(sources, path)
        for path in (INBOX / "BOUNDARY-EXERCISE-SCOPE-v11.json",
                     INBOX / "BOUNDARY-EXERCISE-BINDING-v11.json",
                     INBOX / "SYNTHETIC-EXERCISE-TRANSPORT-v11.json"):
            add(sources, path)

    operation_limits = dict(test_op["operation_limits"])
    operation_limits.update({
        "network": False,
        "role_launches": mode == "exercise",
        "role_process_execution": mode == "exercise",
        "binary_manifest": file_id(BUILD_OUTPUT / "BINARY-MANIFEST.json")["sha256"],
        "dependency_closure": file_id(RESOLVE_OUTPUT / "DEPENDENCY-CLOSURE.json")["sha256"],
        "source_closure": file_id(SOURCE_CLOSURE)["sha256"],
        "binary_build_source_closure": file_id(BINARY_BUILD_CLOSURE)["sha256"],
        "runtime_plan": file_id(RUNTIME_PLAN)["sha256"],
        "python_runtime_closure": file_id(RUNTIME_MANIFEST)["sha256"],
        "runtime_image_count": len(runtime_plan["images"]),
        "test_predecessor": {
            "stage_id": test_op["stage_id"], "attempt_id": test_op["attempt_id"],
            "run_receipt": file_id(TEST_OUTPUT / "RUN-RECEIPT.json"),
            "custody_receipt": file_id(TEST_REGISTRATION / "CHIEF-CUSTODY-CHECK.json"),
        },
    })
    implementation_paths = (
        DISPATCH, RUNNER, ALIAS, REGISTRAR, PREPARER, RUNTIME_BINDING,
        PREVIOUS_RUNTIME_PLAN, INTERMEDIATE_RUNTIME_PLAN, RUNTIME_PLAN,
        RUNTIME_PLAN_PROVENANCE, RUNTIME_MANIFEST, SOURCE_CLOSURE,
        SOURCE_SNAPSHOT, SOURCE_CLOSURE_PROVENANCE, SOURCE_CLOSURE_REFRESHER,
        BINARY_BUILD_CLOSURE, BINARY_BUILD_SNAPSHOT,
        BASE_DISPATCH, STAGE_REGISTRAR, BINARY_CONTRACT,
    )
    implementation_identities = [file_id(path) for path in implementation_paths]
    require(all(sources.get(row["path"].casefold()) == row
                for row in implementation_identities), "IMPLEMENTATION_SOURCE_NOT_BOUND")
    operation_limits["implementation_source_identities"] = implementation_identities
    prior_attempt_identities = [file_id(path) for path in PRIOR_ATTEMPT_PATHS]
    require(all(sources.get(row["path"].casefold()) == row
                for row in prior_attempt_identities), "PRIOR_ATTEMPT_SOURCE_NOT_BOUND")
    operation_limits["prior_attempt_artifact_identities"] = prior_attempt_identities
    if mode in {"setup", "exercise"}:
        operation_limits["fixture_manifest"] = file_id(FIXTURE_OUTPUT / "FIXTURE-MANIFEST.json")["sha256"]
    if mode == "exercise":
        scope_path = INBOX / "BOUNDARY-EXERCISE-SCOPE-v11.json"
        scope = strict(scope_path)
        scope_id = scope.get("scope_id")
        require(scope.get("schema") == "RP02_SYNTHETIC_BOUNDARY_EXERCISE_SCOPE_V1"
                and isinstance(scope_id, str) and scope_id.startswith("sha256:"), "SCOPE_IDENTITY")
        operation_limits["engineering_scope_id"] = scope_id
        operation_limits["setup_id"] = file_id(SETUP_OUTPUT / "SETUP-RECEIPT.json")["sha256"]
        operation_limits["transport_id"] = file_id(INBOX / "SYNTHETIC-EXERCISE-TRANSPORT-v11.json")["sha256"]

    runtime = file_id(RUNTIME_MANIFEST)
    runtime_doc = strict(Path(runtime["path"]))
    mode_command = [runtime_doc["executable"]["path"], "-I", "-S", "-B", "-X",
                    f"pycache_prefix={runtime_doc['pycache_prefix']}",
                    str(RUNNER.resolve(strict=True)), mode, str(binding["registration_root"].resolve(strict=False))]
    operation = {
        "schema": "RP02_CHIEF_EXACT_SYNTHETIC_OPERATION_V1",
        "stage_id": binding["stage_id"], "attempt_id": binding["attempt_id"],
        "request_prefix": binding["request_prefix"],
        "registration_root": str(binding["registration_root"]),
        "output_root": str(binding["output_root"]), "command": mode_command,
        "cwd": test_op["cwd"], "expected_outputs": dispatch.expected_outputs(mode),
        "max_output_bytes": 134217728,
        "timeout_seconds": 600 if mode == "exercise" else 240,
        "scope": ("One separately granted synthetic-only v11 " + mode
                  + " stage. It binds the v9 synthetic test PASS, source/runtime closure, six staged binaries, "
                    "fixed Windows runtime image plan, and exact create-only outputs. The exercise launches "
                    "only fresh LPAC roles against synthetic canaries; inert localhost endpoints are the only "
                    "network targets. No historical/protected data, model, external network, or scientific execution."),
        "synthetic_only": True, "historical_access": False, "model_execution": False,
        "source_files": [row["path"] for _, row in sorted(sources.items())],
        "python_runtime_binding": runtime,
        "python_application_import_roots": test_op["python_application_import_roots"],
        "chief_scope": CHIEF_SCOPE, "operation_limits": operation_limits,
    }
    operation["operation_limits"].update({
        "synthetic_only": True, "historical_access": False, "model_execution": False,
        "source_closure": operation_limits["source_closure"],
        "dependency_closure": operation_limits["dependency_closure"],
        "fixture_manifest": operation_limits.get("fixture_manifest"),
        "target_alias_compatibility": (
            "Version 3 adapter: validate the frozen registered manifest against immutable C: staged bytes; "
            "verify G:/D: SUBST mapping and source-path metadata without reading mutable Cargo target bytes."),
    })
    if mode == "fixtures":
        operation["operation_limits"].pop("fixture_manifest", None)
    raw = canonical(operation)
    op_path = INBOX / (mode.upper() + "-OPERATION-v11.json")
    pin_path = INBOX / (mode.upper() + "-OPERATION-PIN-v11.json")
    require(not op_path.exists() and not op_path.is_symlink(), "OPERATION_SLOT_NOT_ABSENT")
    require(not pin_path.exists() and not pin_path.is_symlink(), "PIN_SLOT_NOT_ABSENT")
    with op_path.open("xb") as stream:
        stream.write(raw)
        stream.flush()
        os.fsync(stream.fileno())
    pin = {"schema": "RP02_CHIEF_EXACT_OPERATION_PIN_V1", "mode": mode,
           "operation": str(op_path), "bytes": len(raw),
           "sha256": "sha256:" + hashlib.sha256(raw).hexdigest()}
    with pin_path.open("xb") as stream:
        stream.write(canonical(pin))
        stream.flush()
        os.fsync(stream.fileno())
    print(json.dumps({"status": "PREPARED", "mode": mode, "operation": str(op_path),
                      "operation_sha256": "sha256:" + hashlib.sha256(raw).hexdigest(),
                      "source_count": len(sources), "output_count": len(operation["expected_outputs"]),
                      "synthetic_only": True, "historical_access": False, "model_execution": False},
                     sort_keys=True))


if __name__ == "__main__":
    try:
        main()
    except Exception:
        sys.stderr.write("BOUNDARY_PREPARATION_REFUSED\n")
        raise SystemExit(2)
