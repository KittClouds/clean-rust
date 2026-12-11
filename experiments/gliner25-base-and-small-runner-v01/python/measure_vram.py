"""Measure clean peak RTX 3080 VRAM delta (via nvidia-smi) and disk footprints for Base vs Small."""
import json
import os
import subprocess
import tempfile
import time
from pathlib import Path

EXE = r"D:\phoenix-target-gliner25-small-v01\release\gliner25-fast-runner.exe"
BASE_MODEL = r"D:\phoenix-models\gliner2.5-base-v1-onnx-fast"
SMALL_MODEL = r"D:\phoenix-models\gliner2.5-small-v1-onnx-fast"
SCHEMA = r"C:\code land\clean-rust\experiments\phoenix-gliner25-eval\schemas\story-v1.json"
DOC = r"C:\code land\clean-rust\docs\shortrun.md"
OUT = Path(r"C:\code land\clean-rust\experiments\gliner25-base-and-small-runner-v01\receipts\vram_measurements.json")

ENV = os.environ.copy()
ENV["ORT_DYLIB_PATH"] = r"D:\phoenix-target-overgraph\forge-enoch-f01-gpu-runtime-20261128\ort130-gpu-nuget\extracted\runtimes\win-x64\native\onnxruntime.dll"
ENV["PATH"] = (
    r"D:\phoenix-target-overgraph\forge-enoch-f01-gpu-runtime-20261128\ort130-gpu-nuget\extracted\runtimes\win-x64\native;"
    r"D:\phoenix-target-overgraph\forge-enoch-f01-gpu-runtime-20261128\ort130-gpu-python\nvidia\cu13\bin\x86_64;"
    r"D:\phoenix-target-overgraph\forge-enoch-f01-gpu-runtime-20261128\ort130-gpu-python\nvidia\cudnn\bin;"
    + ENV["PATH"]
)


def query_vram_mib() -> int:
    out = subprocess.check_output(
        ["nvidia-smi", "--query-gpu=memory.used", "--format=csv,noheader,nounits"],
        text=True,
    ).strip()
    return int(out.splitlines()[0].strip())


def query_proc_vram_mib(pid: int) -> int:
    try:
        out = subprocess.check_output(
            ["nvidia-smi", "--query-compute-apps=pid,used_gpu_memory", "--format=csv,noheader,nounits"],
            text=True,
        ).strip()
        for line in out.splitlines():
            parts = [x.strip() for x in line.split(",")]
            if len(parts) == 2 and parts[0].isdigit() and int(parts[0]) == pid:
                if parts[1].isdigit():
                    return int(parts[1])
    except Exception:
        pass
    return 0


def measure(label: str, model: str, prec: str, bs: int, tmp: Path) -> dict:
    time.sleep(0.5)
    base_mib = query_vram_mib()
    cmd = [
        EXE, "fast-census",
        "--arm", label,
        "--model", model,
        "--schema", SCHEMA,
        "--document", DOC,
        "--output-jsonl", str(tmp / f"{label}.jsonl"),
        "--receipt", str(tmp / f"{label}.json"),
        "--device", "cuda",
        "--precision", prec,
        "--io-binding", "true",
        "--batch-size", str(bs),
        "--warmup", "1",
        "--runs", "2",
    ]
    p = subprocess.Popen(cmd, env=ENV, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    peak_total = base_mib
    peak_proc = 0
    while p.poll() is None:
        cur = query_vram_mib()
        if cur > peak_total:
            peak_total = cur
        pm = query_proc_vram_mib(p.pid)
        if pm > peak_proc:
            peak_proc = pm
        time.sleep(0.05)
    out, err = p.communicate()
    if p.returncode != 0:
        raise RuntimeError(f"{label} failed ({p.returncode}): {err}")
    delta = peak_total - base_mib
    row = {
        "label": label,
        "precision": prec,
        "batch_size": bs,
        "baseline_gpu_mib": base_mib,
        "peak_gpu_mib": peak_total,
        "delta_gpu_mib": delta,
        "peak_process_vram_mib": peak_proc,
        "stdout": out.strip(),
    }
    print(f"VRAM [{label}]: delta=+{delta} MiB (peak={peak_total}, base={base_mib}, proc={peak_proc} MiB) | {out.strip()}")
    return row


def dir_bundle_bytes(model_dir: Path, enc_name: str, head_suffix: str) -> dict:
    enc_b = (model_dir / enc_name).stat().st_size
    tok_b = (model_dir / "tokenizer.json").stat().st_size
    heads = list(model_dir.glob(f"gather_boundary_L*{head_suffix}.onnx"))
    heads_b = sum(h.stat().st_size for h in heads)
    used_heads = [model_dir / f"gather_boundary_L{b}{head_suffix}.onnx" for b in (128, 256, 320, 384)]
    used_heads_b = sum(h.stat().st_size for h in used_heads if h.exists())
    return {
        "encoder_bytes": enc_b,
        "all_7_heads_bytes": heads_b,
        "active_4_heads_bytes": used_heads_b,
        "tokenizer_bytes": tok_b,
        "total_bundle_bytes": enc_b + heads_b + tok_b,
        "total_bundle_mib": round((enc_b + heads_b + tok_b) / (1024 * 1024), 2),
    }


def main():
    with tempfile.TemporaryDirectory(prefix="gliner25_vram_") as td:
        tmp = Path(td)
        rows = [
            measure("Base_FP32_B8", BASE_MODEL, "fp32", 8, tmp),
            measure("Base_HybridFP16_B8", BASE_MODEL, "fp16-enc-fp32-head", 8, tmp),
            measure("Small_FP32_B8", SMALL_MODEL, "fp32", 8, tmp),
            measure("Small_HybridFP16_B8", SMALL_MODEL, "fp16-enc-fp32-head", 8, tmp),
            measure("Small_HybridFP16_B16", SMALL_MODEL, "fp16-enc-fp32-head", 16, tmp),
        ]
    bundles = {
        "base_fp32_fast": dir_bundle_bytes(Path(BASE_MODEL), "encoder_fp32.onnx", "_fp32"),
        "base_hybrid_fp16_fast": dir_bundle_bytes(Path(BASE_MODEL), "encoder_fp16.onnx", "_fp32"),
        "small_fp32_fast": dir_bundle_bytes(Path(SMALL_MODEL), "encoder_fp32.onnx", "_fp32"),
        "small_hybrid_fp16_fast": dir_bundle_bytes(Path(SMALL_MODEL), "encoder_fp16.onnx", "_fp32"),
    }
    OUT.write_text(json.dumps({"vram_runs": rows, "disk_bundles": bundles}, indent=2), encoding="utf-8")
    print("\nDisk bundles (MiB):", {k: v["total_bundle_mib"] for k, v in bundles.items()})


if __name__ == "__main__":
    main()
