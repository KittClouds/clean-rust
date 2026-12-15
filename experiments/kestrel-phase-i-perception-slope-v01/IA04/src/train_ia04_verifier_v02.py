"""Train the frozen-P2 local boundary verifier from cached Phase I features."""
from __future__ import annotations

import argparse
import hashlib
import json
import random
import sys
import time
from pathlib import Path

import numpy as np
import torch
import torch.nn as nn
import torch.nn.functional as F

ROOT = Path(__file__).resolve().parents[4]
PHASE = ROOT / "experiments/kestrel-phase-i-perception-slope-v01"
IA03 = PHASE / "IA03"
IA04 = PHASE / "IA04"
REL = ROOT / "experiments/ff-kestrel-00n/phase-b-r2-semantic-contract-reconciliation-v01/revisions/release-13"
PILOT = REL / "pilot"
PACK = Path(r"D:\kestrel-heavy\kestrel-phase-i-perception-slope-v01\partitions\IA01-TRAIN-DATA-V02_COMPONENT_ALLOCATION")
HEAVY = Path(r"D:\kestrel-heavy\kestrel-phase-i-perception-slope-v01")
FEATURES = PILOT / "features/pretrained"
CONTRACT_PATH = IA04 / "IA04_BOUNDARY_VERIFIER_CONTRACT_V02.json"
IA03_CONTRACT_PATH = IA03 / "IA03_EXECUTION_CONTRACT_V01.json"
DEVICE = torch.device("cuda" if torch.cuda.is_available() else "cpu")


def sha(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def read_jsonl(path: Path) -> list[dict]:
    return [json.loads(row) for row in path.read_text(encoding="utf-8").splitlines() if row]


def load_runtime():
    sys.path.insert(0, str(PILOT))
    sys.path.insert(0, str(IA03 / "src"))
    import train_r13 as core
    import predict_r13 as pred
    from train_ia03_candidate import candidate_keys
    core.CFG = json.loads((PILOT / "DEV_PILOT_CONFIG_R13_V06.json").read_text(encoding="utf-8"))
    core.DEVICE = DEVICE
    return core, pred, candidate_keys


def build_parent(core, seed: int):
    model = core.R13Extractor().to(DEVICE)
    model.span_exist = nn.Linear(256, 1).to(DEVICE)
    model.span_cond_type = nn.Linear(256, len(core.ENTITY_TYPES)).to(DEVICE)
    ckpt = HEAVY / f"runs/IA03/P2-factorized/seed-{seed}/checkpoint.pt"
    expected = json.loads((IA03 / "IA03-CHECKPOINT-MANIFEST.json").read_text(encoding="utf-8"))
    row = next(x for x in expected["checkpoints"] if x["candidate"] == "P2" and x["seed"] == seed)
    if sha(ckpt) != row["checkpoint_sha256"]:
        raise RuntimeError(f"P2 parent checkpoint hash mismatch: {ckpt}")
    state = torch.load(ckpt, map_location=DEVICE, weights_only=True)
    model.load_state_dict(state["extractor"], strict=True)
    model.eval()
    for p in model.parameters():
        p.requires_grad_(False)
    return model, ckpt


def input_features(model, states: torch.Tensor, offsets: list[list[int]],
                   core, pred, candidate_keys_fn, sample: dict, seed: int,
                   supervised: bool) -> tuple[np.ndarray, np.ndarray, list[tuple[int, int]]]:
    all_keys = pred.all_span_keys(offsets, core.CFG["model"]["candidate_span_max_width_tokens"])
    if not all_keys:
        return np.zeros((0, 269), np.float32), np.zeros((0,), np.int64), all_keys
    zs = []
    for start in range(0, len(all_keys), 1024):
        part = all_keys[start:start + 1024]
        raw = torch.stack([model.span_raw(states, a, b) for a, b in part])
        zs.append(model.span_proj(raw))
    z = torch.cat(zs, dim=0)
    with torch.inference_mode():
        exists = model.span_exist(z).squeeze(-1)
        types = model.span_cond_type(z)
    e = exists.detach().cpu().numpy().astype(np.float32, copy=False)
    t = types.detach().cpu().numpy().astype(np.float32, copy=False)
    by_start: dict[int, list[int]] = {}
    by_end: dict[int, list[int]] = {}
    for i, (a, b) in enumerate(all_keys):
        by_start.setdefault(a, []).append(i)
        by_end.setdefault(b, []).append(i)

    selected = candidate_keys_fn(core, sample, seed) if supervised else all_keys
    loc = {key: i for i, key in enumerate(all_keys)}
    idx = np.asarray([loc[k] for k in selected], dtype=np.int64)
    start_delta = np.zeros(len(idx), dtype=np.float32)
    start_present = np.zeros(len(idx), dtype=np.float32)
    end_delta = np.zeros(len(idx), dtype=np.float32)
    end_present = np.zeros(len(idx), dtype=np.float32)
    for out_i, key in enumerate(selected):
        i = int(idx[out_i]); a, b = key; own = e[i]
        scompetitors = by_start[a]
        if len(scompetitors) > 1:
            start_present[out_i] = 1.0
            start_delta[out_i] = own - max(e[j] for j in scompetitors if j != i)
        ecompetitors = by_end[b]
        if len(ecompetitors) > 1:
            end_present[out_i] = 1.0
            end_delta[out_i] = own - max(e[j] for j in ecompetitors if j != i)
    width = np.asarray([(selected[i][1] - selected[i][0]) / 32.0 for i in range(len(selected))], dtype=np.float32)
    selected_z = z[idx].detach().cpu().numpy().astype(np.float32, copy=False)
    selected_e = e[idx, None]
    selected_t = t[idx]
    x = np.concatenate((selected_z, selected_e, selected_t, width[:, None],
                        start_delta[:, None], start_present[:, None],
                        end_delta[:, None], end_present[:, None]), axis=1).astype(np.float32, copy=False)
    if x.shape != (len(selected), 269):
        raise RuntimeError(f"IA04 feature dimension mismatch: {x.shape}")
    if not supervised:
        return x, np.zeros(len(selected), dtype=np.int64), selected
    labels = []
    gold = sample["built"]["mentions"]
    for key in selected:
        mention = gold.get(key)
        labels.append(0 if mention is None else 1)
    return x, np.asarray(labels, dtype=np.int64), selected


def load_split(split: str, core):
    folder = PACK / split
    xs = read_jsonl(folder / "input.jsonl")
    ys = read_jsonl(folder / "target.jsonl")
    fs = read_jsonl(folder / "feature_index.jsonl")
    if not (len(xs) == len(ys) == len(fs)):
        raise RuntimeError(f"IA04 {split} rows differ")
    samples = []
    for x, y, f in zip(xs, ys, fs, strict=True):
        if x["document_id"] != y["document_id"] or x["document_id"] != f["document_id"]:
            raise RuntimeError("IA04 train/cache identity mismatch")
        built = core.build_targets(x["text"], y, f["offsets_char"],
             max_mention_width=core.CFG["model"]["candidate_span_max_width_tokens"],
             max_evidence_width=core.CFG["model"]["evidence_candidate_span_max_width_tokens"])
        samples.append({"input": x, "target": y, "cache": f, "built": built})
    return samples


def make_features(model, samples, seed, split, core, pred, candidate_keys_fn, mmap, index_rows):
    features, labels, ranges = [], [], []
    cursor = 0
    with torch.inference_mode():
        for i, sample in enumerate(samples):
            meta = index_rows[i]
            a, b = meta["start"], meta["start"] + meta["length"]
            states = torch.from_numpy(np.array(mmap[-1, a:b, :], copy=True)).to(DEVICE)
            x, y, keys = input_features(model, states, sample["cache"]["offsets_char"],
                core, pred, candidate_keys_fn, sample, seed, split == "train_fit")
            features.append(x); labels.append(y)
            ranges.append([cursor, cursor + len(y), sample["input"]["document_id"]])
            cursor += len(y)
            if (i + 1) % 250 == 0:
                print(json.dumps({"seed": seed, "split": split, "documents": i + 1}), flush=True)
    return np.concatenate(features), np.concatenate(labels), ranges


class BoundaryVerifier(nn.Module):
    def __init__(self):
        super().__init__()
        self.net = nn.Sequential(nn.Linear(269, 64), nn.GELU(), nn.Linear(64, 1))

    def forward(self, x):
        return self.net(x).squeeze(-1)


def train(seed: int, contract: dict) -> None:
    if DEVICE.type != "cuda":
        raise RuntimeError("IA04 fitting requires the authorized RTX 3080 CUDA runtime")
    ia03_contract = json.loads(IA03_CONTRACT_PATH.read_text(encoding="utf-8"))
    if sha(IA03_CONTRACT_PATH) != contract["parents"]["ia03_contract_sha256"]:
        raise RuntimeError("IA03 parent contract hash changed")
    for rel, digest in ia03_contract["data"]["train_split_file_hashes"].items():
        if sha(PACK / rel) != digest:
            raise RuntimeError(f"pinned TRAIN input changed: {rel}")
    core, pred, candidate_keys_fn = load_runtime()
    torch.set_num_threads(4)
    torch.use_deterministic_algorithms(True)
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False
    torch.set_float32_matmul_precision("highest")
    torch.manual_seed(seed); torch.cuda.manual_seed_all(seed); random.seed(seed); np.random.seed(seed)
    model, parent_path = build_parent(core, seed)
    fit = load_split("train_fit", core)
    feature_index = read_jsonl(PACK / "train_fit/feature_index.jsonl")
    all_train = json.loads((FEATURES / "train-index.json").read_text(encoding="utf-8"))
    all_dev = json.loads((FEATURES / "dev-index.json").read_text(encoding="utf-8"))
    receipt = json.loads((FEATURES / "FEATURE_CACHE_RECEIPT.json").read_text(encoding="utf-8"))
    mmap = np.load(FEATURES / "features.f32.npy", mmap_mode="r")
    total = sum(x["length"] for x in all_train) + sum(x["length"] for x in all_dev)
    if mmap.shape != (receipt["layers_saved"], total, 768) or len(fit) != 1957:
        raise RuntimeError("IA04 frozen cache or TRAIN fit census mismatch")
    start = time.perf_counter()
    x, y, doc_ranges = make_features(model, fit, seed, "train_fit", core, pred, candidate_keys_fn, mmap, feature_index)
    if int(y.sum()) == 0 or len(y) == 0:
        raise RuntimeError("IA04 supervised sample is empty")
    run = HEAVY / f"runs/IA04/V2/seed-{seed}"
    if run.exists():
        raise FileExistsError(f"refusing to overwrite IA04 run: {run}")
    run.mkdir(parents=True)
    np.save(run / "train_features.f32.npy", x, allow_pickle=False)
    np.save(run / "train_labels.u8.npy", y.astype(np.uint8), allow_pickle=False)
    (run / "train_document_ranges.json").write_text(json.dumps(doc_ranges, separators=(",", ":")) + "\n", encoding="utf-8")
    verifier = BoundaryVerifier().to(DEVICE)
    params = list(verifier.parameters())
    count = sum(p.numel() for p in params)
    if count != 17345:
        raise RuntimeError(f"IA04 verifier parameter count mismatch: {count}")
    opt = torch.optim.AdamW(params, lr=0.0002, weight_decay=0.01)
    rng = random.Random(seed)
    order = list(range(len(doc_ranges))); rng.shuffle(order); cursor = 0
    trace = run / "TRAINING_TRACE.jsonl"
    torch.cuda.reset_peak_memory_stats(); fit_start = time.perf_counter()
    with trace.open("w", encoding="utf-8", newline="\n") as out:
        for step in range(1, 601):
            if cursor + 8 > len(order):
                rng.shuffle(order); cursor = 0
            batch = order[cursor:cursor + 8]; cursor += 8
            losses = []
            opt.zero_grad(set_to_none=True)
            for doc_i in batch:
                lo, hi, _ = doc_ranges[doc_i]
                xb = torch.from_numpy(x[lo:hi]).to(DEVICE)
                yb = torch.from_numpy(y[lo:hi].astype(np.float32)).to(DEVICE)
                logits = verifier(xb)
                losses.append(F.binary_cross_entropy_with_logits(logits, yb))
            loss = torch.stack(losses).mean()
            if not torch.isfinite(loss):
                raise RuntimeError(f"nonfinite IA04 loss at update {step}")
            loss.backward(); torch.nn.utils.clip_grad_norm_(params, 1.0); opt.step()
            if step % 100 == 0:
                row = {"seed": seed, "step": step, "loss": float(loss.detach().cpu())}
                out.write(json.dumps(row, sort_keys=True) + "\n"); out.flush()
                print(json.dumps(row, sort_keys=True), flush=True)
    elapsed = time.perf_counter() - fit_start
    checkpoint = run / "verifier.pt"
    torch.save({"state_dict": verifier.state_dict(), "seed": seed,
                "ia04_contract_sha256": sha(CONTRACT_PATH),
                "p2_checkpoint_sha256": sha(parent_path)}, checkpoint)
    train_receipt = {"schema": "kestrel.ia04.training-receipt.v1", "status": "completed",
        "seed": seed, "updates": 600, "train_documents": len(fit), "sampled_candidate_rows": len(y),
        "positive_candidate_rows": int(y.sum()), "negative_candidate_rows": int((y == 0).sum()),
        "trainable_parameters": count, "p2_checkpoint_sha256": sha(parent_path),
        "frozen_cache_sha256": ia03_contract["substrate"]["cache_feature_sha256"],
        "feature_dimension": 269, "new_encoder_forwards": 0, "backbone_updates": 0,
        "dev_targets_read": False, "optimizer": "AdamW", "learning_rate": 0.0002,
        "weight_decay": 0.01, "document_batch_size": 8, "gradient_clip_norm": 1.0,
        "elapsed_seconds": round(elapsed, 3), "precompute_seconds": round(fit_start - start, 3),
        "peak_vram_bytes": int(torch.cuda.max_memory_allocated()),
        "checkpoint_sha256": sha(checkpoint), "trace_sha256": sha(trace),
        "train_features_sha256": sha(run / "train_features.f32.npy"),
        "train_labels_sha256": sha(run / "train_labels.u8.npy"),
        "document_ranges_sha256": sha(run / "train_document_ranges.json"),
        "contract_sha256": sha(CONTRACT_PATH), "status_note": "Final step 600 checkpoint; no DEV-based selection."}
    (run / "TRAINING_RECEIPT.json").write_text(json.dumps(train_receipt, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(json.dumps(train_receipt, sort_keys=True))


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--seed", type=int, required=True, choices=(101, 202, 303))
    args = ap.parse_args()
    contract = json.loads(CONTRACT_PATH.read_text(encoding="utf-8"))
    if contract.get("status") != "FROZEN_BEFORE_IA04_FITTING":
        raise RuntimeError("IA04 contract is not frozen")
    train(args.seed, contract)
