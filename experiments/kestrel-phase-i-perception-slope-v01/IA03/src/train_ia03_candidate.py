"""Train one IA03 mention-objective candidate from the frozen R13 cache."""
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
import torch.nn.functional as F


ROOT = Path(__file__).resolve().parents[4]
PHASE = ROOT / "experiments/kestrel-phase-i-perception-slope-v01"
IA03 = PHASE / "IA03"
REL = ROOT / "experiments/ff-kestrel-00n/phase-b-r2-semantic-contract-reconciliation-v01/revisions/release-13"
PILOT = REL / "pilot"
HEAVY = Path(r"D:\kestrel-heavy\kestrel-phase-i-perception-slope-v01")
PACK = HEAVY / "partitions/IA01-TRAIN-DATA-V02_COMPONENT_ALLOCATION"
FEATURES = PILOT / "features/pretrained"
CONTRACT = IA03 / "IA03_EXECUTION_CONTRACT_V01.json"
SEEDS = (101, 202, 303)
DEVICE = torch.device("cuda" if torch.cuda.is_available() else "cpu")


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def read_jsonl(path: Path) -> list[dict]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line]


def verify_frozen_sources(contract: dict) -> dict[str, str]:
    verified = {}
    for row in contract["source_bindings"]:
        path = Path(row["path"]) if Path(row["path"]).is_absolute() else ROOT / row["path"]
        got = sha256(path)
        if got != row["sha256"]:
            raise RuntimeError(f"pinned IA03 source hash mismatch: {path}")
        verified[row["path"]] = got
    for rel, expected in contract["data"]["train_split_file_hashes"].items():
        path = PACK / rel
        got = sha256(path)
        if got != expected:
            raise RuntimeError(f"pinned IA03 TRAIN split hash mismatch: {path}")
        verified[str(path)] = got
    return verified


def load_core():
    sys.path.insert(0, str(PILOT))
    import train_r13 as core  # noqa: PLC0415 - the frozen R13 implementation is intentionally imported by path
    core.CFG = json.loads((PILOT / "DEV_PILOT_CONFIG_R13_V06.json").read_text(encoding="utf-8"))
    core.DEVICE = DEVICE
    return core


def load_fit(core) -> tuple[list[dict], list[dict]]:
    folder = PACK / "train_fit"
    inputs = read_jsonl(folder / "input.jsonl")
    targets = read_jsonl(folder / "target.jsonl")
    sources = read_jsonl(folder / "source_map.jsonl")
    index = read_jsonl(folder / "feature_index.jsonl")
    if not (len(inputs) == len(targets) == len(sources) == len(index)):
        raise ValueError("IA03 fit pack row counts differ")
    samples = []
    for inp, target, source, feature in zip(inputs, targets, sources, index, strict=True):
        if len({r["document_id"] for r in (inp, target, source, feature)}) != 1:
            raise ValueError("IA03 fit identity mismatch")
        built = core.build_targets(
            inp["text"], target, feature["offsets_char"],
            max_mention_width=core.CFG["model"]["candidate_span_max_width_tokens"],
            max_evidence_width=core.CFG["model"]["evidence_candidate_span_max_width_tokens"],
        )
        built.pop("all_mention_candidates", None)
        built.pop("all_evidence_candidates", None)
        samples.append({"input": inp, "target": target, "source": source, "cache": feature, "built": built})
    return samples, index


def candidate_keys(core, sample: dict, seed: int) -> list[tuple[int, int]]:
    offsets = sample["cache"]["offsets_char"]
    valid = [i for i, (a, b) in enumerate(offsets) if b > a]
    max_width = core.CFG["model"]["candidate_span_max_width_tokens"]
    all_spans = []
    for pos, start in enumerate(valid):
        for end_token in valid[pos:pos + max_width]:
            if end_token - start + 1 > max_width:
                break
            all_spans.append((start, end_token + 1))
    positives = set(sample["built"]["mentions"])
    text_hash = hashlib.sha256(sample["input"]["text"].encode("utf-8")).hexdigest()
    return core.sample_candidates(
        all_spans, positives,
        core.CFG["training"]["negative_sampling"]["span_negatives_per_document"],
        seed, "span", text_hash,
    )


def labels_for(core, sample: dict, keys: list[tuple[int, int]], device: torch.device) -> torch.Tensor:
    rows = []
    for key in keys:
        mention = sample["built"]["mentions"].get(key)
        rows.append(0 if mention is None else core.ENTITY_TYPES.index(mention["mention"]["entity_type"]) + 1)
    return torch.tensor(rows, dtype=torch.long, device=device)


def replace_mention_loss(core, model, sample: dict, seed: int, original_losses: dict, mode: str, weight: float):
    losses = dict(original_losses)
    losses.pop("mention_span_type", None)
    span_repr = model._ia03_last_span_repr
    span_logits = model._ia03_last_span_logits
    keys = candidate_keys(core, sample, seed)
    if span_repr.shape[0] != len(keys) or span_logits.shape[0] != len(keys):
        raise RuntimeError("captured mention candidates do not match frozen sampler order")
    y = labels_for(core, sample, keys, span_repr.device)
    n = int(y.numel())
    p = int((y > 0).sum().item())
    if n == 0:
        raise RuntimeError("empty mention candidate menu")
    if mode == "P1":
        existence = torch.logsumexp(span_logits[:, 1:], dim=-1) - span_logits[:, 0]
        binary = F.binary_cross_entropy_with_logits(existence, (y > 0).to(span_logits.dtype))
        conditional = span_logits.new_zeros(())
        if p:
            pos = y > 0
            cond_logits = span_logits[pos, 1:] - torch.logsumexp(span_logits[pos, 1:], dim=-1, keepdim=True)
            conditional = F.cross_entropy(cond_logits, y[pos] - 1)
        mention_loss = weight * binary + (p / n) * conditional
    elif mode == "P2":
        existence = model.span_exist(span_repr).squeeze(-1)
        binary = F.binary_cross_entropy_with_logits(existence, (y > 0).to(existence.dtype))
        conditional = span_repr.new_zeros(())
        if p:
            pos = y > 0
            conditional = F.cross_entropy(model.span_cond_type(span_repr[pos]), y[pos] - 1)
        mention_loss = binary + (p / n) * conditional
    else:
        raise ValueError(mode)
    # The loss tensor retains the necessary graph; drop the auxiliary hook
    # references so the last candidate packet cannot keep a stale graph alive.
    model._ia03_last_span_repr = None
    model._ia03_last_span_logits = None
    losses["mention_span_type"] = [mention_loss]
    return losses


def prepare_model(core, mode: str):
    model = core.R13Extractor().to(DEVICE)
    if mode == "P2":
        # Replace the 2,056-parameter multiclass readout with equally sized
        # existence and conditional-type readouts. Keep the old head frozen
        # only so the immutable R13 loss traversal can capture its candidate
        # representations without changing any other task computation.
        for param in model.span_type.parameters():
            param.requires_grad_(False)
        model.span_exist = torch.nn.Linear(256, 1).to(DEVICE)
        model.span_cond_type = torch.nn.Linear(256, len(core.ENTITY_TYPES)).to(DEVICE)
    def capture(_module, inputs, output):
        model._ia03_last_span_repr = inputs[0]
        model._ia03_last_span_logits = output
    hook = model.span_type.register_forward_hook(capture)
    return model, hook


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("mode", choices=("P1", "P2"))
    ap.add_argument("--seed", type=int, choices=SEEDS, required=True)
    ap.add_argument("--lambda-exist", type=float, choices=(1.5, 2.0, 3.0), default=1.0)
    args = ap.parse_args()
    if DEVICE.type != "cuda":
        raise RuntimeError("IA03 fitting requires the declared RTX 3080 CUDA environment")
    if not CONTRACT.exists():
        raise RuntimeError("frozen IA03 contract is missing")
    contract = json.loads(CONTRACT.read_text(encoding="utf-8"))
    if contract.get("status") != "FROZEN_BEFORE_IA03_FITTING":
        raise RuntimeError("IA03 contract is not in its frozen pre-fit state")
    frozen_source_hashes = verify_frozen_sources(contract)
    core = load_core()
    torch.set_num_threads(4)
    torch.use_deterministic_algorithms(True)
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False
    torch.set_float32_matmul_precision("highest")
    samples, fit_index = load_fit(core)
    cache_receipt = json.loads((FEATURES / "FEATURE_CACHE_RECEIPT.json").read_text(encoding="utf-8"))
    identity_path = IA03 / "receipts/IA03_CACHE_IDENTITY_RECEIPT.json"
    identity = json.loads(identity_path.read_text(encoding="utf-8"))
    sub = contract["substrate"]
    if sha256(identity_path) != sub["cache_identity_receipt_sha256"]:
        raise RuntimeError("frozen feature-cache identity receipt hash mismatch")
    if (identity["feature_sha256"] != sub["cache_feature_sha256"]
            or identity["feature_cache_receipt_sha256"] != sub["cache_receipt_sha256"]
            or identity["feature_bytes"] != sub["cache_feature_file_bytes"]
            or (FEATURES / "features.f32.npy").stat().st_size != sub["cache_feature_file_bytes"]):
        raise RuntimeError("frozen feature-cache identity receipt disagrees with contract or file")
    if cache_receipt["feature_file_sha256"] != sub["cache_feature_sha256"]:
        raise RuntimeError("frozen feature-cache identity differs from IA03 contract")
    if sha256(FEATURES / "FEATURE_CACHE_RECEIPT.json") != contract["substrate"]["cache_receipt_sha256"]:
        raise RuntimeError("feature-cache receipt hash differs from IA03 contract")
    if sha256(PACK / "PACK_RECEIPT.json") != contract["data"]["pack_receipt_sha256"]:
        raise RuntimeError("TRAIN pack receipt hash differs from IA03 contract")
    train_index = read_jsonl(PACK / "train_fit/feature_index.jsonl")
    all_train = json.loads((FEATURES / "train-index.json").read_text(encoding="utf-8"))
    all_dev = json.loads((FEATURES / "dev-index.json").read_text(encoding="utf-8"))
    total_tokens = sum(x["length"] for x in all_train) + sum(x["length"] for x in all_dev)
    mmap = np.load(FEATURES / "features.f32.npy", mmap_mode="r")
    if mmap.shape != (cache_receipt["layers_saved"], total_tokens, 768):
        raise RuntimeError(f"frozen feature array shape mismatch: {mmap.shape}")
    if len(samples) != len(train_index) or len(train_index) != 1957:
        raise RuntimeError("IA03 fit population differs from frozen pack")

    torch.manual_seed(args.seed)
    torch.cuda.manual_seed_all(args.seed)
    random.seed(args.seed)
    np.random.seed(args.seed)
    model, hook = prepare_model(core, args.mode)
    parameters = [p for p in model.parameters() if p.requires_grad]
    trainable = sum(p.numel() for p in parameters)
    if trainable != 1_609_082 or trainable >= 10_000_000:
        hook.remove()
        raise RuntimeError(f"unexpected trainable parameter count: {trainable}")
    optimizer = torch.optim.AdamW(
        parameters, lr=core.CFG["training"]["learning_rate"],
        weight_decay=core.CFG["training"]["weight_decay"],
    )
    original_doc_losses = core.doc_losses
    def doc_losses(model_arg, states, sample, seed):
        raw = original_doc_losses(model_arg, states, sample, seed)
        return replace_mention_loss(core, model_arg, sample, seed, raw, args.mode, args.lambda_exist)

    core.doc_losses = doc_losses
    weights = core.CFG["training"]["task_loss_weights"]
    rng = random.Random(args.seed)
    order = list(range(len(samples)))
    rng.shuffle(order)
    cursor = 0
    updates = int(core.CFG["training"]["optimizer_updates_per_seed_condition"])
    if updates != 600 or core.CFG["training"]["batch_documents"] != 8:
        raise RuntimeError("IA03 optimizer budget no longer matches the frozen contract")
    label = f"{args.mode}-lambda-{args.lambda_exist:g}" if args.mode == "P1" else "P2-factorized"
    out = HEAVY / "runs/IA03" / label / f"seed-{args.seed}"
    if out.exists():
        raise FileExistsError(f"refusing to overwrite an IA03 attempt: {out}")
    out.mkdir(parents=True)
    trace = out / "TRAINING_TRACE.jsonl"
    torch.cuda.reset_peak_memory_stats()
    started = time.perf_counter()
    running = collections.defaultdict(list)
    model.train()
    with trace.open("w", encoding="utf-8", newline="\n") as log:
        try:
            for step in range(1, updates + 1):
                if cursor + 8 > len(order):
                    rng.shuffle(order)
                    cursor = 0
                batch_ids = order[cursor:cursor + 8]
                cursor += 8
                task_batch = collections.defaultdict(list)
                optimizer.zero_grad(set_to_none=True)
                for ix in batch_ids:
                    sample = samples[ix]
                    meta = train_index[ix]
                    a, b = meta["start"], meta["start"] + meta["length"]
                    feature = torch.from_numpy(np.array(mmap[-1, a:b, :], copy=True)).to(DEVICE)
                    per = core.doc_losses(model, feature, sample, args.seed)
                    for task, vals in per.items():
                        task_batch[task].extend(vals)
                parts = []
                for task, vals in task_batch.items():
                    if task not in weights:
                        raise RuntimeError(f"unregistered task loss {task}")
                    task_loss = torch.stack(vals).mean()
                    parts.append(weights[task] * task_loss)
                    running[task].append(float(task_loss.detach().cpu()))
                if not parts:
                    raise RuntimeError("empty IA03 training batch")
                loss = torch.stack(parts).sum()
                if not torch.isfinite(loss):
                    raise RuntimeError(f"nonfinite loss at update {step}")
                loss.backward()
                torch.nn.utils.clip_grad_norm_(parameters, core.CFG["training"]["gradient_clip_norm"])
                optimizer.step()
                if step % 100 == 0 or step == updates:
                    row = {"mode": args.mode, "lambda_exist": args.lambda_exist if args.mode == "P1" else None,
                           "seed": args.seed, "step": step, "loss": float(loss.detach().cpu())}
                    log.write(json.dumps(row, sort_keys=True) + "\n")
                    log.flush()
                    if step % 100 == 0:
                        print(json.dumps(row, sort_keys=True), flush=True)
                del loss, parts, task_batch, task_loss, vals, task, per, sample, meta, feature
                if step % 25 == 0:
                    gc.collect()
        except BaseException as exc:
            hook.remove()
            failure = {"schema": "kestrel.ia03.fit-attempt.v1", "status": "failed",
                       "mode": args.mode, "seed": args.seed, "lambda_exist": args.lambda_exist,
                       "updates_completed": step - 1, "error_type": type(exc).__name__, "error": str(exc),
                       "contract_sha256": sha256(CONTRACT)}
            (out / "FAILED_ATTEMPT.json").write_text(json.dumps(failure, indent=2, sort_keys=True) + "\n", encoding="utf-8")
            raise
    elapsed = time.perf_counter() - started
    hook.remove()
    model.eval()
    checkpoint = out / "checkpoint.pt"
    state = {"extractor": model.state_dict(), "mode": args.mode,
             "lambda_exist": args.lambda_exist if args.mode == "P1" else None,
             "seed": args.seed, "ia03_contract_sha256": sha256(CONTRACT)}
    torch.save(state, checkpoint)
    receipt = {
        "schema": "kestrel.ia03.training-receipt.v1", "status": "completed",
        "mode": args.mode, "lambda_exist": args.lambda_exist if args.mode == "P1" else None,
        "seed": args.seed, "optimizer_updates": updates, "batch_documents": 8,
        "fit_documents": len(samples), "trainable_parameters": trainable,
        "frozen_encoder_forward_passes": 0, "frozen_feature_cache_sha256": cache_receipt["feature_file_sha256"],
        "checkpoint_sha256": sha256(checkpoint), "trace_sha256": sha256(trace),
        "contract_sha256": sha256(CONTRACT), "elapsed_seconds": round(elapsed, 3),
        "training_script_sha256": sha256(Path(__file__)),
        "verified_frozen_source_count": len(frozen_source_hashes),
        "updates_per_second": round(updates / elapsed, 4),
        "peak_vram_bytes": int(torch.cuda.max_memory_allocated()),
        "mean_loss_by_task": {k: round(float(np.mean(v)), 6) for k, v in running.items()},
        "dev_targets_read": False, "dev_used_for_selection": False,
        "optimizer": "AdamW", "learning_rate": 0.0002, "weight_decay": 0.01,
        "gradient_clip_norm": 1.0, "device": torch.cuda.get_device_name(0),
        "torch_version": torch.__version__,
    }
    (out / "TRAINING_RECEIPT.json").write_text(json.dumps(receipt, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(json.dumps(receipt, sort_keys=True))


if __name__ == "__main__":
    main()
