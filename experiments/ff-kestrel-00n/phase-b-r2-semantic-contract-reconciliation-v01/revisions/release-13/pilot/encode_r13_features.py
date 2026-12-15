"""Create frozen singleton FP32 feature caches for one declared R13 lane."""
from __future__ import annotations
import argparse, hashlib, json, os, sys, time
from pathlib import Path

import numpy as np
import torch
from runtime_metrics import process_memory_stats

ROOT = Path(__file__).resolve().parents[1]
PILOT = ROOT / "pilot"
SOURCE = ROOT.parents[1]
SNAPSHOT = Path(r"C:\Users\shuga\.cache\huggingface\hub\models--dmis-lab--UltraBERT-150M\snapshots\f821af159246ab4ac84669d42533281366bc55ab")
sys.path.insert(0, str(SOURCE / "vendor" / "transformers-5.16.1"))
from transformers import AutoConfig, AutoModel, GPT2Tokenizer, GPT2TokenizerFast

EXPECTED = {
    "model.safetensors": "cade6bc9f5a0e7430a323fa2a0065a7d851b1751fa55b3df5a56212b6e084f44",
    "config.json": "fa964fef36aad5866bcbb9393a26644a9ab9403aeec8a76b8cf0803be93c59dc",
    "configuration_ultrabert.py": "823d10bda19f5164da4f79f8f9c01e5ebd7a75569abce78c0a26b7674fc78cd9",
    "modeling_ultrabert.py": "bfca1bd08af72cd170e58b5a048c67b52bc9d06a2a42847c7a387751f527f333",
    "tokenizer.json": "38734bb17ef19f84c67b5eb5692bea19801ffd02cb5c5ffc11429e76b0242e08",
    "tokenizer_config.json": "3a612a73deb56eb875a917534a2436ee1934e0c6b9458e28b326cb3bfb4661a9",
}
PHASE_A_FIRST_HASH = "9a8b6906a9690bd539b43d6059e4ef9ea75074893f31f5b10b29475a104c52c1"
PROBE = "A small bird rests near the open window."

def sha_bytes(data: bytes) -> str: return hashlib.sha256(data).hexdigest()
def sha_file(path: Path) -> str: return sha_bytes(path.read_bytes())
def load_inputs(split: str) -> list[dict]:
    path = PILOT / "dataset-r13-unique-train-full-dev" / split / "input.jsonl"
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line]

def runtime_setup():
    if torch.__version__ != "2.11.0+cu128": raise RuntimeError(f"unexpected torch {torch.__version__}")
    import transformers
    if transformers.__version__ != "5.16.1": raise RuntimeError(f"unexpected Transformers {transformers.__version__}")
    if not torch.cuda.is_available(): raise RuntimeError("CUDA unavailable")
    torch.set_num_threads(4)
    torch.use_deterministic_algorithms(True)
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.benchmark = False
    torch.set_float32_matmul_precision("highest")

def build_lane(lane: str, seed: int | None):
    runtime_setup()
    torch.cuda.reset_peak_memory_stats()
    for name, expected in EXPECTED.items():
        actual = sha_file(SNAPSHOT / name)
        if actual != expected: raise RuntimeError(f"pinned artifact hash mismatch {name}: {actual}")
    fast = GPT2TokenizerFast.from_pretrained(str(SNAPSHOT), local_files_only=True)
    slow = GPT2Tokenizer.from_pretrained(str(SNAPSHOT), local_files_only=True)
    if fast.vocab_size != slow.vocab_size: raise RuntimeError("fast/slow tokenizer vocab mismatch")
    for split in ("train", "dev"):
        for row in load_inputs(split):
            a = fast(row["text"], add_special_tokens=True, truncation=False, return_offsets_mapping=True)
            b = slow(row["text"], add_special_tokens=True, truncation=False)
            if a["input_ids"] != b["input_ids"]: raise RuntimeError(f"fast/slow token ID mismatch: {row['document_id']}")
            if len(b["input_ids"]) > 2048: raise RuntimeError("input exceeds frozen maximum")
    cfg = AutoConfig.from_pretrained(str(SNAPSHOT), trust_remote_code=True, local_files_only=True)
    if lane == "PRETRAINED":
        model = AutoModel.from_pretrained(str(SNAPSHOT), trust_remote_code=True, local_files_only=True,
                                          output_hidden_states=True, torch_dtype=torch.float32)
        unexpected_heads=[k for k in model.state_dict() if k.startswith(("cls.","lm_head.","predictions."))]
        if unexpected_heads: raise RuntimeError(f"prediction head remains attached: {unexpected_heads[:4]}")
    elif lane == "RANDOM":
        if seed is None: raise ValueError("random lane requires seed")
        torch.manual_seed(seed)
        torch.cuda.manual_seed_all(seed)
        model = AutoModel.from_config(cfg, trust_remote_code=True)
    else: raise ValueError(lane)
    model = model.float().eval().to("cuda")
    for p in model.parameters(): p.requires_grad_(False)
    count = sum(p.numel() for p in model.parameters())
    if count != 151032576: raise RuntimeError(f"loaded encoder count mismatch: {count}")
    if lane == "PRETRAINED":
        with torch.inference_mode():
            probe_ids = torch.tensor([slow(PROBE, add_special_tokens=True)["input_ids"]], dtype=torch.long, device="cuda")
            probe_mask = torch.ones_like(probe_ids)
            output = model(input_ids=probe_ids, attention_mask=probe_mask, output_hidden_states=True, return_dict=True)
            probe_hash = sha_bytes(output.last_hidden_state[0].detach().cpu().contiguous().numpy().astype(np.float32, copy=False).tobytes())
            if probe_hash != PHASE_A_FIRST_HASH: raise RuntimeError(f"Phase A R probe mismatch: {probe_hash}")
            last_tuple_hash = sha_bytes(output.hidden_states[-1][0].detach().cpu().contiguous().numpy().astype(np.float32, copy=False).tobytes())
            if last_tuple_hash != PHASE_A_FIRST_HASH: raise RuntimeError(f"hidden_states[-1] differs from Phase A reference: {last_tuple_hash}")
    else: probe_hash = None
    lane_name = "pretrained" if lane == "PRETRAINED" else f"random-seed-{seed}"
    out_dir = PILOT / "features" / lane_name
    if out_dir.exists(): raise RuntimeError(f"refusing to overwrite feature cache: {out_dir}")
    out_dir.mkdir(parents=True)
    started = time.perf_counter()
    split_rows = {s: load_inputs(s) for s in ("train", "dev")}
    index = {}
    total_tokens = 0
    tokenized = {}
    for split, rows in split_rows.items():
        meta = []
        for row in rows:
            enc = fast(row["text"], add_special_tokens=True, truncation=False, return_offsets_mapping=True)
            ids = slow(row["text"], add_special_tokens=True, truncation=False)["input_ids"]
            start = total_tokens
            total_tokens += len(ids)
            meta.append({"document_id": row["document_id"], "start": start, "length": len(ids),
                         "input_ids": ids, "offsets_char": enc["offset_mapping"],
                         "text_sha256": sha_bytes(row["text"].encode("utf-8"))})
        index[split] = meta
    layers = int(cfg.num_hidden_layers) + 1 if lane == "PRETRAINED" else 1
    feature_path = out_dir / "features.f32.npy"
    features = np.lib.format.open_memmap(feature_path, mode="w+", dtype=np.float32,
                                         shape=(layers, total_tokens, 768))
    forward_passes = 0
    packet_forward_ms=[]
    with torch.inference_mode():
        for split in ("train", "dev"):
            for item in index[split]:
                ids = torch.tensor([item["input_ids"]], dtype=torch.long, device="cuda")
                mask = torch.ones_like(ids)
                torch.cuda.synchronize(); packet_started=time.perf_counter()
                out = model(input_ids=ids, attention_mask=mask, output_hidden_states=(lane == "PRETRAINED"), return_dict=True)
                torch.cuda.synchronize(); packet_forward_ms.append((time.perf_counter()-packet_started)*1000.0)
                states = out.hidden_states if lane == "PRETRAINED" else (out.last_hidden_state,)
                if lane == "PRETRAINED" and len(states) != layers: raise RuntimeError(f"expected embedding plus {cfg.num_hidden_layers} block outputs ({layers} states), got {len(states)}")
                a, b = item["start"], item["start"] + item["length"]
                stack = np.stack([h[0].detach().cpu().numpy().astype(np.float32, copy=False) for h in states], axis=0)
                if not np.isfinite(stack).all(): raise RuntimeError(f"non-finite feature: {item['document_id']}")
                features[:, a:b, :] = stack
                forward_passes += 1
    features.flush()
    del features, model
    torch.cuda.empty_cache()
    for split, rows in index.items():
        (out_dir / f"{split}-index.json").write_text(json.dumps(rows, ensure_ascii=False, separators=(",", ":")) + "\n", encoding="utf-8")
    def quantile(values,q): return float(np.quantile(np.asarray(values,dtype=np.float64),q)) if values else None
    memory=process_memory_stats()
    receipt = {"schema": "ff-kestrel-00n.r13-feature-cache.v1", "lane": lane_name,
               "model_revision": "f821af159246ab4ac84669d42533281366bc55ab", "encoder_parameters": count,
               "checkpoint_sha256": EXPECTED["model.safetensors"] if lane == "PRETRAINED" else None,
               "random_seed": seed, "random_source": "AutoModel.from_config; no from_pretrained call" if lane == "RANDOM" else None,
               "phase_a_first_probe_hash": probe_hash, "layers_saved": layers, "hidden_size": 768,
               "singleton_unpadded": True, "dtype": "float32", "forward_passes": forward_passes,
               "tokens_processed": total_tokens, "feature_file_bytes": feature_path.stat().st_size,
               "feature_file_sha256": sha_file(feature_path), "elapsed_seconds": round(time.perf_counter()-started, 3),
               "model_forward_latency_ms": {"median":quantile(packet_forward_ms,.5),"p95":quantile(packet_forward_ms,.95),"count":len(packet_forward_ms)},
               "peak_vram_bytes":int(torch.cuda.max_memory_allocated()),"process_memory_after_cache_build":memory,
               "output_hidden_states_last_matches_phase_a_probe":lane!="PRETRAINED" or last_tuple_hash==PHASE_A_FIRST_HASH,
               "splits": {s: {"examples": len(v), "index_sha256": sha_file(out_dir/f"{s}-index.json")} for s,v in index.items()}}
    (out_dir / "FEATURE_CACHE_RECEIPT.json").write_text(json.dumps(receipt, sort_keys=True, indent=2)+"\n", encoding="utf-8")
    print(json.dumps(receipt, sort_keys=True))

def main():
    ap=argparse.ArgumentParser(); ap.add_argument("lane",choices=["PRETRAINED","RANDOM"]); ap.add_argument("--seed",type=int)
    a=ap.parse_args(); build_lane(a.lane,a.seed)
if __name__ == "__main__": main()
