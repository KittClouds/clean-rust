"""Preflight and register the exact synthetic V3 build-replay/test attempt."""
from __future__ import annotations

import hashlib
import importlib.util
import json
import sys
from pathlib import Path

REPO = Path(r"C:\code land\clean-rust")
GOV = REPO / "program-infrastructure/governance"
INBOX = GOV / "inbox/20261021/rp02-projection-boundary-v2"
ENGINEERING_V1 = GOV / "rp02_projection_engineering_v1"
STAGE_DIR = GOV / "rp02_projection_test_stage_v1"
DISPATCH_PATH = STAGE_DIR / "dispatch_guard_v9.py"
ALIAS_PATH = STAGE_DIR / "manifest_alias_compat_v1.py"
OPERATION = INBOX / "RUST-V3-TEST-OPERATION-v9.json"
EXPECTED_OPERATION_SHA256 = "17383d2d41fbf7c3f84b2bd65188af8bf772f01f7ca95e4985ab0dd0fff2d7a0"
REGISTRATION = INBOX / "rust-v3-test-v9"
OUTPUT = Path(r"C:\rp02-v3-test-evidence-20261021-v9")
RESOLVE = Path(r"C:\rp02-v3-resolve-evidence-20261021-v3")

sys.path.insert(0, str(ENGINEERING_V1))
import register_stage as registrar  # noqa: E402


def load_module(name: str, path: Path):
    spec = importlib.util.spec_from_file_location(name, path.resolve(strict=True))
    if spec is None or spec.loader is None:
        raise RuntimeError("EXACT_MODULE_UNAVAILABLE")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


dispatch = load_module("rp02_test_dispatch_v7", DISPATCH_PATH)
alias = load_module("rp02_target_alias_compat_v1", ALIAS_PATH)
registrar.dispatch_guard = dispatch
registrar.SOURCE_CLOSURE = INBOX / "RUST-V3-SOURCE-CLOSURE-v6.json"
registrar.SOURCE_SNAPSHOT = INBOX / "RUST-V3-SOURCE-SNAPSHOT-v6.zip"
registrar.SOURCE_ROOTS = dispatch.SOURCE_ROOTS
registrar.BUILD_DEPENDENCY = RESOLVE / "DEPENDENCY-CLOSURE.json"


def require(ok: bool, code: str) -> None:
    registrar.m.require(ok, code)


def install_alias_validator(mapping: dict):
    original = registrar.binary_contract.validate_manifest

    def validate_with_alias(manifest, *, bins_directory, dependency_closure,
                            root_source_closure, digest_file):
        records, _audit = alias.validate_manifest(
            registrar.binary_contract,
            manifest,
            target_mapping=mapping,
            bins_directory=bins_directory,
            dependency_closure=dependency_closure,
            root_source_closure=root_source_closure,
            digest_file=digest_file,
            validator=original,
        )
        return records

    registrar.binary_contract.validate_manifest = validate_with_alias
    return original


def preflight() -> tuple[dict, list[dict]]:
    raw = OPERATION.read_bytes()
    digest = hashlib.sha256(raw).hexdigest()
    require(digest == EXPECTED_OPERATION_SHA256, "OPERATION_IDENTITY_CHANGED")
    operation = registrar.m.strict_json(raw)
    require(operation.get("stage_id") == "RP02_SYNTHETIC_RUST_V3_TEST_V9"
            and operation.get("attempt_id") == "rp02.synthetic.rust-v3-test.v9"
            and operation.get("output_root") == str(OUTPUT)
            and operation.get("synthetic_only") is True
            and operation.get("historical_access") is False
            and operation.get("model_execution") is False,
            "EXACT_TEST_SCOPE_MISMATCH")
    limits = operation.get("operation_limits", {})
    require(limits.get("network") is False
            and limits.get("role_launches") is False
            and limits.get("role_process_execution") is False
            and limits.get("source_closure") == registrar.file_id(registrar.SOURCE_CLOSURE)["sha256"]
            and limits.get("dependency_closure") == registrar.file_id(registrar.BUILD_DEPENDENCY)["sha256"],
            "TEST_SCOPE_LIMIT_MISMATCH")
    require(not REGISTRATION.exists() and not REGISTRATION.is_symlink()
            and not OUTPUT.exists() and not OUTPUT.is_symlink(),
            "CREATE_ONLY_SLOT_EXISTS")
    sources = [registrar.file_id(Path(value)) for value in operation["source_files"]]
    require(len({row["path"].casefold() for row in sources}) == len(sources),
            "SOURCE_IDENTITY_DUPLICATE")
    registrar.validate_source_closure(operation, sources)
    registrar.validate_boundary_inputs(operation, sources)
    registrar.validate_python_runtime_binding(operation, sources)
    mapping = limits.get("target_drive_mapping")
    require(mapping == alias.EXPECTED_MAPPING, "TARGET_ALIAS_MAPPING_NOT_EXACT")

    # Only adapt the exact SUBST path spelling; the persisted manifest and all
    # byte/hash identities remain unchanged. The original frozen validator runs
    # on a private copy after the adapter proves D: and G: resolve identically.
    original_validate = install_alias_validator(mapping)
    try:
        registrar.validate_build_predecessor(operation, sources)
    finally:
        registrar.binary_contract.validate_manifest = original_validate

    status = registrar.m.settled_status(registrar.m.KammiClient(
        "http://127.0.0.1:8765",
        (registrar.m.old.OP / "admin.secret").read_text().strip(),
    ))
    require(status["flight_gate"] == "OPEN"
            and status["acceptance_identity"] == registrar.m.ACCEPTANCE
            and status["journal_head"] == status["projection_head"]
            and status["active_lease_resources"] == [],
            "LIVE_ACCEPTANCE_NOT_SETTLED")
    return operation, sources


def main() -> None:
    if sys.argv[1:] not in (["--check-only"], ["--authorize"]):
        raise RuntimeError("EXPLICIT_MODE_REQUIRED")
    operation, _sources = preflight()
    if sys.argv[1] == "--check-only":
        print(json.dumps({"status": "TEST_V9_PREFLIGHT_PASS",
            "stage_id": operation["stage_id"], "attempt_id": operation["attempt_id"],
            "operation_sha256": "sha256:" + hashlib.sha256(OPERATION.read_bytes()).hexdigest(),
            "historical_access": False, "model_execution": False}, sort_keys=True))
        return

    # Large exact-scope artifacts use the Library's byte-checked local import API.
    original_register = registrar.m.KammiClient.register_file

    def bounded_register_file(self, path, kind, actor, request_id):
        path = Path(path)
        identity = registrar.file_id(path)
        if identity["bytes"] <= 1_000_000:
            return original_register(self, path, kind, actor, request_id)
        imported = self.import_local_file(path, expected_sha256=identity["sha256"],
            expected_bytes=identity["bytes"], kind=kind, actor=actor, request_id=request_id)
        require(imported.get("artifact_id") == identity["sha256"]
                and imported.get("byte_count") == identity["bytes"],
                "LARGE_ARTIFACT_IMPORT_IDENTITY")
        return imported

    registrar.m.KammiClient.register_file = bounded_register_file
    sys.argv = [str(ENGINEERING_V1 / "register_stage.py"), "--operation", str(OPERATION)]
    operation = registrar.m.strict_json(OPERATION.read_bytes())
    original_validate = install_alias_validator(
        operation["operation_limits"]["target_drive_mapping"])
    try:
        registrar.main()
    finally:
        registrar.binary_contract.validate_manifest = original_validate
    print(json.dumps({"status": "TEST_V9_EXACT_GRANT_REGISTERED",
        "stage_id": operation["stage_id"], "attempt_id": operation["attempt_id"],
        "operation_sha256": "sha256:" + hashlib.sha256(OPERATION.read_bytes()).hexdigest(),
        "historical_access": False, "model_execution": False}, sort_keys=True))


if __name__ == "__main__":
    main()
