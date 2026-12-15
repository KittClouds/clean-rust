"""Short, training-only LoRA runtime/memory benchmark; never saves weights."""
from __future__ import annotations

import hashlib
import json
import os
import subprocess
import sys
import time
from pathlib import Path

os.environ.update(HF_HUB_OFFLINE="1", TRANSFORMERS_OFFLINE="1",
                  TOKENIZERS_PARALLELISM="false")
sys.dont_write_bytecode = True

ROOT = Path(__file__).resolve().parent
SSA = ROOT.parent
D05 = SSA / "ssa-d05"
D08B = Path(r"C:\phoenix-target-overgraph\ssa-d08-predicate-anchored-20261018-v03")
MODEL = Path(r"D:\codex-runs\encoder-contrast-01\models\LFM2.5-Encoder-230M")
WEIGHTS_SHA256 = "e2365f4805d311697d46c9aa326e50862466dab0b62c94b67c22b61aa779e45d"
TRAIN_SHA256 = {
    "TRAIN-INPUTS.jsonl": "98e1e11ceb37d150f08d80d25e7397abac48c90edc9c99a3bd31c0cbf3fcd2e8",
    "TRAIN-SPANS.jsonl": "1bcd514a7e6ec0bd9d62d5e0abe718f0d5ab987ab35410cd291b5dbb83b97f01",
    "TRAIN-TARGETS.jsonl": "7d165b835a31c1b4dc2cc74e3bf9af747ffc2c03ac2502677934ec53764fcfc2",
}
RANK = 4
ALPHA = 8
BATCH_SIZE = 16
BENCH_STEPS = 8
WARMUP_STEPS = 2
PROPOSED_STEPS_PER_FIT = 512
SEED = 101
MAX_ALLOWED_FREE_GIB = 5.0
MAX_PEAK_ALLOCATED_GIB = 4.0
MAX_TOTAL_WALL_SECONDS = 2700


def sha(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def read_jsonl(path: Path) -> list[dict]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line]


def gpu_snapshot() -> dict:
    output = subprocess.run(
        ["nvidia-smi", "--query-gpu=name,memory.total,memory.free,utilization.gpu",
         "--format=csv,noheader,nounits"], check=True, capture_output=True, text=True).stdout.strip()
    fields = [part.strip() for part in output.splitlines()[0].split(",")]
    return {"name": fields[0], "memory_total_mib": int(fields[1]),
            "memory_free_mib": int(fields[2]), "utilization_percent": int(fields[3])}


def token_indexes(offsets: list[tuple[int, int]], spans: list[list[int]]) -> list[int]:
    result = []
    for index, (start, end) in enumerate(offsets):
        if end > start and any(start < span_end and span_start < end
                               for span_start, span_end in spans):
            result.append(index)
    if not result:
        raise ValueError("BENCH_SPAN_WITHOUT_TOKEN")
    return result


def build_train_batch(tokenizer, rows: list[dict], span_rows: list[dict],
                      target_rows: list[dict], device, torch):
    span_by_id = {row["id"]: row for row in span_rows}
    target_by_id = {row["id"]: row for row in target_rows}
    if len(rows) != 64 or set(span_by_id) != {r["id"] for r in rows} or set(target_by_id) != {r["id"] for r in rows}:
        raise ValueError("BENCH_TRAIN_ALIGNMENT")
    encoded_rows = []
    role_indexes = []
    labels = []
    for row in rows[:BATCH_SIZE]:
        tokenized = tokenizer(
            "Reference time: " + row["reference_time"]["value"] + "\n" + row["text"],
            return_offsets_mapping=True, truncation=False)
        offsets_raw = tokenized.pop("offset_mapping")
        prefix_length = len("Reference time: " + row["reference_time"]["value"] + "\n")
        offsets = [(max(0, a - prefix_length), max(0, b - prefix_length))
                   if b > prefix_length else (0, 0) for a, b in offsets_raw]
        spans = span_by_id[row["id"]]["entity_spans"]
        if set(spans) != {"e0", "e1"}:
            raise ValueError("BENCH_ENTITY_SPAN_KEYS")
        role_indexes.append((token_indexes(offsets, spans["e0"]),
                             token_indexes(offsets, spans["e1"])))
        encoded_rows.append(tokenized["input_ids"])
        labels.append(int(target_by_id[row["id"]]["target_class"]))

    width = max(map(len, encoded_rows))
    ids = torch.full((len(encoded_rows), width), tokenizer.pad_token_id, dtype=torch.long)
    mask = torch.zeros_like(ids)
    for index, tokens in enumerate(encoded_rows):
        ids[index, :len(tokens)] = torch.tensor(tokens, dtype=torch.long)
        mask[index, :len(tokens)] = 1
    return ids.to(device), mask.to(device), role_indexes, torch.tensor(labels, device=device)


def make_lora(base, torch, rank: int = RANK, alpha: int = ALPHA):
    from torch import nn
    import torch.nn.functional as F

    class LoRALinear(nn.Module):
        def __init__(self, linear):
            super().__init__()
            self.base = linear
            self.base.requires_grad_(False)
            self.a = nn.Parameter(torch.empty(rank, linear.in_features,
                                               device=linear.weight.device,
                                               dtype=linear.weight.dtype))
            self.b = nn.Parameter(torch.zeros(linear.out_features, rank,
                                               device=linear.weight.device,
                                               dtype=linear.weight.dtype))
            nn.init.kaiming_uniform_(self.a, a=5 ** 0.5)
            self.scale = alpha / rank

        def forward(self, x):
            return self.base(x) + F.linear(F.linear(x, self.a), self.b) * self.scale

    return LoRALinear


def attach_lora(encoder, torch) -> tuple[list[torch.nn.Parameter], list[str]]:
    from transformers.models.lfm2.modeling_lfm2 import Lfm2Attention

    lora_type = make_lora(None, torch)
    attention = [(name, module) for name, module in encoder.named_modules()
                 if isinstance(module, Lfm2Attention)]
    if len(attention) < 2:
        raise ValueError("BENCH_EXPECTED_FULL_ATTENTION_BLOCKS")
    selected = attention[-2:]
    names = []
    trainable = []
    for name, module in selected:
        for projection_name in ("q_proj", "v_proj"):
            base = getattr(module, projection_name)
            wrapped = lora_type(base)
            setattr(module, projection_name, wrapped)
            trainable.extend((wrapped.a, wrapped.b))
            names.append(f"{name}.{projection_name}")
    if sum(parameter.numel() for parameter in trainable) != 28672:
        raise ValueError("BENCH_LORA_PARAMETER_COUNT")
    return trainable, names


def differentiable_pair_features(hidden, mask, role_indexes, projection_ctx, projection_entity, torch):
    rows = []
    for batch_index, (first_indexes, second_indexes) in enumerate(role_indexes):
        sequence = hidden[batch_index].float()
        valid = mask[batch_index].bool()
        context = sequence[valid].mean(0) @ projection_ctx
        first = sequence[first_indexes].mean(0) @ projection_entity
        second = sequence[second_indexes].mean(0) @ projection_entity
        forward = torch.cat((context, first, second, first * second, first - second))
        reverse = torch.cat((context, second, first, second * first, second - first))
        rows.append(torch.stack((forward, reverse)))
    return torch.stack(rows)


def run() -> dict:
    start = time.perf_counter()
    gpu = gpu_snapshot()
    if gpu["memory_free_mib"] < int(MAX_ALLOWED_FREE_GIB * 1024):
        raise RuntimeError("SAFE_GPU_PREFLIGHT_LOW_FREE_MEMORY")
    if gpu["utilization_percent"] >= 60:
        raise RuntimeError("SAFE_GPU_PREFLIGHT_BUSY_DEVICE")
    for filename, expected in TRAIN_SHA256.items():
        if sha(D08B / filename) != expected:
            raise ValueError("BENCH_TRAIN_SOURCE_HASH:" + filename)
    if sha(MODEL / "model.safetensors") != WEIGHTS_SHA256:
        raise ValueError("BENCH_ENCODER_WEIGHTS_HASH")
    rows = read_jsonl(D08B / "TRAIN-INPUTS.jsonl")
    spans = read_jsonl(D08B / "TRAIN-SPANS.jsonl")
    targets = read_jsonl(D08B / "TRAIN-TARGETS.jsonl")
    if len(rows) != 64:
        raise ValueError("BENCH_TRAIN_ROWS")

    import torch
    import torch.nn.functional as F
    from transformers import AutoModelForMaskedLM, AutoTokenizer
    from readouts_d05 import make_projections

    torch.set_num_threads(1)
    torch.manual_seed(SEED)
    torch.cuda.set_device(0)
    device = torch.device("cuda:0")
    tokenizer = AutoTokenizer.from_pretrained(
        MODEL, local_files_only=True, trust_remote_code=True)
    ids, mask, role_indexes, labels = build_train_batch(
        tokenizer, rows, spans, targets, device, torch)
    load_start = time.perf_counter()
    wrapper, info = AutoModelForMaskedLM.from_pretrained(
        MODEL, local_files_only=True, trust_remote_code=True,
        attn_implementation="eager", dtype=torch.float32, output_loading_info=True)
    if any(info.get(key) for key in ("missing_keys", "unexpected_keys", "mismatched_keys")):
        raise ValueError("BENCH_MODEL_LOAD_KEY_MISMATCH")
    encoder = wrapper.lfm2.to(device).train()
    for parameter in encoder.parameters():
        parameter.requires_grad_(False)
    lora_parameters, adapted_modules = attach_lora(encoder, torch)
    projection_ctx, projection_entity = make_projections()
    projection_ctx = projection_ctx.to(device=device, dtype=torch.float32)
    projection_entity = projection_entity.to(device=device, dtype=torch.float32)
    head = torch.nn.Linear(640, 1, dtype=torch.float32, device=device)
    parameter_groups = [
        {"params": lora_parameters, "lr": 1e-4},
        {"params": list(head.parameters()), "lr": 2e-2},
    ]
    optimizer = torch.optim.AdamW(parameter_groups, weight_decay=1e-4)
    torch.cuda.synchronize()
    load_seconds = time.perf_counter() - load_start
    torch.cuda.reset_peak_memory_stats(device)
    step_seconds = []
    losses = []
    for step in range(WARMUP_STEPS + BENCH_STEPS):
        iteration_start = time.perf_counter()
        optimizer.zero_grad(set_to_none=True)
        with torch.autocast(device_type="cuda", dtype=torch.bfloat16):
            hidden = encoder(input_ids=ids, attention_mask=mask,
                             use_cache=False).last_hidden_state
            features = differentiable_pair_features(
                hidden, mask, role_indexes, projection_ctx, projection_entity, torch)
            logits = head(features).squeeze(-1)
            loss = F.cross_entropy(logits, labels)
        loss.backward()
        optimizer.step()
        torch.cuda.synchronize()
        losses.append(float(loss.detach().cpu()))
        if step >= WARMUP_STEPS:
            step_seconds.append(time.perf_counter() - iteration_start)

    peak_bytes = int(torch.cuda.max_memory_allocated(device))
    lora_parameter_count = sum(parameter.numel() for parameter in lora_parameters)
    readout_parameter_count = sum(parameter.numel() for parameter in head.parameters())
    torch.cuda.synchronize()
    post_gpu = gpu_snapshot()
    del optimizer, head, encoder, wrapper
    torch.cuda.empty_cache()
    median_step = float(np_median(step_seconds))
    p95_step = float(sorted(step_seconds)[max(0, int(0.95 * len(step_seconds)) - 1)])
    conservative_updates = 4 * 2 * PROPOSED_STEPS_PER_FIT
    projected_seconds = conservative_updates * p95_step
    derived_ceiling = min(MAX_TOTAL_WALL_SECONDS,
                          int(projected_seconds * 1.5 + 600 + 0.999))
    return {
        "identity": "SSA-CB-01-LORA-TRAINING-ONLY-BENCH-v01",
        "status": "SHORT_TRAINING_ONLY_RESOURCE_BENCHMARK",
        "evaluation_or_prediction_files_read": False,
        "source_files_read": ["D08B/TRAIN-INPUTS.jsonl", "D08B/TRAIN-SPANS.jsonl",
                              "D08B/TRAIN-TARGETS.jsonl", "local frozen encoder weights/config/code"],
        "source_sha256": {name: sha(D08B / name) for name in TRAIN_SHA256},
        "encoder_weights_sha256": WEIGHTS_SHA256,
        "encoder_custom_code_sha256": sha(MODEL / "modeling_lfm2_bidirectional.py"),
        "gpu_before": gpu,
        "gpu_after": post_gpu,
        "hardware": {"device": gpu["name"], "torch": torch.__version__,
                      "transformers": __import__("transformers").__version__},
        "treatment": {"method": "LoRA rank 4, alpha 8, dropout 0; q_proj and v_proj in final two full-attention blocks; base frozen",
                       "adapted_modules": adapted_modules,
                       "lora_trainable_parameters": lora_parameter_count,
                       "readout_parameters": readout_parameter_count,
                       "batch_size": BATCH_SIZE, "warmup_steps": WARMUP_STEPS,
                       "timed_steps": BENCH_STEPS, "precision": "bf16 autocast; fp32 base parameters and optimizer state",
                       "temporary_updates_discarded_without_checkpoint": True},
        "measurement": {"model_load_seconds": round(load_seconds, 4),
                        "timed_step_seconds": [round(x, 6) for x in step_seconds],
                        "median_step_seconds": round(median_step, 6),
                        "p95_step_seconds": round(p95_step, 6),
                        "peak_cuda_allocated_mib": round(peak_bytes / (1024 ** 2), 2),
                        "last_training_batch_loss_diagnostic_only": round(losses[-1], 6),
                        "total_benchmark_seconds": round(time.perf_counter() - start, 4)},
        "prospective_dose_estimate": {"steps_per_fit": PROPOSED_STEPS_PER_FIT,
                                      "seeds": 2, "treatment_runs": 2,
                                      "frozen_runs": 2,
                                      "conservative_equivalent_updates": conservative_updates,
                                      "projected_seconds_using_p95_for_all_four_runs": round(projected_seconds, 2),
                                      "derived_wall_ceiling_seconds": derived_ceiling,
                                      "hard_maximum_wall_ceiling_seconds": MAX_TOTAL_WALL_SECONDS,
                                      "hard_peak_allocated_vram_gib": MAX_PEAK_ALLOCATED_GIB,
                                      "no_go_if_projection_exceeds_hard_maximum": projected_seconds * 1.5 + 600 > MAX_TOTAL_WALL_SECONDS,
                                      "no_go_if_peak_allocated_vram_exceeds_cap": peak_bytes > MAX_PEAK_ALLOCATED_GIB * (1024 ** 3),
                                      "ceiling_formula": "min(2700s, ceil(1.5 * (4 runs * 512 updates * measured p95 step) + 600s))"},
        "no_model_or_optimizer_checkpoint_written": True,
    }


def np_median(values: list[float]) -> float:
    ordered = sorted(values)
    middle = len(ordered) // 2
    return ordered[middle] if len(ordered) % 2 else (ordered[middle - 1] + ordered[middle]) / 2


def main() -> None:
    result_path = ROOT / "RESOURCE-BENCHMARK-v01.json"
    failure_path = ROOT / "RESOURCE-BENCHMARK-FAILURE-v01.json"
    if result_path.exists() or failure_path.exists():
        raise FileExistsError("BENCHMARK_RECEIPT_EXISTS_PRESERVE_AND_VERSION")
    attempt = {"identity": "SSA-CB-01-LORA-TRAINING-ONLY-BENCH-v01",
               "status": "STARTED", "started_unix": time.time(),
               "gpu_before": gpu_snapshot(),
               "training_hashes": {name: sha(D08B / name) for name in TRAIN_SHA256}}
    (ROOT / "RESOURCE-BENCHMARK-STARTED-v01.json").write_text(
        json.dumps(attempt, indent=2) + "\n", encoding="utf-8")
    try:
        result = run()
        result["benchmark_script_sha256"] = sha(Path(__file__))
        result_path.write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
        attempt.update({"status": "COMPLETE", "result_sha256": sha(result_path),
                        "finished_unix": time.time()})
        (ROOT / "RESOURCE-BENCHMARK-STARTED-v01.json").write_text(
            json.dumps(attempt, indent=2) + "\n", encoding="utf-8")
        print(json.dumps(result, indent=2))
    except Exception as error:
        failure = {"identity": attempt["identity"], "status": "FAILED",
                   "error_type": type(error).__name__, "error": str(error),
                   "started_sha256": sha(ROOT / "RESOURCE-BENCHMARK-STARTED-v01.json"),
                   "failed_unix": time.time()}
        failure_path.write_text(json.dumps(failure, indent=2) + "\n", encoding="utf-8")
        raise


if __name__ == "__main__":
    main()
