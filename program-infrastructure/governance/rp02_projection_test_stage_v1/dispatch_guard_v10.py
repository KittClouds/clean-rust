"""Exact dispatch table for the separately granted v3 synthetic boundary stages."""
from __future__ import annotations

import importlib.util
from pathlib import Path

REPO = Path(r"C:\code land\clean-rust")
GOV = REPO / "program-infrastructure/governance"
INBOX = GOV / "inbox/20261021/rp02-projection-boundary-v2"
ENG3 = GOV / "rp02_projection_engineering_v3"
ENG4 = GOV / "rp02_projection_engineering_v4"
HERE = GOV / "rp02_projection_test_stage_v1"

_BASE_PATH = ENG3 / "rp02_local_dispatch_guard_v3.py"
_SPEC = importlib.util.spec_from_file_location("rp02_boundary_base_dispatch_v3", _BASE_PATH)
if _SPEC is None or _SPEC.loader is None:
    raise RuntimeError("BOUNDARY_BASE_DISPATCH_UNAVAILABLE")
_BASE = importlib.util.module_from_spec(_SPEC)
_SPEC.loader.exec_module(_BASE)

_BASE.SOURCE_CLOSURE = INBOX / "RUST-V3-SOURCE-CLOSURE-v6.json"
_BASE.SOURCE_SNAPSHOT = INBOX / "RUST-V3-SOURCE-SNAPSHOT-v6.zip"
_BASE.SOURCE_ROOTS = (*_BASE.SOURCE_ROOTS, ENG4)
SOURCE_CLOSURE = _BASE.SOURCE_CLOSURE
SOURCE_SNAPSHOT = _BASE.SOURCE_SNAPSHOT
SOURCE_ROOTS = _BASE.SOURCE_ROOTS

_BUILD_EXPECTED_OUTPUTS = _BASE.expected_outputs
STAGES = {
    "build": {
        "stage_id": "RP02_SYNTHETIC_RUST_V3_BUILD_V2",
        "attempt_id": "rp02.synthetic.rust-v3-build.v4",
        "request_prefix": "chief-rp02-rust-v3-build-20261021-v4",
        "registration_root": INBOX / "rust-v3-build-v4",
        "output_root": Path(r"C:\rp02-v3-build-evidence-20261021-v4"),
        "runner": ENG4 / "stage_rust_v7.py",
    },
    "fixtures": {
        "stage_id": "RP02_SYNTHETIC_RUST_V3_FIXTURE_V1",
        "attempt_id": "rp02.synthetic.rust-v3-fixture.v1",
        "request_prefix": "chief-rp02-rust-v3-fixture-20261021-v1",
        "registration_root": INBOX / "rust-v3-fixture-v1",
        "output_root": Path(r"C:\rp02-v3-fixture-evidence-20261021-v1"),
        "runner": HERE / "boundary_stage_v1.py",
    },
    "setup": {
        "stage_id": "RP02_SYNTHETIC_RUST_V3_BOUNDARY_SETUP_V1",
        "attempt_id": "rp02.synthetic.rust-v3-boundary-setup.v1",
        "request_prefix": "chief-rp02-rust-v3-boundary-setup-20261021-v1",
        "registration_root": INBOX / "rust-v3-boundary-setup-v1",
        "output_root": Path(r"C:\rp02-v3-boundary-setup-evidence-20261021-v1"),
        "runner": HERE / "boundary_stage_v1.py",
    },
    "exercise": {
        "stage_id": "RP02_SYNTHETIC_RUST_V3_BOUNDARY_EXERCISE_V1",
        "attempt_id": "rp02.synthetic.rust-v3-boundary-exercise.v1",
        "request_prefix": "chief-rp02-rust-v3-boundary-exercise-20261021-v1",
        "registration_root": INBOX / "rust-v3-boundary-exercise-v1",
        "output_root": Path(r"C:\rp02-v3-boundary-exercise-evidence-20261021-v1"),
        "runner": HERE / "boundary_stage_v1.py",
    },
}
_BASE.STAGES = STAGES

_OUTPUTS = {
    "fixtures": [
        "FIXTURE-MANIFEST.json",
        "PROCESS-RESULTS.json",
        "RUN-RECEIPT.json",
        "FILE-INVENTORY.json",
    ],
    "setup": [
        "RUNTIME-ALLOWLIST.json",
        "SETUP-RECEIPT.json",
        "PROCESS-RESULTS.json",
        "RUN-RECEIPT.json",
        "FILE-INVENTORY.json",
    ],
    "exercise": [
        "CANDIDATE-SIGNER-ACL.json",
        "CANDIDATE-VERIFIER-ACL.json",
        "CONSUMER-PROBE.json",
        "EXECUTION-RECEIPT.json",
        "OUTPUT-CANARY-AUDIT.json",
        "PREPUBLICATION.json",
        "PROCESS-RESULTS.json",
        "packet/envelope.json",
        "packet/payload.json",
        "packet/receipt.json",
        "packet/signature.bin",
        "RUN-RECEIPT.json",
        "FILE-INVENTORY.json",
    ],
}


def expected_outputs(mode: str) -> list[str]:
    if mode == "build":
        return _BUILD_EXPECTED_OUTPUTS(mode)
    try:
        return list(_OUTPUTS[mode])
    except KeyError as exc:
        raise RuntimeError("BOUNDARY_STAGE_MODE") from exc


_BASE.expected_outputs = expected_outputs


def verify_dispatch(mode: str, registration_root: str, runner: Path) -> None:
    binding = STAGES.get(mode)
    if binding is None:
        raise RuntimeError("BOUNDARY_STAGE_MODE")
    if (Path(registration_root).resolve(strict=True) != binding["registration_root"].resolve(strict=False)
            or runner.resolve(strict=True) != binding["runner"].resolve(strict=True)):
        raise RuntimeError("BOUNDARY_STAGE_ENTRYPOINT_MISMATCH")
    _BASE.verify_dispatch(mode, registration_root, runner)


def __getattr__(name: str):
    return getattr(_BASE, name)
