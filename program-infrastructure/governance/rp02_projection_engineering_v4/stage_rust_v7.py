"""Exact-grant synthetic build stage over the verified Rust V3 resolver output."""
from __future__ import annotations

import importlib.util
import hashlib
import json
from pathlib import Path
import sys

REPO = Path(r"C:\code land\clean-rust")
GOV = REPO / "program-infrastructure/governance"
COMPLETION = GOV / "rp02_projection_completion_v1"
ENGINEERING_V1 = GOV / "rp02_projection_engineering_v1"
ENGINEERING_V4 = GOV / "rp02_projection_engineering_v4"
RUNTIME_BINDING_PATH = GOV / "rp02_projection_boundary_v2/python_runtime_binding_v3.py"
APPLICATION_IMPORT_ROOTS = (
    GOV / "rp02_projection_audit_control_v1",
    ENGINEERING_V1,
    COMPLETION,
)


def _load_exact_module(name: str, path: Path):
    spec = importlib.util.spec_from_file_location(name, path.resolve(strict=True))
    if spec is None or spec.loader is None:
        raise RuntimeError("RP02_BOOTSTRAP_MODULE")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def _configure_stage(stage) -> None:
    stage.CRATE = REPO / "program-infrastructure/kammi-ledger-rs/engineering/rp02-projection-v3"
    stage.INBOX = GOV / "inbox/20261021/rp02-projection-boundary-v2"
    stage.RESOLVE = Path(r"C:\rp02-v3-resolve-evidence-20261021-v3")
    stage.BUILD = Path(r"C:\rp02-v3-build-evidence-20261021-v4")
    stage.TESTS = Path(r"C:\rp02-v3-test-evidence-20261021-v4")
    stage.FIXTURE_EVIDENCE = Path(r"C:\rp02-v3-fixture-evidence-20261021-v4")
    stage.h.CRATE = stage.CRATE
    stage.h.RESOLVE_ROOT = stage.RESOLVE
    stage.h.TARGET = Path(r"G:\codex-runs\rp02-projection-20261021-v1-target")
    stage.h.SCRATCH = Path(r"C:\rp02-v3-build-scratch-20261021-v4")
    stage.h.FIXTURES = Path(r"C:\rp02-v3-fixtures-20261021-v4")
    stage.v.BUILD_ROOT = stage.BUILD
    stage.v.SOURCE_CLOSURE = stage.INBOX / "RUST-V3-SOURCE-CLOSURE-v6.json"
    stage.staged_tests.OUTPUT = stage.TESTS

    original_verify = stage.verify_old_dependencies

    def verify_old_dependencies_with_exact_target():
        current_target = stage.h.TARGET
        stage.h.TARGET = Path(r"D:\codex-runs\rp02-projection-20261020-v1-target")
        try:
            return original_verify()
        finally:
            stage.h.TARGET = current_target

    stage.verify_old_dependencies = verify_old_dependencies_with_exact_target


def _identity(path: Path) -> dict:
    with path.open("rb") as stream:
        digest = hashlib.file_digest(stream, "sha256").hexdigest()
    return {"path": str(path.resolve(strict=True)), "bytes": path.stat().st_size,
            "sha256": "sha256:" + digest}


def _verify_predecessor(registration_root: Path) -> None:
    def unique_pairs(pairs):
        result = {}
        for key, value in pairs:
            if key in result:
                raise RuntimeError("DUPLICATE_SCOPE_KEY")
            result[key] = value
        return result

    scope_path = registration_root / "CHIEF-EXACT-SCOPE.json"
    operation = json.loads(scope_path.read_bytes(), object_pairs_hook=unique_pairs)
    limits = operation.get("operation_limits", {})
    dependency_path = Path(r"C:\rp02-v3-resolve-evidence-20261021-v3\DEPENDENCY-CLOSURE.json")
    if _identity(dependency_path)["sha256"] != limits.get("dependency_closure"):
        raise RuntimeError("RESOLVE_DEPENDENCY_IDENTITY_CHANGED")
    predecessor = limits.get("resolve_predecessor")
    if (type(predecessor) is not dict
            or predecessor.get("attempt_id") != "rp02.synthetic.rust-v3-resolve.v3"
            or predecessor.get("stage_id") != "RP02_SYNTHETIC_RUST_V3_RESOLVE_V1"
            or predecessor.get("operation", {}).get("sha256")
            != "sha256:b0843747b4d63b61d4b0775c5337349f002de8ff1250abb549ebadbe46ca542d"):
        raise RuntimeError("RESOLVE_PREDECESSOR_IDENTITY_CHANGED")
    result = Path(r"C:\code land\clean-rust\program-infrastructure\governance\inbox\20261021\rp02-projection-boundary-v2\rust-v3-resolve-v3\worker-receipts\RESULT.json")
    custody = result.parents[1] / "CHIEF-CUSTODY-CHECK.json"
    if (_identity(result)["sha256"] != "sha256:94fb3279646630d3488c07a4d54b0287af0497547ae9cbabff94d516cf0ad351"
            or _identity(custody)["sha256"] != "sha256:eef0f44cb02aeb9e5486a4fc37fdbd51d39e3ce0d55472b290163eaa4f1761ce"):
        raise RuntimeError("RESOLVE_CUSTODY_CHANGED")


def main() -> int:
    if len(sys.argv) != 3:
        raise SystemExit("STAGE_REFUSED")
    mode, registration_root = sys.argv[1:]
    runtime = _load_exact_module("rp02_python_runtime_binding_v3", RUNTIME_BINDING_PATH)
    dispatch = _load_exact_module(
        "rp02_local_dispatch_guard_v5", ENGINEERING_V4 / "rp02_local_dispatch_guard_v5.py")
    runtime.verify_current_runtime()
    dispatch.verify_dispatch(mode, registration_root, Path(__file__))
    _verify_predecessor(Path(registration_root))

    sys.path.insert(0, str(COMPLETION.resolve(strict=True)))
    import stage_rust_v2 as stage

    runtime.normalize_approved_import_paths(allowed_import_roots=APPLICATION_IMPORT_ROOTS)
    runtime.verify_current_runtime(allowed_import_roots=APPLICATION_IMPORT_ROOTS)
    _configure_stage(stage)
    sys.argv = [sys.argv[0], mode]
    return stage.main()


if __name__ == "__main__":
    raise SystemExit(main())
