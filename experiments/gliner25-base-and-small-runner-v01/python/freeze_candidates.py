"""Freeze Preferred Candidate #1 (Small Hybrid FP16 + Arm D) and Next Best 3 Candidates
with immutable SHA-256 custody manifests and a read-only frozen binary snapshot."""
import hashlib
import json
import os
import shutil
import stat
from datetime import datetime, timezone
from pathlib import Path

EXP = Path(r"C:\code land\clean-rust\experiments\gliner25-base-and-small-runner-v01")
FROZEN_DIR = EXP / "frozen"
BIN_SRC = Path(r"D:\phoenix-target-gliner25-small-v01\release\gliner25-fast-runner.exe")
FROZEN_BIN_DIR = Path(r"D:\phoenix-models\gliner25-frozen-v01\bin")
FROZEN_BIN = FROZEN_BIN_DIR / "gliner25-fast-runner.exe"

BASE_ONNX = Path(r"D:\phoenix-models\gliner2.5-base-v1-onnx-fast")
SMALL_ONNX = Path(r"D:\phoenix-models\gliner2.5-small-v1-onnx-fast")
BASE_SRC = Path(r"D:\phoenix-models\gliner2.5-base-v1-source-72ac19b")
SMALL_SRC = Path(r"D:\phoenix-models\gliner2.5-small-v1-source")
BUCKETS = [64, 128, 256, 320, 384, 448, 512]


def sha256_file(p: Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for ch in iter(lambda: f.read(1 << 20), b""):
            h.update(ch)
    return h.hexdigest()


def file_entry(p: Path, role: str) -> dict:
    if not p.exists():
        raise FileNotFoundError(f"Missing required freeze file: {p}")
    return {
        "role": role,
        "path": str(p),
        "bytes": p.stat().st_size,
        "sha256": sha256_file(p),
    }


def collect_onnx_bundle(model_dir: Path, enc_name: str, head_suffix: str) -> list[dict]:
    entries = [
        file_entry(model_dir / enc_name, "encoder_onnx"),
        file_entry(model_dir / "tokenizer.json", "tokenizer"),
        file_entry(model_dir / "fast_manifest.json", "fast_manifest"),
    ]
    for b in BUCKETS:
        entries.append(
            file_entry(model_dir / f"gather_boundary_L{b}{head_suffix}.onnx", f"boundary_head_L{b}")
        )
    return entries


def set_readonly(p: Path) -> None:
    mode = p.stat().st_mode
    os.chmod(p, mode & ~stat.S_IWRITE)


def main():
    FROZEN_DIR.mkdir(parents=True, exist_ok=True)
    FROZEN_BIN_DIR.mkdir(parents=True, exist_ok=True)

    # Copy release binary to dedicated read-only frozen location so future cargo builds cannot clobber it
    if FROZEN_BIN.exists():
        os.chmod(FROZEN_BIN, stat.S_IWRITE | stat.S_IREAD)
    shutil.copy2(BIN_SRC, FROZEN_BIN)
    set_readonly(FROZEN_BIN)

    # Hash Rust runner + Python exporter/verifier source files
    source_files = []
    for rel in [
        "Cargo.toml",
        "Cargo.lock",
        "src/lib.rs",
        "src/chunk.rs",
        "src/fast_engine.rs",
        "src/rescue.rs",
        "src/main.rs",
        "python/export_fast_boundary.py",
        "python/convert_hybrid_fp16_encoder.py",
        "python/verify_small_parity.py",
        "python/score_arms.py",
    ]:
        p = EXP / rel
        if p.exists():
            source_files.append(file_entry(p, f"source:{rel}"))

    binary_entry = file_entry(FROZEN_BIN, "frozen_release_binary")
    small_src_entries = [
        file_entry(SMALL_SRC / "model.safetensors", "source_weights_small"),
        file_entry(SMALL_SRC / "config.json", "source_config_small"),
        file_entry(SMALL_SRC / "tokenizer.json", "source_tokenizer_small"),
    ]
    base_src_entries = [
        file_entry(BASE_SRC / "model.safetensors", "source_weights_base"),
        file_entry(BASE_SRC / "config.json", "source_config_base"),
        file_entry(BASE_SRC / "tokenizer.json", "source_tokenizer_base"),
    ]

    # Mark frozen ONNX files read-only? Leave D:\phoenix-models\* files readable/unchanged, hash exact bytes.
    c1_files = collect_onnx_bundle(SMALL_ONNX, "encoder_fp16.onnx", "_fp32")
    c2_files = collect_onnx_bundle(BASE_ONNX, "encoder_fp16.onnx", "_fp32")
    c3_files = collect_onnx_bundle(SMALL_ONNX, "encoder_fp32.onnx", "_fp32")
    c4_files = collect_onnx_bundle(BASE_ONNX, "encoder_fp32.onnx", "_fp32")

    candidates = [
        {
            "rank": 1,
            "freeze_id": "FREEZE-01-SMALL-HYBRID-ARMD",
            "selection_status": "OWNER_SELECTED_PREFERRED_DEFAULT",
            "authority_status": "proposed_frozen_candidate",
            "title": "GLiNER 2.5 Small · Hybrid FP16 Encoder + FP32 Head · Configurable B8/B16 · Arm D Rescue (Full Coverage Default)",
            "model_checkpoint": "fastino/gliner2.5-small-v1 (74M, DeBERTa-v3-xsmall, H=384, 12L)",
            "runtime_config": {
                "binary": str(FROZEN_BIN),
                "model_dir": str(SMALL_ONNX),
                "device": "cuda",
                "precision": "fp16-enc-fp32-head",
                "encoder_precision": "fp16 (keep_io_types=True, FP32 output)",
                "boundary_head_precision": "fp32",
                "tf32": False,
                "io_binding": True,
                "cuda_graph": False,
                "batch_size_default": 8,
                "batch_size_bulk": 16,
                "batch_size_min_gpu": 4,
                "deterministic_rescue": True,
                "default_pipeline_mode": "rescue",
                "neural_inference_coverage_default": "full (100%)",
                "optional_modes": {
                    "selective_n1": "optional (--mode selective --min-novel-to-route 1)",
                    "selective_n2_n3": "experimental (--mode selective --min-novel-to-route 2|3)",
                },
                "threshold": 0.5,
                "use_abstention": True,
            },
            "measured_envelope": {
                "disk_bundle_mib": 179.70,
                "disk_vs_base_fp32_pct": -76.2,
                "vram_delta_b8_mib": 1296,
                "vram_delta_b16_mib": 2082,
                "shortrun_110win_b8_rescue_ms": 754.41,
                "shortrun_110win_b16_rescue_ms": 678.24,
                "shortrun_110win_b8_raw_ms": 821.84,
                "shortrun_110win_b16_raw_ms": 725.86,
                "gold_probe_36p_exploratory": {
                    "caveat": "Single-annotator exploratory probe (160 entities); not human-adjudicated ground truth.",
                    "precision": 0.5720,
                    "recall": 0.9187,
                    "f1": 0.7050,
                    "type_accuracy": 0.8299,
                    "registered_recall": "126/132 (0.9545)",
                    "novel_recall": "21/28 (0.7500)",
                },
            },
            "source_checkpoint_files": small_src_entries,
            "onnx_bundle_files": c1_files,
            "onnx_bundle_total_bytes": sum(f["bytes"] for f in c1_files),
        },
        {
            "rank": 2,
            "freeze_id": "FREEZE-02-BASE-HYBRID-RESCUE",
            "selection_status": "NEXT_BEST_1_HIGH_CAPACITY_FALLBACK",
            "authority_status": "proposed_frozen_candidate",
            "title": "GLiNER 2.5 Base · Hybrid FP16 Encoder + FP32 Head · Configurable B8/B16 · Optional Rescue",
            "role_rationale": "Highest-capacity GPU fallback for cold-start zero-registry recall (R=0.831 raw / 0.944 rescued, Type=0.895 raw) at 4.18x-4.28x speedup over baseline CUDA and -46.3% disk size.",
            "model_checkpoint": "fastino/gliner2.5-base-v1 (194M, DeBERTa-v3-base, H=768, 12L)",
            "runtime_config": {
                "binary": str(FROZEN_BIN),
                "model_dir": str(BASE_ONNX),
                "device": "cuda",
                "precision": "fp16-enc-fp32-head",
                "encoder_precision": "fp16 (keep_io_types=True, FP32 output)",
                "boundary_head_precision": "fp32",
                "tf32": False,
                "io_binding": True,
                "cuda_graph": False,
                "batch_size_default": 8,
                "batch_size_bulk": 16,
                "deterministic_rescue": True,
                "default_pipeline_mode": "rescue (or full when zero-registry)",
                "threshold": 0.5,
                "use_abstention": True,
            },
            "measured_envelope": {
                "disk_bundle_mib": 405.75,
                "disk_vs_base_fp32_pct": -46.3,
                "vram_delta_b8_mib": 2016,
                "shortrun_110win_b8_raw_ms": 1124.98,
                "shortrun_110win_b16_raw_ms": 1099.82,
                "shortrun_110win_b8_rescue_ms": 1235.28,
                "shortrun_jaccard_vs_base_cpu_A1": 0.99510,
                "gold_probe_36p_exploratory": {
                    "caveat": "Single-annotator exploratory probe (160 entities); not human-adjudicated ground truth.",
                    "raw": {"precision": 0.4092, "recall": 0.8313, "f1": 0.5485, "type_accuracy": 0.8947, "novel_recall": "21/28 (0.7500)"},
                    "with_rescue": {"precision": 0.4402, "recall": 0.9437, "f1": 0.6004, "type_accuracy": 0.8344, "registered_recall": "130/132 (0.9848)", "novel_recall": "21/28 (0.7500)"},
                },
            },
            "source_checkpoint_files": base_src_entries,
            "onnx_bundle_files": c2_files,
            "onnx_bundle_total_bytes": sum(f["bytes"] for f in c2_files),
        },
        {
            "rank": 3,
            "freeze_id": "FREEZE-03-SMALL-FP32-STRICT",
            "selection_status": "NEXT_BEST_2_STRICT_FP32_AND_CPU_FALLBACK",
            "authority_status": "proposed_frozen_candidate",
            "title": "GLiNER 2.5 Small · Strict IEEE FP32 (tf32=false) · CUDA B8 / CPU 8t · Arm D Rescue",
            "role_rationale": "Sub-second strict-FP32 Small runner with zero batch drift (B1 == B8 BLAKE3 041c31fc...) and verified 2.40x faster CPU-only fallback (23.76 s vs Base CPU 56.98 s) for non-GPU hosts.",
            "model_checkpoint": "fastino/gliner2.5-small-v1 (74M, DeBERTa-v3-xsmall, H=384, 12L)",
            "runtime_config": {
                "binary": str(FROZEN_BIN),
                "model_dir": str(SMALL_ONNX),
                "device": "cuda (or cpu fallback)",
                "precision": "fp32",
                "encoder_precision": "fp32",
                "boundary_head_precision": "fp32",
                "tf32": False,
                "io_binding": True,
                "cuda_graph": False,
                "batch_size_cuda": 8,
                "batch_size_cpu": 1,
                "intra_threads_cpu": 8,
                "deterministic_rescue": True,
                "default_pipeline_mode": "rescue",
                "threshold": 0.5,
                "use_abstention": True,
            },
            "measured_envelope": {
                "disk_bundle_mib": 313.67,
                "disk_vs_base_fp32_pct": -58.5,
                "vram_delta_b8_mib": 1830,
                "shortrun_110win_cuda_b8_ms": 996.64,
                "shortrun_110win_cpu_8t_ms": 23757.18,
                "cuda_b1_vs_b8_drift": "ZERO (identical BLAKE3 041c31fcd779446b)",
                "pytorch_vs_rust_parity_8passages": "60/60 exact (0 py-only, 0 rust-only)",
                "gold_probe_36p_exploratory": {
                    "caveat": "Single-annotator exploratory probe (160 entities); not human-adjudicated ground truth.",
                    "raw": {"precision": 0.5299, "recall": 0.7750, "f1": 0.6294, "type_accuracy": 0.8790, "novel_recall": "21/28 (0.7500)"},
                },
            },
            "source_checkpoint_files": small_src_entries,
            "onnx_bundle_files": c3_files,
            "onnx_bundle_total_bytes": sum(f["bytes"] for f in c3_files),
        },
        {
            "rank": 4,
            "freeze_id": "FREEZE-04-BASE-FP32-STRICT",
            "selection_status": "NEXT_BEST_3_AUDIT_REFERENCE_ORACLE",
            "authority_status": "proposed_frozen_candidate",
            "title": "GLiNER 2.5 Base · Strict IEEE FP32 (tf32=false) · CUDA B8 · Zero Batch Drift Oracle",
            "role_rationale": "Audit-grade numerical reference oracle: zero batch drift across B1/B4/B8 (BLAKE3 db364053...), matching 2,438/2,438 unmodified CPU A1 mentions within max_delta=2.98e-6 at 33.8x CPU speedup.",
            "model_checkpoint": "fastino/gliner2.5-base-v1 (194M, DeBERTa-v3-base, H=768, 12L)",
            "runtime_config": {
                "binary": str(FROZEN_BIN),
                "model_dir": str(BASE_ONNX),
                "device": "cuda",
                "precision": "fp32",
                "encoder_precision": "fp32",
                "boundary_head_precision": "fp32",
                "tf32": False,
                "io_binding": True,
                "cuda_graph": False,
                "batch_size_default": 8,
                "deterministic_rescue": False,
                "default_pipeline_mode": "full",
                "threshold": 0.5,
                "use_abstention": True,
            },
            "measured_envelope": {
                "disk_bundle_mib": 755.06,
                "disk_vs_base_fp32_pct": 0.0,
                "vram_delta_b8_mib": 3102,
                "shortrun_110win_cuda_b8_ms": 1686.43,
                "cuda_b1_b4_b8_drift": "ZERO (identical BLAKE3 db3640531b5cb8e4)",
                "parity_vs_A1_cpu": "2438/2438 exact matches (max_delta=2.98e-6) + 2 extra 0.999-score 'Ryan' mentions",
                "gold_probe_36p_exploratory": {
                    "caveat": "Single-annotator exploratory probe (160 entities); not human-adjudicated ground truth.",
                    "raw": {"precision": 0.4092, "recall": 0.8313, "f1": 0.5485, "type_accuracy": 0.8947, "novel_recall": "21/28 (0.7500)"},
                },
            },
            "source_checkpoint_files": base_src_entries,
            "onnx_bundle_files": c4_files,
            "onnx_bundle_total_bytes": sum(f["bytes"] for f in c4_files),
        },
    ]

    manifest = {
        "freeze_pack_id": "gliner25-base-and-small-runner-freeze-v01",
        "frozen_at_utc": datetime.now(timezone.utc).isoformat(),
        "authority_status": "proposed_frozen_candidate",
        "parent_experiment_key": "research:experiment:gliner25-base-and-small-runner-v01:20261210",
        "hardware_verified": "NVIDIA GeForce RTX 3080 (12,288 MiB, driver 610.88), ORT 1.30.0 GPU (CUDA 13 + cuDNN 9), rustc 1.96.0",
        "owner_selected_default": "FREEZE-01-SMALL-HYBRID-ARMD",
        "frozen_binary": binary_entry,
        "runner_source_files": source_files,
        "candidates": candidates,
    }

    manifest_path = FROZEN_DIR / "FREEZE-MANIFEST.json"
    manifest_path.write_text(json.dumps(manifest, indent=2), encoding="utf-8")

    # Write individual compact candidate profiles for easy programmatic consumption
    for c in candidates:
        slug = c["freeze_id"].lower().replace("-", "_")
        prof_path = FROZEN_DIR / f"{slug}.json"
        prof_path.write_text(json.dumps(c, indent=2), encoding="utf-8")

    # Also mirror FREEZE-MANIFEST.json beside the frozen binary on D:
    shutil.copy2(manifest_path, FROZEN_BIN_DIR.parent / "FREEZE-MANIFEST.json")

    print(f"Wrote {manifest_path} ({manifest_path.stat().st_size} B, sha256={sha256_file(manifest_path)})")
    print(f"Frozen binary: {FROZEN_BIN} ({binary_entry['bytes']} B, sha256={binary_entry['sha256']})")
    for c in candidates:
        print(f"  #{c['rank']} {c['freeze_id']} ({c['selection_status']}): {len(c['onnx_bundle_files'])} ONNX/meta files, {c['onnx_bundle_total_bytes']/1048576:.2f} MiB")


if __name__ == "__main__":
    main()
