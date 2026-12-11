"""Aggregate all experiment receipts, parity checks, VRAM, disk footprints, and gold scores into RECEIPT-SUMMARY.json."""
import hashlib
import json
import shutil
from pathlib import Path

EXP = Path(r"C:\code land\clean-rust\experiments\gliner25-base-and-small-runner-v01")
REC = EXP / "receipts"


def load_json(p: Path):
    return json.loads(p.read_text(encoding="utf-8-sig"))


def sha256_file(p: Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def slim_census(p: Path) -> dict:
    d = load_json(p)
    return {
        "arm": d.get("arm"),
        "runner": d.get("runner"),
        "precision": d.get("precision") or (d.get("config") or {}).get("precision"),
        "device": d.get("device_env") or (d.get("config") or {}).get("device"),
        "tf32": (d.get("config") or {}).get("tf32"),
        "io_binding": (d.get("config") or {}).get("io_binding"),
        "batch_size": (d.get("config") or {}).get("batch_size", 1),
        "load_ms": round(d.get("load_ms", 0.0), 2),
        "median_ms": round(d.get("median_ms", 0.0), 2),
        "ms_per_window": round(d.get("ms_per_window", 0.0), 3),
        "runs_ms": [round(x, 2) for x in d.get("runs_ms", [])],
        "windows_total": d.get("windows_total", d.get("windows")),
        "windows_neural": d.get("windows_neural", d.get("windows")),
        "windows_skipped_by_routing": d.get("windows_skipped_by_routing", 0),
        "deterministic_rescued_window_hits": d.get("deterministic_rescued_window_hits", 0),
        "retained_mentions": d.get("retained_mentions"),
        "identity_blake3": d.get("identity_blake3"),
        "peak_working_set_bytes": d.get("peak_working_set_bytes"),
        "stage_timings": d.get("last_stage_timings"),
    }


def main():
    # Clean up temporary ORT profile directories in TEMP
    import tempfile
    tmp = Path(tempfile.gettempdir())
    for d in tmp.glob("gliner25_prof_*"):
        shutil.rmtree(d, ignore_errors=True)

    summary = {
        "experiment_id": "gliner25-base-and-small-runner-v01",
        "authority_status": "proposed",
        "hardware": {
            "gpu": "NVIDIA GeForce RTX 3080 (12,288 MiB, driver 610.88)",
            "ort_runtime": "ONNX Runtime 1.30.0 GPU (CUDA 13 + cuDNN 9)",
            "rustc": "1.96.0",
        },
        "source_custody": {
            "shortrun_md_sha256": "46e0435a6946baa60b00ba15ea30d222e78c04078cab02095477695bdb3fa7e3",
            "shortrun_md_bytes": 159398,
            "small_safetensors_sha256": "4ee982787ace270d4bf15dbcb28ced38e0aa201372347114ceedd6336055de2b",
            "small_safetensors_bytes": 295567700,
            "small_config_sha256": "1b4e63ac964dc4204165bd1420735cd4c2e4bce97394d0b69fa3f7ea192a8e97",
            "small_tokenizer_sha256": "cbc8ae6037812709c9c26f2a160f8dc48b0440bcb79c8141804259ae2d6adac3",
            "base_safetensors_bytes": 774366564,
            "tokenizer_identical_base_vs_small": True,
        },
        "arm_A_baselines": {
            "A1_cpu_fp32": slim_census(REC / "armA1_baseline_base_cpu_fp32.json"),
            "A2_cuda_fp32_unmodified": slim_census(REC / "armA2_baseline_base_cuda_fp32.json"),
            "A2_vs_A1_parity": load_json(REC / "parity_armA1_cpu_vs_armA2_cuda.json"),
        },
        "arm_B_optimized_base": {
            "B1_fp32_notf32_iob_b1": slim_census(REC / "armB_clean" / "B1_fp32_notf32_iob_b1.json"),
            "B1_fp32_notf32_noiob_b1": slim_census(REC / "armB_clean" / "B1_fp32_notf32_noiob_b1.json"),
            "B2_fp32_notf32_iob_b4": slim_census(REC / "armB_clean" / "B2_fp32_notf32_iob_b4.json"),
            "B2_fp32_notf32_iob_b8": slim_census(REC / "armB_clean" / "B2_fp32_notf32_iob_b8.json"),
            "B4_fp32_tf32_iob_b8": slim_census(REC / "armB_clean" / "B4_fp32_tf32_iob_b8.json"),
            "B5_hybrid_fp16_iob_b1": slim_census(REC / "armB_clean" / "B5_hybrid_fp16_iob_b1.json"),
            "B5_hybrid_fp16_iob_b4": slim_census(REC / "armB_clean" / "B5_hybrid_fp16_iob_b4.json"),
            "B5_hybrid_fp16_iob_b8": slim_census(REC / "armB_clean" / "B5_hybrid_fp16_iob_b8.json"),
            "B5_hybrid_fp16_noiob_b8": slim_census(REC / "armB_clean" / "B5_hybrid_fp16_noiob_b8.json"),
            "B5_hybrid_fp16_iob_b16": slim_census(REC / "armB_clean" / "B5_hybrid_fp16_iob_b16.json"),
            "parity_vs_A1": {
                "B2_fp32_notf32_iob_b8": load_json(REC / "armB_clean" / "B2_fp32_notf32_iob_b8_parity.json"),
                "B4_fp32_tf32_iob_b8": load_json(REC / "armB_clean" / "B4_fp32_tf32_iob_b8_parity.json"),
                "B5_hybrid_fp16_iob_b8": load_json(REC / "armB_clean" / "B5_hybrid_fp16_iob_b8_parity.json"),
            },
        },
        "arm_C_small_runner": {
            "C0_small_cpu_fp32": slim_census(REC / "armC_small" / "C0_small_cpu_fp32.json"),
            "C1_small_cuda_fp32_notf32_iob_b1": slim_census(REC / "armC_small" / "C1_small_cuda_fp32_notf32_iob_b1.json"),
            "C2_small_cuda_fp32_notf32_iob_b8": slim_census(REC / "armC_small" / "C2_small_cuda_fp32_notf32_iob_b8.json"),
            "C3_small_cuda_fp32_tf32_iob_b8": slim_census(REC / "armC_small" / "C3_small_cuda_fp32_tf32_iob_b8.json"),
            "C4_small_cuda_hybrid_fp16_iob_b1": slim_census(REC / "armC_small" / "C4_small_cuda_hybrid_fp16_iob_b1.json"),
            "C4_small_cuda_hybrid_fp16_iob_b4": slim_census(REC / "armC_small" / "C4_small_cuda_hybrid_fp16_iob_b4.json"),
            "C4_small_cuda_hybrid_fp16_iob_b8": slim_census(REC / "armC_small" / "C4_small_cuda_hybrid_fp16_iob_b8.json"),
            "C4_small_cuda_hybrid_fp16_noiob_b8": slim_census(REC / "armC_small" / "C4_small_cuda_hybrid_fp16_noiob_b8.json"),
            "C4_small_cuda_hybrid_fp16_iob_b16": slim_census(REC / "armC_small" / "C4_small_cuda_hybrid_fp16_iob_b16.json"),
            "pytorch_vs_rust_small_cpu_8passages": load_json(REC / "diag" / "pytorch_vs_rust_small_cpu.json"),
            "pytorch_vs_rust_small_cuda_8passages": load_json(REC / "diag" / "pytorch_vs_rust_small_cuda.json"),
            "small_vs_base_A1_shortrun": {
                "C2_strict": load_json(REC / "armC_small" / "C2_small_vs_base_A1.json"),
                "C4_hybrid_b8": load_json(REC / "armC_small" / "C4_small_vs_base_A1.json"),
            },
            "provider_placement_small_hybrid_b8": load_json(REC / "armC_small" / "C4_profile_diag.json").get("provider_placement"),
        },
        "arm_D_and_E_rescue_and_routing": {
            "D_small_hybrid_b8_rescue": slim_census(REC / "armsDE" / "D_small_hybrid_b8_rescue.json"),
            "D_small_hybrid_b16_rescue": slim_census(REC / "armsDE" / "D_small_hybrid_b16_rescue.json"),
            "E_small_selective_n1": slim_census(REC / "armsDE" / "E_small_selective_n1.json"),
            "E_small_selective_n2": slim_census(REC / "armsDE" / "E_small_selective_n2.json"),
            "E_small_selective_n3": slim_census(REC / "armsDE" / "E_small_selective_n3.json"),
            "B5_base_rescue": slim_census(REC / "armsDE" / "B5_base_rescue.json"),
            "B5_base_selective_n3": slim_census(REC / "armsDE" / "B5_base_selective_n3.json"),
            "parity_D_vs_BaseA1": load_json(REC / "armsDE" / "D_small_rescue_vs_base_A1.json"),
            "parity_E_n1_vs_D": load_json(REC / "armsDE" / "E_n1_vs_D_rescue.json"),
            "parity_E_n2_vs_D": load_json(REC / "armsDE" / "E_n2_vs_D_rescue.json"),
            "parity_E_n3_vs_D": load_json(REC / "armsDE" / "E_n3_vs_D_rescue.json"),
        },
        "vram_and_disk_footprints": load_json(REC / "vram_measurements.json"),
        "exploratory_gold_probe_36_passages": {
            "caveat": "Single-annotator exploratory gold (probe/gold.json, 160 entities); NOT human-adjudicated ground truth.",
            "scores": {
                k: {
                    kk: vv
                    for kk, vv in v.items()
                    if kk not in ("sample_fps", "sample_fns")
                }
                for k, v in load_json(REC / "gold_probe_scores.json")["arms"].items()
            },
        },
        "rejected_and_failed_attempts": [
            {
                "id": "B3a_B3b_B3c_full_fp16_boundary_head",
                "status": "REJECTED_PARITY_FAILURE",
                "symptom": "1,148 mentions vs 2,438 baseline (Jaccard 0.465, 1,300 dropped mentions).",
                "root_cause": "Converting gather_boundary head to FP16 caused catastrophic mask/logit overflow (isolated Head16(Enc16) vs Head32(Enc32) logit_max_diff = 205.26), whereas Encoder FP16 alone had max_abs = 0.0122.",
                "resolution": "Replaced with Hybrid Fp16EncFp32Head (encoder_fp16.onnx keep_io_types=True + FP32 gather_boundary), restoring 0.9951 Jaccard on Shortrun and 0.000 F1 delta on 36-passage gold probe.",
            },
            {
                "id": "B6_cuda_graph_capture",
                "status": "REJECTED_UNSUPPORTED_BY_ORT",
                "symptom": "ORT Session::Initialize returned error on encoder_fp16.onnx with cuda_graph=true.",
                "root_cause": "DeBERTa-v3 ONNX export contains 'If' control-flow nodes which CUDAExecutionProvider graph capture rejects.",
                "resolution": "Kept cuda_graph=false; achieved 4.18x (Base) and 6.48x (Small) GPU speedup via fused gather_boundary + length-sorted dynamic batching + Hybrid FP16 + GPU IoBinding.",
            },
            {
                "id": "B1_B2_initial_trailing_period_mismatch",
                "status": "FIXED_DEFECT",
                "symptom": "Initial B1/B2 runs had 21 span diffs vs Arm A1 (2,417/2,438 exact).",
                "root_cause": "fast_engine.rs appended a synthetic trailing '.' when absent, whereas gliner25-rs::BoundaryEngine passes text directly.",
                "resolution": "Removed synthetic trailing period in fast_engine.rs; strict FP32 parity jumped to 2,438/2,438 matched A1 mentions with max_delta=2.98e-6 (plus 2 extra 0.999-confidence 'Ryan' mentions recovered).",
            },
        ],
    }

    out_path = EXP / "RECEIPT-SUMMARY.json"
    out_path.write_text(json.dumps(summary, indent=2), encoding="utf-8")
    print(f"Wrote {out_path} ({out_path.stat().st_size} B, sha256={sha256_file(out_path)})")

    # Audit JSON file counts per leaf folder (must be <= 40 for Library indexing)
    print("\nLeaf folder JSON counts:")
    for folder in sorted({p.parent for p in EXP.rglob("*.json")}):
        cnt = len(list(folder.glob("*.json")))
        print(f"  {folder.relative_to(EXP)}: {cnt} .json files")


if __name__ == "__main__":
    main()
