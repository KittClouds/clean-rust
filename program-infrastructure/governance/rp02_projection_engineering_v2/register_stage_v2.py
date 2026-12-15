"""Versioned Chief registrar adapter for the isolated resolve v2 attempt."""
from __future__ import annotations

import importlib.util
from pathlib import Path
import sys

GOV = Path(r"C:\code land\clean-rust\program-infrastructure\governance")
INBOX = GOV / "inbox/20261021/rp02-projection-boundary-v2"
ENGINEERING_V1 = GOV / "rp02_projection_engineering_v1"
ENGINEERING_V2 = GOV / "rp02_projection_engineering_v2"
BOUNDARY = GOV / "rp02_projection_boundary_v2"
COMPLETION = GOV / "rp02_projection_completion_v1"


def _load_exact(name: str, path: Path):
    spec = importlib.util.spec_from_file_location(name, path.resolve(strict=True))
    if spec is None or spec.loader is None:
        raise RuntimeError("RP02_REGISTRAR_MODULE")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def main() -> None:
    # Reuse the source- and runtime-validated v1 registrar, while replacing its
    # dispatch/source-closure bindings with this immutable v2 package.
    sys.path.insert(0, str(ENGINEERING_V1))
    registrar = _load_exact("rp02_register_stage_v1", ENGINEERING_V1 / "register_stage.py")
    dispatch = _load_exact(
        "rp02_local_dispatch_guard_v2", ENGINEERING_V2 / "rp02_local_dispatch_guard_v2.py")
    registrar.dispatch_guard = dispatch
    registrar.SOURCE_CLOSURE = INBOX / "RUST-V3-SOURCE-CLOSURE-v2.json"
    registrar.SOURCE_SNAPSHOT = INBOX / "RUST-V3-SOURCE-SNAPSHOT-v2.zip"
    registrar.SOURCE_ROOTS = (
        Path(r"C:\code land\clean-rust\program-infrastructure\kammi-ledger-rs\engineering\rp02-projection-v3"),
        ENGINEERING_V1,
        GOV / "rp02_projection_audit_control_v1",
        BOUNDARY,
        COMPLETION,
        ENGINEERING_V2,
    )
    registrar.main()


if __name__ == "__main__":
    main()
