#!/usr/bin/env python3
"""Iteration 0 Step 4: Subprocess-isolated RTX 3080 & CPU feasibility micro-benchmark for UltraBERT-150M and LFM3-1.7B-Base."""
from __future__ import annotations

import argparse
import json
import os
import statistics
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(r"c:\code land\clean-rust")
EXP_DIR = Path(__file__).resolve().parent
ARTIFACTS_DIR = EXP_DIR / "artifacts"
HF_CACHE_DIR = EXP_DIR / ".hf_cache"

UB_MODEL_DIR = Path(r"C:\phoenix-target-overgraph\ff-ub-01-20261014-v01\model")
LFM3_MODEL_DIR = ROOT / "experiments" / "ff-lfm3-00" / "model"
RT00_DIR = ROOT / "experiments" / "fabrique-runtime-00"

SAMPLE_PROMPTS = [
    "Query: Which backend service reverted the database schema migration after the regional failover completed in the production custody ledger during scheduled maintenance? | Candidate replacement: replace 'reverted' with 'undid' (field: query)",
    "Query: Why was the custodian credential revoked by the automated security monitor after the stale session token replay alert fired twice yesterday? | Candidate replacement: replace 'revoked' with 'rescinded' (field: query)",
    "Query: Show engineering telemetry notes explaining why p99 tail latency spiked above four hundred milliseconds during cold batch index initialization. | Candidate replacement: replace 'latency' with 'delay' (field: query)",
    "Query: Did the verification worker cache the SHA256 checkpoint digest before sealing the read-only development partition manifest on disk? | Candidate replacement: replace 'digest' with 'checksum' (field: query)",
    "Query: Check the Rust memory allocator benchmark comparing stack-allocated query scratch buffers against heap-allocated posting accumulators on BEIR. | Candidate replacement: replace 'rust' with 'corrosion' (field: query)",
    "Query: Inspect the sealed manifest custody bank ledger to determine which historical revision superseded the initial October draft policy rule. | Candidate replacement: replace 'bank' with 'riverbank' (field: query)",
    "Query: Verify the cryptographic seal attached to the append-only judgment ledger before authorizing downstream scoring or replay verification runs. | Candidate replacement: replace 'seal' with 'pinniped' (field: query)",
    "Query: Measure batch encoding charge overhead across mixed-length CUDA tensor batches when companion padding slots are deduplicated before inference. | Candidate replacement: replace 'charge' with 'indictment' (field: query)",
    "Query: Did Golden Path transfer custodial ownership of the Phoenix retrieval experiment track to Neon prior to the November planning checkpoint? | Candidate replacement: replace 'transfer' with 'receive' (field: query)",
    "Query: Which runtime crate depends directly on phoenix-lexical-qps for bounded positional scoring and exact-identifier protection during retrieval? | Candidate replacement: replace 'depends' with 'supports' (field: query)",
    "Query: Confirm whether Alice currently holds the Amber Key according to the verified inspection report signed by both independent auditors. | Candidate replacement: replace 'holds' with 'lacks' (field: query)",
    "Query: List mandatory release qualification gates that must pass cleanly before any experimental ranking model replaces the QPS V2.01 incumbent. | Candidate replacement: replace 'must' with 'may' (field: query)",
    "Query: What is the current active lexical ranking configuration used by the production coordinator when assembling bounded 32 KiB context windows? | Candidate replacement: replace 'current' with 'former' (field: query)",
    "Query: Show the active workspace policy governing single-token expansion group weights and protected identifier bypass behavior during search. | Candidate replacement: replace 'active' with 'deprecated' (field: query)",
    "Query: Identify every relevant passage explaining how dual-depth convolutional and global-attention features separate active from passive predicate voice. | Candidate replacement: replace 'active' with 'energetic' (field: query)",
    "Query: Retrieve all diagnostic traces showing why conservative tree leaves abstained across every candidate pair during the earlier P1P3E1 transport run. | Candidate replacement: replace 'abstained' with 'refrained' (field: query)",
]


def query_nvidia_smi() -> dict:
    try:
        proc = subprocess.run(
            [
                "nvidia-smi",
                "--query-gpu=name,memory.total,memory.used,memory.free,driver_version",
                "--format=csv,noheader,nounits",
            ],
            capture_output=True,
            text=True,
            check=True,
        )
        line = proc.stdout.strip().splitlines()[0]
        parts = [p.strip() for p in line.split(",")]
        return {
            "gpu_name": parts[0],
            "memory_total_mib": int(parts[1]),
            "memory_used_mib": int(parts[2]),
            "memory_free_mib": int(parts[3]),
            "driver_version": parts[4],
        }
    except Exception as exc:
        return {"error": str(exc)}


def summarize_ms(values_ms: list[float]) -> dict:
    s = sorted(values_ms)
    p95_idx = min(len(s) - 1, max(0, int((0.95 * len(s)) + 0.999999) - 1))
    return {
        "n_reps": len(s),
        "min_ms": round(s[0], 3),
        "median_ms": round(statistics.median(s), 3),
        "p95_ms": round(s[p95_idx], 3),
        "max_ms": round(s[-1], 3),
    }


def setup_hf_env() -> None:
    (HF_CACHE_DIR / "hub").mkdir(parents=True, exist_ok=True)
    (HF_CACHE_DIR / "modules").mkdir(parents=True, exist_ok=True)
    os.environ["HF_HOME"] = str(HF_CACHE_DIR)
    os.environ["HF_HUB_CACHE"] = str(HF_CACHE_DIR / "hub")
    os.environ["HF_MODULES_CACHE"] = str(HF_CACHE_DIR / "modules")
    os.environ["TRANSFORMERS_CACHE"] = str(HF_CACHE_DIR / "hub")


def run_ultrabert_worker(device: str, dtype_name: str) -> dict:
    setup_hf_env()
    import torch
    from transformers import AutoModelForMaskedLM, AutoTokenizer

    if device == "cpu":
        torch.set_num_threads(4)
    else:
        allow_tf32 = False
        torch.backends.cuda.matmul.allow_tf32 = allow_tf32
        torch.backends.cudnn.allow_tf32 = allow_tf32

    dtype = torch.float32 if dtype_name == "fp32" else torch.bfloat16
    t_load0 = time.perf_counter()
    tok = AutoTokenizer.from_pretrained(str(UB_MODEL_DIR), local_files_only=True)
    wrapper, loading_info = AutoModelForMaskedLM.from_pretrained(
        str(UB_MODEL_DIR),
        local_files_only=True,
        trust_remote_code=True,
        dtype=dtype,
        attn_implementation="sdpa",
        use_kernels=False,
        output_loading_info=True,
    )
    if loading_info.get("missing_keys") or loading_info.get("mismatched_keys"):
        raise RuntimeError(f"Unexpected UltraBERT loading keys: {loading_info}")
    model = wrapper.ultrabert
    n_params = sum(p.numel() for p in model.parameters())
    if n_params != 151_032_576:
        raise RuntimeError(f"Expected 151032576 params, got {n_params}")
    for p in model.parameters():
        p.requires_grad_(False)
    model.eval().to(device)
    del wrapper
    if device == "cuda":
        torch.cuda.synchronize()
    load_seconds = time.perf_counter() - t_load0

    token_lengths = [len(tok(p, add_special_tokens=True)["input_ids"]) for p in SAMPLE_PROMPTS]
    batch_sizes = [1, 4, 8, 16] if device == "cuda" else [1, 4, 8]
    batches_out = {}

    for bs in batch_sizes:
        texts = SAMPLE_PROMPTS[:bs]
        if device == "cuda":
            torch.cuda.reset_peak_memory_stats()

        e2e_times = []
        fwd_times = []
        for rep in range(12):  # 2 warmup + 10 timed
            t_e2e0 = time.perf_counter()
            enc = tok(texts, padding=True, truncation=False, return_tensors="pt")
            enc_dev = {k: v.to(device) for k, v in enc.items()}
            if device == "cuda":
                torch.cuda.synchronize()
            t_fwd0 = time.perf_counter()
            with torch.inference_mode():
                out = model(**enc_dev).last_hidden_state
                mask = enc_dev["attention_mask"].unsqueeze(-1)
                pooled = (out.float() * mask).sum(1) / mask.sum(1)
            if device == "cuda":
                torch.cuda.synchronize()
            t_fwd1 = time.perf_counter()
            _ = pooled.cpu()
            t_e2e1 = time.perf_counter()

            if rep >= 2:
                e2e_times.append((t_e2e1 - t_e2e0) * 1000.0)
                fwd_times.append((t_fwd1 - t_fwd0) * 1000.0)

        e2e_stats = summarize_ms(e2e_times)
        fwd_stats = summarize_ms(fwd_times)
        batches_out[str(bs)] = {
            "batch_size": bs,
            "padded_seq_len": int(enc["input_ids"].shape[1]),
            "end_to_end": e2e_stats,
            "forward_and_pool_only": fwd_stats,
            "ms_per_candidate_e2e_median": round(e2e_stats["median_ms"] / bs, 3),
            "ms_per_candidate_e2e_p95": round(e2e_stats["p95_ms"] / bs, 3),
            "ms_per_candidate_fwd_median": round(fwd_stats["median_ms"] / bs, 3),
            "peak_cuda_allocated_mib": round(torch.cuda.max_memory_allocated() / (1024**2), 2) if device == "cuda" else 0.0,
            "peak_cuda_reserved_mib": round(torch.cuda.max_memory_reserved() / (1024**2), 2) if device == "cuda" else 0.0,
        }

    return {
        "model": "dmis-lab/UltraBERT-150M",
        "device": device,
        "dtype": dtype_name,
        "encoder_parameters": n_params,
        "load_seconds": round(load_seconds, 3),
        "prompt_token_lengths": {
            "min": min(token_lengths),
            "max": max(token_lengths),
            "mean": round(statistics.mean(token_lengths), 2),
        },
        "batches": batches_out,
    }


def load_lfm3_config_local():
    from transformers.dynamic_module_utils import get_class_from_dynamic_module

    cfg_cls = get_class_from_dynamic_module(
        "configuration_lfm3.Lfm3Config",
        str(LFM3_MODEL_DIR),
        local_files_only=True,
    )
    cfg_cls._rope_type_labels = cfg_cls._attention_layer_types
    cfg_cls.ignore_keys_at_rope_validation = {"partial_rotary_factor"}
    orig_convert = cfg_cls.convert_rope_params_to_dict

    def _patched_convert(self, **kwargs):
        res = orig_convert(self, **kwargs)
        if isinstance(self.rope_parameters, dict) and "full_attention" in self.rope_parameters:
            self.rope_parameters.pop("rope_theta", None)
            self.rope_parameters.pop("partial_rotary_factor", None)
        return res

    cfg_cls.convert_rope_params_to_dict = _patched_convert
    cfg = cfg_cls.from_pretrained(str(LFM3_MODEL_DIR), local_files_only=True)
    raw_cfg = json.loads((LFM3_MODEL_DIR / "config.json").read_text(encoding="utf-8"))
    cfg.layer_types = list(raw_cfg["layer_types"])
    return cfg


def run_lfm3_worker(device: str, dtype_name: str) -> dict:
    setup_hf_env()
    import torch
    import transformers.utils as _tf_utils
    import transformers.utils.import_utils as _tf_import_utils

    # Keep Lfm3ShortConv on native PyTorch nn.Conv1d without spawning tcc.exe.
    _tf_import_utils._triton_available = False
    _tf_utils.is_triton_available = lambda: False

    from transformers import AutoModelForCausalLM, AutoTokenizer

    if device == "cpu":
        torch.set_num_threads(4)

    dtype = torch.bfloat16 if dtype_name == "bf16" else torch.float32
    t_load0 = time.perf_counter()
    lfm3_cfg = load_lfm3_config_local()
    tok = AutoTokenizer.from_pretrained(
        str(LFM3_MODEL_DIR),
        config=lfm3_cfg,
        local_files_only=True,
    )
    if tok.pad_token_id is None:
        tok.pad_token_id = tok.eos_token_id
    wrapper, loading_info = AutoModelForCausalLM.from_pretrained(
        str(LFM3_MODEL_DIR),
        config=lfm3_cfg,
        local_files_only=True,
        trust_remote_code=True,
        dtype=dtype,
        output_loading_info=True,
    )
    if (
        loading_info.get("missing_keys")
        or loading_info.get("mismatched_keys")
        or loading_info.get("unexpected_keys")
    ):
        raise RuntimeError(f"Unexpected LFM3 loading keys: {loading_info}")
    model = wrapper.model
    backbone_params = sum(p.numel() for p in model.parameters())
    for p in model.parameters():
        p.requires_grad_(False)
    model.eval().to(device)
    del wrapper
    if device == "cuda":
        torch.cuda.synchronize()
    load_seconds = time.perf_counter() - t_load0

    token_lengths = [len(tok(p, add_special_tokens=True)["input_ids"]) for p in SAMPLE_PROMPTS]
    batches_out = {}

    def run_dual_depth_once(texts: list[str]) -> tuple[float, float, int]:
        t_e2e0 = time.perf_counter()
        enc = tok(texts, padding=True, truncation=False, return_tensors="pt")
        input_ids = enc["input_ids"].to(device)
        attention_mask = enc["attention_mask"].to(device)
        captured = {}
        handles = [
            model.layers[13].register_forward_hook(lambda _m, _a, out: captured.__setitem__("L14_conv", out.detach())),
            model.layers[14].register_forward_hook(lambda _m, _a, out: captured.__setitem__("L15_global", out.detach())),
        ]
        try:
            if device == "cuda":
                torch.cuda.synchronize()
            t_fwd0 = time.perf_counter()
            with torch.inference_mode():
                _ = model(input_ids=input_ids, attention_mask=attention_mask, use_cache=False)
                mask = attention_mask.unsqueeze(-1)
                denom = mask.sum(1).clamp(min=1)
                p14 = (captured["L14_conv"].float() * mask).sum(1) / denom
                p15 = (captured["L15_global"].float() * mask).sum(1) / denom
                dual = torch.cat([p14, p15], dim=-1)
            if device == "cuda":
                torch.cuda.synchronize()
            t_fwd1 = time.perf_counter()
            _ = dual.cpu()
        finally:
            for h in handles:
                h.remove()
        t_e2e1 = time.perf_counter()
        return (t_e2e1 - t_e2e0) * 1000.0, (t_fwd1 - t_fwd0) * 1000.0, int(enc["input_ids"].shape[1])

    if device == "cuda":
        for bs in (1, 4, 8):
            texts = SAMPLE_PROMPTS[:bs]
            torch.cuda.reset_peak_memory_stats()
            e2e_times = []
            fwd_times = []
            seq_len = 0
            for rep in range(12):  # 2 warmup + 10 timed
                e2e_ms, fwd_ms, seq_len = run_dual_depth_once(texts)
                if rep >= 2:
                    e2e_times.append(e2e_ms)
                    fwd_times.append(fwd_ms)
            e2e_stats = summarize_ms(e2e_times)
            fwd_stats = summarize_ms(fwd_times)
            batches_out[str(bs)] = {
                "batch_size": bs,
                "padded_seq_len": seq_len,
                "end_to_end": e2e_stats,
                "forward_and_pool_only": fwd_stats,
                "ms_per_candidate_e2e_median": round(e2e_stats["median_ms"] / bs, 3),
                "ms_per_candidate_e2e_p95": round(e2e_stats["p95_ms"] / bs, 3),
                "ms_per_candidate_fwd_median": round(fwd_stats["median_ms"] / bs, 3),
                "peak_cuda_allocated_mib": round(torch.cuda.max_memory_allocated() / (1024**2), 2),
                "peak_cuda_reserved_mib": round(torch.cuda.max_memory_reserved() / (1024**2), 2),
            }
    else:
        # Guarded single B=1 probe on CPU.
        e2e_ms, fwd_ms, seq_len = run_dual_depth_once(SAMPLE_PROMPTS[:1])
        e2e_times = [e2e_ms]
        fwd_times = [fwd_ms]
        guarded_stopped = e2e_ms > 10_000.0
        if not guarded_stopped:
            for _ in range(2):
                e2, fw, _ = run_dual_depth_once(SAMPLE_PROMPTS[:1])
                e2e_times.append(e2)
                fwd_times.append(fw)
        batches_out["1"] = {
            "batch_size": 1,
            "padded_seq_len": seq_len,
            "guarded_single_call_exceeded_10s": guarded_stopped,
            "end_to_end": summarize_ms(e2e_times),
            "forward_and_pool_only": summarize_ms(fwd_times),
        }

    return {
        "model": "LiquidAI/LFM3-1.7B-Base (dual-depth L14_conv + L15_global)",
        "device": device,
        "dtype": dtype_name,
        "backbone_parameters": backbone_params,
        "load_seconds": round(load_seconds, 3),
        "prompt_token_lengths": {
            "min": min(token_lengths),
            "max": max(token_lengths),
            "mean": round(statistics.mean(token_lengths), 2),
        },
        "batches": batches_out,
    }


def run_lane_subprocess(lane: str) -> dict:
    gpu_before = query_nvidia_smi()
    with tempfile.NamedTemporaryFile(suffix=".json", delete=False) as tf:
        tmp_path = Path(tf.name)
    try:
        proc = subprocess.run(
            [sys.executable, __file__, "--worker", lane, "--worker-out", str(tmp_path)],
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
        )
        if proc.returncode != 0:
            raise RuntimeError(
                f"Feasibility worker {lane} failed (rc={proc.returncode}):\n{proc.stdout}\n{proc.stderr}"
            )
        payload = json.loads(tmp_path.read_text(encoding="utf-8"))
        payload["nvidia_smi_before_subprocess"] = gpu_before
        return payload
    finally:
        tmp_path.unlink(missing_ok=True)


def collect_runtime00_info() -> dict:
    exe = RT00_DIR / "target" / "release" / "fabrique-runtime-00.exe"
    parity_path = RT00_DIR / "artifacts" / "twin_parity_report.json"
    parity = json.loads(parity_path.read_text(encoding="utf-8"))
    modes_summary = {}
    for mode in ("voice", "hybrid_full", "hybrid_checked"):
        m = parity["modes"][mode]
        modes_summary[mode] = {
            "rust_cpu_ms_per_premise": m["bench_rust"]["ms_per_premise"],
            "python_cpu_ms_per_premise": m["bench_python"]["ms_per_premise"],
            "premises_benchmarked": m["bench_rust"]["premises"],
        }
    return {
        "release_exe_present": exe.is_file(),
        "release_exe_path": str(exe),
        "source_report": str(parity_path),
        "readout_only_cpu_benchmarks": modes_summary,
        "note": "Readout-only latency over pre-extracted L14+L15 features; end-to-end raw-text execution adds LFM3 extraction latency above.",
    }


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--worker", type=str, default=None)
    parser.add_argument("--worker-out", type=Path, default=None)
    args = parser.parse_args()

    if args.worker is not None:
        dispatch = {
            "ultrabert_gpu_fp32": lambda: run_ultrabert_worker("cuda", "fp32"),
            "ultrabert_gpu_bf16": lambda: run_ultrabert_worker("cuda", "bf16"),
            "ultrabert_cpu_fp32": lambda: run_ultrabert_worker("cpu", "fp32"),
            "lfm3_gpu_bf16": lambda: run_lfm3_worker("cuda", "bf16"),
            "lfm3_cpu_bf16": lambda: run_lfm3_worker("cpu", "bf16"),
        }
        res = dispatch[args.worker]()
        args.worker_out.write_text(json.dumps(res, indent=2, sort_keys=True), encoding="utf-8")
        return 0

    ARTIFACTS_DIR.mkdir(parents=True, exist_ok=True)
    lanes = {}
    for lane in (
        "ultrabert_gpu_fp32",
        "ultrabert_gpu_bf16",
        "ultrabert_cpu_fp32",
        "lfm3_gpu_bf16",
        "lfm3_cpu_bf16",
    ):
        print(f"Running isolated subprocess lane: {lane} ...", flush=True)
        lanes[lane] = run_lane_subprocess(lane)
        print(f"  done {lane} (load={lanes[lane]['load_seconds']}s)", flush=True)

    output = {
        "schema": "phoenix.contextual_retrieval.feasibility_benchmark/v1",
        "generated_at_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "lanes": lanes,
        "fabrique_runtime_00_readout": collect_runtime00_info(),
    }
    out_path = ARTIFACTS_DIR / "feasibility_benchmark.json"
    out_path.write_text(json.dumps(output, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(f"Wrote {out_path}", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
