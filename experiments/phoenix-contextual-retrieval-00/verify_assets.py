#!/usr/bin/env python3
"""Iteration 0 Step 1: Verify frozen QPS, UltraBERT, and LFM3/FF09 assets and existing test suites."""
from __future__ import annotations

import hashlib
import json
import os
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(r"c:\code land\clean-rust")
EXP_DIR = Path(__file__).resolve().parent
ARTIFACTS_DIR = EXP_DIR / "artifacts"

PHOENIX_NATIVE = ROOT / "phoenix-native"
QPS_SRC = PHOENIX_NATIVE / "crates" / "phoenix-lexical-qps" / "src"

UB_MODEL_DIR = Path(r"C:\phoenix-target-overgraph\ff-ub-01-20261014-v01\model")
UB_INSPECTION = Path(r"C:\phoenix-target-overgraph\ultrabert-inspection-20261014-v01\RELEASE-INSPECTION.json")
UB40_DIR = Path(r"C:\phoenix-target-overgraph\ff-ub-40-20261017-v01")
UB44_DIR = Path(r"C:\phoenix-target-overgraph\ff-ub-44-20261018-v01")
UB48_DIR = Path(r"C:\phoenix-target-overgraph\ff-ub-48-20261018-v02")
UB53_DIR = Path(r"C:\phoenix-target-overgraph\ff-ub-53-20261018-v02")

LFM3_MODEL_DIR = ROOT / "experiments" / "ff-lfm3-00" / "model"
FF09_DIR = ROOT / "experiments" / "ff-lfm3-09"
RUNTIME00_DIR = ROOT / "experiments" / "fabrique-runtime-00"


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(4 * 1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def file_record(path: Path, expected_sha256: str | None = None) -> dict:
    if not path.is_file():
        raise FileNotFoundError(f"Missing required asset: {path}")
    digest = sha256_file(path)
    if expected_sha256 is not None and digest != expected_sha256:
        raise RuntimeError(
            f"SHA-256 mismatch for {path}: got {digest}, expected {expected_sha256}"
        )
    return {
        "path": str(path),
        "bytes": path.stat().st_size,
        "sha256": digest,
        "verified_against_expected": expected_sha256 is not None,
    }


def run_cmd(cmd: list[str], cwd: Path | None = None, env_extra: dict[str, str] | None = None) -> dict:
    env = os.environ.copy()
    if env_extra:
        env.update(env_extra)
    t0 = time.perf_counter()
    proc = subprocess.run(
        cmd,
        cwd=str(cwd) if cwd else None,
        env=env,
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
    )
    elapsed = time.perf_counter() - t0
    return {
        "cmd": cmd,
        "returncode": proc.returncode,
        "elapsed_seconds": round(elapsed, 3),
        "stdout": proc.stdout,
        "stderr": proc.stderr,
    }


def verify_qps() -> dict:
    git_res = run_cmd(["git", "-C", str(ROOT), "rev-parse", "HEAD"])
    if git_res["returncode"] != 0:
        raise RuntimeError(f"git rev-parse failed: {git_res['stderr']}")
    git_head = git_res["stdout"].strip()

    src_files = {
        name: file_record(QPS_SRC / name)
        for name in ("lib.rs", "index.rs", "types.rs", "builder.rs", "score.rs")
    }

    cargo_env = {"CARGO_TARGET_DIR": r"D:\cargo-targets\phoenix-contextual-retrieval-00"}
    manifest = str(PHOENIX_NATIVE / "Cargo.toml")
    offline_used = True
    test_res = run_cmd(
        ["cargo", "test", "--offline", "-p", "phoenix-lexical-qps", "--manifest-path", manifest],
        cwd=PHOENIX_NATIVE,
        env_extra=cargo_env,
    )
    if test_res["returncode"] != 0:
        offline_used = False
        test_res = run_cmd(
            ["cargo", "test", "-p", "phoenix-lexical-qps", "--manifest-path", manifest],
            cwd=PHOENIX_NATIVE,
            env_extra=cargo_env,
        )
    if test_res["returncode"] != 0:
        raise RuntimeError(
            f"phoenix-lexical-qps tests failed (rc={test_res['returncode']}):\n{test_res['stdout']}\n{test_res['stderr']}"
        )

    return {
        "status": "VERIFIED",
        "git_head": git_head,
        "source_files": src_files,
        "tests": {
            "offline_flag_used": offline_used,
            "returncode": test_res["returncode"],
            "elapsed_seconds": test_res["elapsed_seconds"],
            "stdout": test_res["stdout"],
            "stderr": test_res["stderr"],
        },
    }


def verify_ultrabert() -> dict:
    inspection = json.loads(UB_INSPECTION.read_text(encoding="utf-8"))
    ub150_entry = next(
        r for r in inspection["repos"] if r["repo_id"] == "dmis-lab/UltraBERT-150M"
    )
    inspected_hashes = ub150_entry["files"]
    model_files = {}
    for name in (
        "config.json",
        "configuration_ultrabert.py",
        "modeling_ultrabert.py",
        "model.safetensors",
        "tokenizer.json",
        "tokenizer_config.json",
    ):
        model_files[name] = file_record(UB_MODEL_DIR / name, inspected_hashes.get(name))

    m40 = json.loads((UB40_DIR / "RUN-MANIFEST.json").read_text(encoding="utf-8"))
    m44 = json.loads((UB44_DIR / "RUN-MANIFEST.json").read_text(encoding="utf-8"))
    m48 = json.loads((UB48_DIR / "RUN-MANIFEST.json").read_text(encoding="utf-8"))
    m53 = json.loads((UB53_DIR / "RUN-MANIFEST.json").read_text(encoding="utf-8"))

    readouts = {
        "ff_ub_40": {
            "manifest": file_record(UB40_DIR / "RUN-MANIFEST.json"),
            "teaching_head": file_record(UB40_DIR / "TEACHING-head.pt", m40["files"]["TEACHING-head.pt"]),
            "scaler": file_record(UB40_DIR / "SELECTOR-SCALER.npz", m40["files"]["SELECTOR-SCALER.npz"]),
            "notes": "Canonical FF-UB-40 research reference (frozen 151M encoder, 98,434-param premise head)",
        },
        "ff_ub_44": {
            "manifest": file_record(UB44_DIR / "RUN-MANIFEST.json"),
            "status": m44.get("status"),
            "notes": "Shape-aware G packing runtime (2.066x cold 36-menu speedup; 275 ms median / 374 ms p95 on 12-premise FP32 GPU)",
        },
        "ff_ub_48_v02": {
            "manifest": file_record(UB48_DIR / "RUN-MANIFEST.json"),
            "moving_head": file_record(UB48_DIR / "MOVING-head.pt", m48["files"]["MOVING-head.pt"]),
            "notes": "Strongest head-only Moving-Current transfer result (60/60 Entity17 & Entity90, 4,320/4,320 historical preserved, 3 later STOP errors)",
        },
        "ff_ub_53_v02": {
            "manifest": file_record(UB53_DIR / "RUN-MANIFEST.json"),
            "moving_head": file_record(UB53_DIR / "MOVING-head.pt", m53["files"]["MOVING-head.pt"]),
            "notes": "Experimental neutral-Goal interface only; failed historical preservation (166/4,320 errors)",
        },
    }

    return {
        "status": "VERIFIED",
        "repo_id": ub150_entry["repo_id"],
        "revision": ub150_entry["revision"],
        "encoder_parameters": 151_032_576,
        "model_dir": str(UB_MODEL_DIR),
        "model_files": model_files,
        "readouts": readouts,
    }


def verify_lfm3_and_ff09() -> dict:
    model_files = {
        name: file_record(LFM3_MODEL_DIR / name)
        for name in (
            "config.json",
            "configuration_lfm3.py",
            "modeling_lfm3.py",
            "lfm3_conv.py",
            "model.safetensors",
            "tokenizer.json",
            "tokenizer_config.json",
        )
    }

    frozen_cfg = json.loads((FF09_DIR / "artifacts" / "frozen_config.json").read_text(encoding="utf-8"))
    term_manifest = json.loads((FF09_DIR / "artifacts" / "terminal09_manifest.json").read_text(encoding="utf-8"))
    if term_manifest.get("sha256") != frozen_cfg["terminal_manifest_sha256"]:
        raise RuntimeError(
            f"terminal09_manifest internal sha256 mismatch: {term_manifest.get('sha256')} != {frozen_cfg['terminal_manifest_sha256']}"
        )
    expected_ckpts = frozen_cfg["checkpoint_sha256"]
    ff09_artifacts = {
        "frozen_config": file_record(FF09_DIR / "artifacts" / "frozen_config.json"),
        "terminal09_manifest": {
            **file_record(FF09_DIR / "artifacts" / "terminal09_manifest.json"),
            "manifest_payload_sha256": term_manifest["sha256"],
            "verified_against_frozen_config": True,
        },
        "ckpt_Iter2_DualDepth_D2Plus": file_record(
            FF09_DIR / "artifacts" / "ckpt_Iter2_DualDepth_D2Plus.pt",
            expected_ckpts["Iter2_DualDepth_D2Plus"],
        ),
        "ckpt_Iter3_QueryAnchored_Antisym": file_record(
            FF09_DIR / "artifacts" / "ckpt_Iter3_QueryAnchored_Antisym.pt",
            expected_ckpts["Iter3_QueryAnchored_Antisym"],
        ),
        "ckpt_Iter4_OrderedPredVoice": file_record(
            FF09_DIR / "artifacts" / "ckpt_Iter4_OrderedPredVoice.pt",
            expected_ckpts["Iter4_OrderedPredVoice"],
        ),
    }

    rt00_artifacts = {
        "runtime00_weights": file_record(RUNTIME00_DIR / "artifacts" / "runtime00_weights.bin"),
        "runtime00_manifest": file_record(RUNTIME00_DIR / "artifacts" / "runtime00_manifest.json"),
        "twin_parity_report": file_record(RUNTIME00_DIR / "artifacts" / "twin_parity_report.json"),
    }
    rt00_exe = RUNTIME00_DIR / "target" / "release" / "fabrique-runtime-00.exe"
    if rt00_exe.is_file():
        rt00_artifacts["release_exe"] = file_record(rt00_exe)

    ff09_test_res = run_cmd(
        [sys.executable, "-m", "unittest", "discover", "-s", str(FF09_DIR), "-p", "tests.py", "-v"],
        cwd=ROOT,
    )
    if ff09_test_res["returncode"] != 0:
        raise RuntimeError(
            f"ff-lfm3-09 tests failed (rc={ff09_test_res['returncode']}):\n{ff09_test_res['stdout']}\n{ff09_test_res['stderr']}"
        )

    rt00_test_res = run_cmd(
        [sys.executable, "-m", "unittest", "discover", "-s", str(RUNTIME00_DIR), "-p", "tests_*.py", "-v"],
        cwd=ROOT,
    )
    if rt00_test_res["returncode"] != 0:
        raise RuntimeError(
            f"fabrique-runtime-00 tests failed (rc={rt00_test_res['returncode']}):\n{rt00_test_res['stdout']}\n{rt00_test_res['stderr']}"
        )

    return {
        "status": "VERIFIED",
        "backbone": "LiquidAI/LFM3-1.7B-Base",
        "model_dir": str(LFM3_MODEL_DIR),
        "model_files": model_files,
        "ff09_frozen_config": frozen_cfg,
        "ff09_artifacts": ff09_artifacts,
        "fabrique_runtime_00_artifacts": rt00_artifacts,
        "tests": {
            "ff_lfm3_09": {
                "returncode": ff09_test_res["returncode"],
                "elapsed_seconds": ff09_test_res["elapsed_seconds"],
                "stdout": ff09_test_res["stdout"],
                "stderr": ff09_test_res["stderr"],
            },
            "fabrique_runtime_00": {
                "returncode": rt00_test_res["returncode"],
                "elapsed_seconds": rt00_test_res["elapsed_seconds"],
                "stdout": rt00_test_res["stdout"],
                "stderr": rt00_test_res["stderr"],
            },
        },
    }


def main() -> int:
    ARTIFACTS_DIR.mkdir(parents=True, exist_ok=True)
    print("Verifying QPS V2.01 incumbent...")
    qps = verify_qps()
    print(f"  QPS verified (offline={qps['tests']['offline_flag_used']}, {qps['tests']['elapsed_seconds']}s)")

    print("Verifying UltraBERT-150M & FF-UB readouts...")
    ub = verify_ultrabert()
    print(f"  UltraBERT verified (rev={ub['revision']})")

    print("Verifying LFM3-1.7B-Base, FF-LFM3-09, and Fabrique Runtime 00...")
    lfm3 = verify_lfm3_and_ff09()
    print("  LFM3 & FF09 & Runtime 00 verified")

    inventory = {
        "schema": "phoenix.contextual_retrieval.asset_inventory/v1",
        "generated_at_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "qps_v2_01": qps,
        "ultrabert": ub,
        "lfm3_ff09": lfm3,
    }
    out_path = ARTIFACTS_DIR / "asset_inventory.json"
    out_path.write_text(json.dumps(inventory, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(f"Wrote {out_path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
