"""Chief source-binding preparation only; does not execute build/test workloads."""
from __future__ import annotations

import hashlib
import json
from pathlib import Path
import shutil
import sys

sys.dont_write_bytecode = True
import register_stage as r

INFRA = Path(__file__).resolve().parent.parent.parent
CONTROL = Path(__file__).resolve().parent
CRATE = INFRA / "kammi-ledger-rs/engineering/rp02-projection-v1"
OUT = CONTROL.parent / "inbox/20261020/rp02-projection-engineering-v1"
PYTHON = INFRA / "kammi-ledger/.venv/Scripts/python.exe"


def source_files(root: Path) -> list[Path]:
    result = []
    for path in root.rglob("*"):
        if any(p in {"target", ".git", "__pycache__"} for p in path.relative_to(root).parts):
            continue
        if path.is_symlink() or path.lstat().st_file_attributes & 0x400:
            raise RuntimeError("SOURCE_REPARSE_REFUSED")
        if path.is_file():
            result.append(path.resolve(strict=True))
    return sorted(result, key=str)


def main() -> None:
    r.m.require(len(sys.argv) == 1, "no arbitrary operation arguments")
    closure_path = OUT / "ROOT-SOURCE-CLOSURE-v2.json"
    r.m.require(not closure_path.exists(), "source identity already exists")
    roots = [{"path": str(root), "files": [r.file_id(p) for p in source_files(root)]}
             for root in (CRATE, CONTROL)]
    r.save(closure_path, {"schema": "RP02_ROOT_SOURCE_CLOSURE_V2", "roots": roots})
    snapshot = OUT / "source-snapshots/key-and-runtime-v2"
    snapshot.mkdir(exist_ok=False)
    for root in (CRATE, CONTROL):
        destination = snapshot / ("crate" if root == CRATE else "control")
        destination.mkdir(exist_ok=False)
        for source in source_files(root):
            target = destination / source.relative_to(root)
            target.parent.mkdir(parents=True, exist_ok=True)
            with source.open("rb") as src, target.open("xb") as dst:
                shutil.copyfileobj(src, dst, 1024 * 1024)
    r.save(snapshot / "SOURCE-CLOSURE.json", {"source_closure": r.file_id(closure_path),
           "snapshot_files": [r.file_id(p) for p in source_files(snapshot)],
           "synthetic_only": True, "historical_access": False})
    old = r.m.strict_json((OUT / "RESOLVE-OPERATION-v3.json").read_bytes())
    paths = set(old["source_files"])
    paths.update(str(p) for root in (CRATE, CONTROL) for p in source_files(root))
    paths.update((str(closure_path), r"C:\rp02-resolve-evidence-20261020-v3\DEPENDENCY-CLOSURE.json"))
    expected = ["README.txt", "ROOT-SOURCE-BINDING.json", "STEP-RECEIPTS.json", "RUN-RECEIPT.json",
                "FILE-INVENTORY.json", "BINARY-MANIFEST.json"]
    for name in ("tool-cargo", "tool-rustc", "cargo-build-default-roles", "cargo-build-signer-role", "cargo-build-fixture-role"):
        expected.extend((name + ".stdout.txt", name + ".stderr.txt"))
    expected.extend("bins/" + name + ".exe" for name in
                    ("collector", "verifier", "boundary", "consumer-probe", "signer", "synthetic-fixtures"))
    operation = {"schema": "RP02_CHIEF_EXACT_SYNTHETIC_OPERATION_V1",
        "synthetic_only": True, "historical_access": False,
        "stage_id": "RP02_SYNTHETIC_ROLE_BUILD_V1", "request_prefix": "chief-rp02-rolebuild-20261020-v1",
        "attempt_id": "rp02.synthetic.rolebuild.v1", "registration_root": str(OUT / "role-build-v1"),
        "command": [str(PYTHON), "-B", str(CONTROL / "role_build_v1.py"), "build", r"C:\rp02-build-evidence-20261020-v1"],
        "cwd": str(INFRA), "output_root": r"C:\rp02-build-evidence-20261020-v1",
        "expected_outputs": expected, "max_output_bytes": 128 * 1024 * 1024,
        "timeout_seconds": 1800, "source_files": sorted(paths),
        "operation_limits": {"offline_only": True, "cuda": False, "model_execution": False,
            "cpu_jobs": 2, "job_memory_bytes": 8 * 1024**3, "max_processes": 16,
            "target_dir": r"D:\codex-runs\rp02-projection-20261020-v1-target",
            "allowed_writes": [r"C:\rp02-build-evidence-20261020-v1", r"C:\rp02-role-build-scratch-20261020-v1\build",
                r"D:\codex-runs\rp02-projection-20261020-v1-target", r"C:\rp02-cargo-home-20261020-v1"],
            "profiles_or_acl_test_changes": False, "fixture_generation": False,
            "executing_application_roles": False},
        "scope": "Offline role-separated compilation only. No collector, signer, verifier, consumer, fixture or audit execution. Complete source/dependency/runtime/tool identity checked before and after. Stage failure preserved; no implicit retry."}
    path = OUT / "ROLE-BUILD-OPERATION-v1.json"
    r.save(path, operation)
    print(json.dumps({"operation": str(path), "source_closure": r.file_id(closure_path),
                      "source_files": len(paths), "expected_outputs": len(expected)}))


if __name__ == "__main__":
    main()
