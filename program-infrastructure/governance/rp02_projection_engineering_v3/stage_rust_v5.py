"""Versioned Rust V3 adapter with timeout and historical predecessor-binding fixes."""
from __future__ import annotations

import importlib.util
from pathlib import Path
import sys

REPO = Path(r"C:\code land\clean-rust")
GOV = REPO / "program-infrastructure/governance"
ENGINEERING = GOV / "rp02_projection_engineering_v1"
ENGINEERING_V3 = GOV / "rp02_projection_engineering_v3"
COMPLETION = GOV / "rp02_projection_completion_v1"
RUNTIME_BINDING_PATH = GOV / "rp02_projection_boundary_v2/python_runtime_binding_v3.py"
APPLICATION_IMPORT_ROOTS = (
    GOV / "rp02_projection_audit_control_v1",
    ENGINEERING,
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
    stage.BUILD = Path(r"C:\rp02-v3-build-evidence-20261021-v1")
    stage.TESTS = Path(r"C:\rp02-v3-test-evidence-20261021-v1")
    stage.FIXTURE_EVIDENCE = Path(r"C:\rp02-v3-fixture-evidence-20261021-v1")
    stage.h.CRATE = stage.CRATE
    stage.h.RESOLVE_ROOT = stage.RESOLVE
    stage.h.TARGET = Path(r"G:\codex-runs\rp02-projection-20261021-v1-target")
    stage.h.SCRATCH = Path(r"C:\rp02-v3-build-scratch-20261021-v2")
    stage.h.FIXTURES = Path(r"C:\rp02-v3-fixtures-20261021-v1")
    stage.v.BUILD_ROOT = stage.BUILD
    stage.v.SOURCE_CLOSURE = stage.INBOX / "RUST-V3-SOURCE-CLOSURE-v3.json"
    stage.staged_tests.OUTPUT = stage.TESTS

    # The frozen completion helper switches the crate and resolve root while
    # checking its historical V1 dependency receipt, but leaves TARGET bound to
    # the current V3 target. Temporarily restore the target recorded by that
    # V1 receipt, then put the current operation target back before Cargo runs.
    original_verify = stage.verify_old_dependencies

    def verify_old_dependencies_with_exact_target():
        current_target = stage.h.TARGET
        stage.h.TARGET = Path(r"D:\codex-runs\rp02-projection-20261020-v1-target")
        try:
            return original_verify()
        finally:
            stage.h.TARGET = current_target

    stage.verify_old_dependencies = verify_old_dependencies_with_exact_target


def main() -> int:
    if len(sys.argv) != 3:
        raise SystemExit("STAGE_REFUSED")
    mode, registration_root = sys.argv[1:]

    # Load only the small bound gate modules by exact path. No stage/host code
    # is imported until the current Library authorization, lease and attempt pass.
    runtime = _load_exact_module("rp02_python_runtime_binding_v3", RUNTIME_BINDING_PATH)
    dispatch = _load_exact_module(
        "rp02_local_dispatch_guard_v3", ENGINEERING_V3 / "rp02_local_dispatch_guard_v3.py")
    runtime.verify_current_runtime()
    dispatch.verify_dispatch(mode, registration_root, Path(__file__))

    # stage_rust_v2 owns insertion of its engineering/audit roots. Add only its
    # completion root here, preventing duplicate sys.path entries.
    sys.path.insert(0, str(COMPLETION.resolve(strict=True)))
    import stage_rust_v2 as stage

    runtime.normalize_approved_import_paths(allowed_import_roots=APPLICATION_IMPORT_ROOTS)
    runtime.verify_current_runtime(allowed_import_roots=APPLICATION_IMPORT_ROOTS)
    _configure_stage(stage)
    sys.argv = [sys.argv[0], mode]
    return stage.main()


if __name__ == "__main__":
    raise SystemExit(main())
