"""Fail-closed v5 dispatch for a fresh synthetic Rust V3 build attempt."""
from __future__ import annotations

import importlib.util
from pathlib import Path

REPO = Path(r"C:\code land\clean-rust")
GOV = REPO / "program-infrastructure/governance"
INBOX = GOV / "inbox/20261021/rp02-projection-boundary-v2"
ENGINEERING_V3 = GOV / "rp02_projection_engineering_v3"
ENGINEERING_V4 = GOV / "rp02_projection_engineering_v4"
BASE_PATH = ENGINEERING_V3 / "rp02_local_dispatch_guard_v3.py"

_SPEC = importlib.util.spec_from_file_location("rp02_dispatch_base_v3", BASE_PATH)
if _SPEC is None or _SPEC.loader is None:
    raise RuntimeError("CHIEF_DISPATCH_BASE_UNAVAILABLE")
_BASE = importlib.util.module_from_spec(_SPEC)
_SPEC.loader.exec_module(_BASE)

_BASE.SOURCE_CLOSURE = INBOX / "RUST-V3-SOURCE-CLOSURE-v6.json"
_BASE.SOURCE_SNAPSHOT = INBOX / "RUST-V3-SOURCE-SNAPSHOT-v6.zip"
_BASE.SOURCE_ROOTS = (*_BASE.SOURCE_ROOTS, ENGINEERING_V4)
_BASE.STAGES = {
    "build": {
        "stage_id": "RP02_SYNTHETIC_RUST_V3_BUILD_V2",
        "attempt_id": "rp02.synthetic.rust-v3-build.v4",
        "request_prefix": "chief-rp02-rust-v3-build-20261021-v4",
        "registration_root": INBOX / "rust-v3-build-v4",
        "output_root": Path(r"C:\rp02-v3-build-evidence-20261021-v4"),
        "runner": ENGINEERING_V4 / "stage_rust_v7.py",
    },
}
STAGES = _BASE.STAGES


def __getattr__(name: str):
    return getattr(_BASE, name)


def expected_outputs(mode: str) -> list[str]:
    if mode != "build":
        raise RuntimeError("CHIEF_DISPATCH_MODE")
    return _BASE.expected_outputs(mode)


def verify_dispatch(mode: str, registration_root: str, runner: Path) -> None:
    if mode != "build":
        raise RuntimeError("CHIEF_DISPATCH_MODE")
    binding = _BASE.STAGES[mode]
    scope_path = Path(registration_root) / "CHIEF-EXACT-SCOPE.json"
    _BASE._no_reparse_components(scope_path)
    scope = _BASE._strict_json(scope_path.read_bytes())
    mapping = scope.get("operation_limits", {}).get("target_drive_mapping")
    expected = {
        "schema": "RP02_TARGET_DRIVE_ALIAS_V1",
        "logical_root": "G:\\",
        "physical_root": "D:\\",
        "target_logical": r"G:\codex-runs\rp02-projection-20261021-v1-target",
        "target_physical": r"D:\codex-runs\rp02-projection-20261021-v1-target",
        "mechanism": "SUBST",
    }
    if (mapping != expected
            or Path(expected["logical_root"]).resolve(strict=True)
            != Path(expected["physical_root"]).resolve(strict=True)
            or Path(expected["target_logical"]).resolve(strict=False)
            != Path(expected["target_physical"]).resolve(strict=False)):
        raise RuntimeError("CHIEF_TARGET_DRIVE_ALIAS_MISMATCH")
    if (scope.get("stage_id") != binding["stage_id"]
            or scope.get("attempt_id") != binding["attempt_id"]
            or scope.get("output_root") != str(binding["output_root"])
            or runner.resolve(strict=True) != binding["runner"].resolve(strict=True)):
        raise RuntimeError("CHIEF_BUILD_SCOPE_MISMATCH")
    _BASE.verify_dispatch(mode, registration_root, runner)
