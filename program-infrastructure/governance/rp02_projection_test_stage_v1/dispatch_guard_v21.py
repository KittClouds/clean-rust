"""Exact v12 dispatch for the read-only RP02 failure-attribution operation."""
from __future__ import annotations

import importlib.util
from pathlib import Path

REPO = Path(r"C:\code land\clean-rust")
GOV = REPO / "program-infrastructure/governance"
INBOX = GOV / "inbox/20261022/rp02-v11-failure-diagnostics-v1"
HERE = GOV / "rp02_projection_test_stage_v1"
V20_PATH = HERE / "dispatch_guard_v20.py"
_SPEC = importlib.util.spec_from_file_location("rp02_dispatch_v20_for_v21", V20_PATH)
if _SPEC is None or _SPEC.loader is None:
    raise RuntimeError("BASE_DISPATCH_UNAVAILABLE")
_BASE = importlib.util.module_from_spec(_SPEC)
_SPEC.loader.exec_module(_BASE)

SOURCE_CLOSURE = _BASE.SOURCE_CLOSURE
SOURCE_SNAPSHOT = _BASE.SOURCE_SNAPSHOT
SOURCE_ROOTS = _BASE.SOURCE_ROOTS
STAGES = dict(_BASE.STAGES)
STAGES["diagnose"] = {
    "stage_id": "RP02_SYNTHETIC_FAILURE_DIAGNOSTIC_V1",
    "attempt_id": "rp02.synthetic.failure-diagnostic.v1",
    "request_prefix": "chief-rp02-failure-diagnostic-20261022-v1",
    "registration_root": INBOX / "failure-diagnostic-v1",
    "output_root": Path(r"C:\rp02-v11-failure-attribution-20261022-v1"),
    "runner": HERE / "failure_attribution_stage_v1.py",
}


def expected_outputs(mode: str) -> list[str]:
    if mode == "diagnose":
        return ["ATTRIBUTION-RECEIPT.json", "FILE-INVENTORY.json"]
    return _BASE.expected_outputs(mode)


def verify_dispatch(mode: str, registration_root: str, runner: Path) -> None:
    binding = STAGES.get(mode)
    if binding is None:
        raise RuntimeError("STAGE_MODE")
    if (Path(registration_root).resolve(strict=True) != binding["registration_root"].resolve(strict=False)
            or runner.resolve(strict=True) != binding["runner"].resolve(strict=True)):
        raise RuntimeError("STAGE_ENTRYPOINT_MISMATCH")
    if mode != "diagnose":
        _BASE.verify_dispatch(mode, registration_root, runner)


def __getattr__(name: str):
    return getattr(_BASE, name)
