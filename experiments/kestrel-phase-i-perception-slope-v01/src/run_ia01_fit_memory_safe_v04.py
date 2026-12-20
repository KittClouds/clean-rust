"""Run one paired-budget IA01 head fit from the frozen R13 feature cache.

The runner imports the immutable R13 loss/model implementation and replaces
only its span-negative sampler in the overlap_curriculum arm. It reads the
IA01 train_fit pack, never DEV targets, and writes a unique heavy-artifact run.
"""
from __future__ import annotations

import argparse
import collections
import gc
import hashlib
import json
import random
import sys
import time
from pathlib import Path

import numpy as np
import torch


ROOT = Path(__file__).resolve().parents[3]
PHASE = ROOT / "experiments" / "kestrel-phase-i-perception-slope-v01"
PILOT = ROOT / "experiments" / "ff-kestrel-00n" / "phase-b-r2-semantic-contract-reconciliation-v01" / "revisions" / "release-13" / "pilot"
HEAVY = Path(r"D:\kestrel-heavy\kestrel-phase-i-perception-slope-v01")
PACK = HEAVY / "partitions" / "IA01-TRAIN-DATA-V02_COMPONENT_ALLOCATION"
PARTITION = HEAVY / "partitions" / "TRAIN_ROOT_PARTITION_IA01_V04.json"
FEATURES = PILOT / "features" / "pretrained"
SEEDS = (101, 202, 303)
DEVICE = torch.device("cuda" if torch.cuda.is_available() else "cpu")


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def read_jsonl(path: Path) -> list[dict]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line]


def discard_unused_candidate_enumerations(built: dict) -> dict:
    built.pop("all_mention_candidates")
    built.pop("all_evidence_candidates")
    return built


def copy_final_layer_slice(mmap: np.ndarray, start: int, end: int) -> np.ndarray:
    """Copy only the final layer consumed by the frozen R13 K2 head."""
    return np.array(mmap[-1, start:end, :], copy=True)


def load_fit_samples(core) -> tuple[list[dict], list[dict]]:
    folder = PACK / "train_fit"
    inputs = read_jsonl(folder / "input.jsonl")
    targets = read_jsonl(folder / "target.jsonl")
    sources = read_jsonl(folder / "source_map.jsonl")
    index = read_jsonl(folder / "feature_index.jsonl")
    if not (len(inputs) == len(targets) == len(sources) == len(index)):
        raise ValueError("IA01 fit pack row counts differ")
    samples = []
    for inp, target, source, feature in zip(inputs, targets, sources, index, strict=True):
        ids = {row["document_id"] for row in (inp, target, source, feature)}
        if len(ids) != 1:
            raise ValueError("IA01 fit pack document identity mismatch")
        built = core.build_targets(
            inp["text"], target, feature["offsets_char"],
            max_mention_width=core.CFG["model"]["candidate_span_max_width_tokens"],
            max_evidence_width=core.CFG["model"]["evidence_candidate_span_max_width_tokens"],
        )
        # doc_losses reconstructs candidates from offsets/positives and never
        # reads these exhaustive lists. Drop them before retaining each sample.
        built = discard_unused_candidate_enumerations(built)
        samples.append({"input": inp, "target": target, "cache": feature, "built": built})
    return samples, index


def overlap_sampler(core, uniform_sampler):
    def sample(candidates, positives, count, seed, task, text_hash):
        if task != "span":
            return uniform_sampler(candidates, positives, count, seed, task, text_hash)
        negatives = [item for item in candidates if item not in positives]
        hard, easy = [], []
        for candidate in negatives:
            a, b = candidate
            overlaps = any(a < p_end and p_start < b for p_start, p_end in positives)
            (hard if overlaps else easy).append(candidate)
        rank = lambda item: core.stable_rank(seed, "span", text_hash, item)
        hard.sort(key=rank)
        easy.sort(key=rank)
        hard_count = min(64, len(hard), count)
        chosen = hard[:hard_count]
        remaining = count - len(chosen)
        chosen.extend(easy[:remaining])
        remaining = count - len(chosen)
        if remaining:
            chosen.extend(hard[hard_count:hard_count + remaining])
        if len(chosen) != min(count, len(negatives)):
            raise RuntimeError("overlap sampler did not fill its declared negative quota")
        return sorted(set(positives) | set(chosen))
    return sample


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--arm", choices=("uniform_control", "overlap_curriculum"), required=True)
    parser.add_argument("--seed", type=int, choices=SEEDS, required=True)
    args = parser.parse_args()
    if DEVICE.type != "cuda":
        raise RuntimeError("IA01 frozen-feature fits require the declared RTX 3080 CUDA runtime")
    if not torch.cuda.is_available():
        raise RuntimeError("CUDA unavailable")

    sys.path.insert(0, str(PILOT))
    import train_r13 as core  # immutable historical loss and optimizer implementation

    core.CFG = json.loads((PILOT / "DEV_PILOT_CONFIG_R13_V06.json").read_text(encoding="utf-8"))
    core.DEVICE = DEVICE
    uniform_sampler = core.sample_candidates
    if args.arm == "overlap_curriculum":
        core.sample_candidates = overlap_sampler(core, uniform_sampler)
    elif args.arm != "uniform_control":
        raise ValueError(args.arm)

    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False
    samples, fit_index = load_fit_samples(core)
    cache_receipt = json.loads((FEATURES / "FEATURE_CACHE_RECEIPT.json").read_text(encoding="utf-8"))
    if cache_receipt["feature_file_sha256"] != "719cb7e4a76deecb6eff2044eb2f50ec1edbbbfa05a49ff813aa04e7beb409d8":
        raise RuntimeError("frozen pretrained feature-cache identity mismatch")
    train_index = json.loads((FEATURES / "train-index.json").read_text(encoding="utf-8"))
    dev_index = json.loads((FEATURES / "dev-index.json").read_text(encoding="utf-8"))
    mmap = np.load(FEATURES / "features.f32.npy", mmap_mode="r")
    total_tokens = sum(item["length"] for item in train_index) + sum(item["length"] for item in dev_index)
    if mmap.shape != (cache_receipt["layers_saved"], total_tokens, 768):
        raise RuntimeError(f"feature shape differs from frozen cache receipt: {mmap.shape}")

    seed = args.seed
    torch.manual_seed(seed)
    torch.cuda.manual_seed_all(seed)
    random.seed(seed)
    np.random.seed(seed)
    model = core.R13Extractor().to(DEVICE)
    parameters = list(model.parameters())
    trainable = sum(param.numel() for param in parameters)
    if trainable != 1_609_082 or trainable >= 10_000_000:
        raise RuntimeError(f"unexpected trainable parameter count: {trainable}")
    optimizer = torch.optim.AdamW(
        parameters,
        lr=core.CFG["training"]["learning_rate"],
        weight_decay=core.CFG["training"]["weight_decay"],
    )
    loss_weights = core.CFG["training"]["task_loss_weights"]
    rng = random.Random(seed)
    order = list(range(len(samples)))
    rng.shuffle(order)
    cursor = 0
    updates = core.CFG["training"]["optimizer_updates_per_seed_condition"]
    batch_size = core.CFG["training"]["batch_documents"]
    torch.cuda.reset_peak_memory_stats()
    started = time.perf_counter()
    running = collections.defaultdict(list)
    final_batch_loss: float | None = None
    model.train()

    for step in range(1, updates + 1):
        if cursor + batch_size > len(order):
            rng.shuffle(order)
            cursor = 0
        batch_ids = order[cursor:cursor + batch_size]
        cursor += batch_size
        task_batch = collections.defaultdict(list)
        optimizer.zero_grad(set_to_none=True)
        for ix in batch_ids:
            sample = samples[ix]
            meta = fit_index[ix]
            start, end = meta["start"], meta["start"] + meta["length"]
            # R13's frozen K2 input is only the last cached layer. Copying all
            # 25 layers touched 25x more mapped feature data before discarding
            # 24 layers here.
            feature = torch.from_numpy(copy_final_layer_slice(mmap, start, end)).to(DEVICE)
            states = feature
            per = core.doc_losses(model, states, sample, seed)
            for task, vals in per.items():
                task_batch[task].extend(vals)
        parts = []
        for task, vals in task_batch.items():
            if task not in loss_weights:
                raise RuntimeError(f"unregistered loss task {task}")
            task_loss = torch.stack(vals).mean()
            parts.append(loss_weights[task] * task_loss)
            running[task].append(float(task_loss.detach().cpu()))
        if not parts:
            raise RuntimeError("empty training batch")
        loss = torch.stack(parts).sum()
        if not torch.isfinite(loss):
            raise RuntimeError(f"nonfinite loss at update {step}")
        loss.backward()
        torch.nn.utils.clip_grad_norm_(parameters, core.CFG["training"]["gradient_clip_norm"])
        optimizer.step()
        optimizer.zero_grad(set_to_none=True)
        if step % 100 == 0 or step == updates:
            observed_loss = float(loss.detach().cpu())
            if step == updates:
                final_batch_loss = observed_loss
            if step % 100 == 0:
                print(json.dumps({"arm": args.arm, "seed": seed, "step": step, "loss": observed_loss}), flush=True)
        # Release graph-bearing batch locals before constructing the next batch.
        del loss, parts, task_batch, task_loss, vals, task, per, sample, meta, feature, states
        if step % 25 == 0:
            gc.collect()

    elapsed = time.perf_counter() - started
    model.eval()
    out = HEAVY / "runs" / "IA01" / args.arm / f"seed-{seed}"
    if out.exists():
        raise FileExistsError(f"refusing to overwrite prior attempt: {out}")
    out.mkdir(parents=True)
    checkpoint = out / "checkpoint.pt"
    torch.save({"extractor": model.state_dict()}, checkpoint)
    partition = json.loads(PARTITION.read_text(encoding="utf-8"))
    receipt = {
        "schema": "kestrel-phase-i.ia01-head-fit-receipt.v1",
        "campaign": "kestrel-phase-i-perception-slope-v01",
        "arm": args.arm,
        "seed": seed,
        "updates": updates,
        "fit_documents": len(samples),
        "trainable_parameters": trainable,
        "encoder_updates": 0,
        "backbone_parameters_modified": False,
        "feature_cache_sha256": cache_receipt["feature_file_sha256"],
        "partition_manifest_sha256": sha256(PARTITION),
        "fit_pack_receipt_sha256": sha256(PACK / "PACK_RECEIPT.json"),
        "checkpoint_sha256": sha256(checkpoint),
        "r13_config_sha256": sha256(PILOT / "DEV_PILOT_CONFIG_R13_V06.json"),
        "r13_training_source_sha256": sha256(PILOT / "train_r13.py"),
        "ia01_runner_sha256": sha256(Path(__file__).resolve()),
        "sampler": "R13 stable SHA256 uniform; all losses and non-span samplers unchanged" if args.arm == "uniform_control" else "R13 stable SHA256 rank; retain positives; select up to 64 partial-overlap span negatives, fill to 128 from non-overlap then remaining overlap candidates",
        "elapsed_seconds": round(elapsed, 3),
        "updates_per_second": round(updates / elapsed, 4),
        "peak_vram_bytes": int(torch.cuda.max_memory_allocated()),
        "final_batch_loss": final_batch_loss,
        "mean_loss_by_task": {key: round(float(np.mean(values)), 6) for key, values in running.items()},
        "fit_component_count": partition["partitions"]["train_fit"]["component_count"],
        "dev_targets_read": False,
        "dev_used_for_selection": False,
        "tf32": False,
    }
    (out / "TRAINING_RECEIPT.json").write_text(json.dumps(receipt, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(receipt, sort_keys=True), flush=True)


if __name__ == "__main__":
    main()
