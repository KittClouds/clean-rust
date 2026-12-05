"""Offline native feature and frozen-head smoke on two invented FF09 prompts."""

import hashlib
import json
import os
from pathlib import Path
import sys
import tempfile
import time


ROOT = Path(__file__).resolve().parent.parent
FF09 = ROOT / "ff-lfm3-09"
FF00 = ROOT / "ff-lfm3-00"
HEADS = ("Iter3_QueryAnchored_Antisym", "Iter4_OrderedPredVoice")
PINNED_CONFIG = "7867185b70537065b9af79084929902d62a2be1a9d99dfe50e7b1a825c5c920e"
QUESTIONS = ("Does Talin hold Zumer?", "Does Zumer hold Talin?")
OBSERVATION = (
    "Talin holds Zumer. Statutory annex lists: Zumer, Talin. "
    "Items absent from statutory annex are unknown."
)


def sha256(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def run(scratch, *, raw_probes=None):
    os.environ["HF_HUB_OFFLINE"] = "1"
    os.environ["TRANSFORMERS_OFFLINE"] = "1"
    os.environ["HF_HUB_DISABLE_PROGRESS_BARS"] = "1"
    sys.path[:0] = [str(FF09), str(FF00)]
    import common
    import torch
    import transformers.dynamic_module_utils as dynamic

    # The historical common module sets its own cache defaults on import.
    # Redirect the only directories the native extractor creates and writes.
    common.ARTIFACTS_DIR = scratch / "artifacts"
    common.HF_CACHE_DIR = scratch / "hf"
    dynamic.HF_MODULES_CACHE = str(common.HF_CACHE_DIR / "modules")
    if not torch.cuda.is_available():
        raise RuntimeError("FF09 smoke requires CUDA for the native BF16 path")

    from common09 import LFM3Extractor, compile_negation_and_modality, extract_09_dual_depth
    from eval09 import load_dual_checkpoint, verify_dual_feature_abi_parity
    from models09 import combine_iter4_hybrid, run_dual_inference
    from worlds_05 import build_prompt_with_sentence_spans
    from worlds_09 import select_item_conditioned_09
    import numpy as np

    artifacts = FF09 / "artifacts"
    config_path = artifacts / "frozen_config.json"
    if sha256(config_path) != PINNED_CONFIG:
        raise ValueError("frozen FF09 config hash mismatch")
    config = json.loads(config_path.read_text(encoding="utf-8"))
    checkpoints = {head: artifacts / f"ckpt_{head}.pt" for head in HEADS}
    for head, path in checkpoints.items():
        if sha256(path) != config["checkpoint_sha256"][head]:
            raise ValueError(f"checkpoint hash mismatch: {head}")

    items, metadata, native_admission = [], [], []
    prompts = [(OBSERVATION, query) for query in QUESTIONS] if raw_probes is None else [
        (probe["candidate"] + " Statutory annex lists: none. "
         "Items absent from statutory annex are unknown.", probe["question"])
        for probe in raw_probes
    ]
    for i, (observation, query) in enumerate(prompts):
        compiled = compile_negation_and_modality(query)
        try:
            selected = select_item_conditioned_09(observation, query)
            native_admission.append(True)
        except (ValueError, AssertionError):
            if raw_probes is None:
                raise
            native_admission.append(False)
        # The transfer fixture always retains the same explicit candidate.
        # Record how often the original grammar would admit it separately.
        item = build_prompt_with_sentence_spans(
            selected if raw_probes is None else observation, compiled["normalized_question"]
        )
        item.update(question_raw=query, question=compiled["normalized_question"],
                    operator_id=compiled["operator_id"])
        items.append(item)
        metadata.append({"premise_idx": i, "raw_question": query,
                         "operator_id": compiled["operator_id"]})

    asset_path = Path(__file__).with_name("assets.json")
    pins = json.loads(asset_path.read_text(encoding="utf-8"))["source_paths_relative_to_experiments"]
    observed_hashes = {}
    for relative, expected in pins.items():
        actual = sha256(ROOT / relative)
        if actual != expected:
            raise ValueError(f"asset hash mismatch: {relative}")
        if relative.startswith("ff-lfm3-00/model/"):
            observed_hashes[Path(relative).name] = actual
    start = time.perf_counter()
    extractor = LFM3Extractor(device="cuda")
    load_seconds = time.perf_counter() - start
    loaded = {head: load_dual_checkpoint(path) for head, path in checkpoints.items()}
    parity = None
    if raw_probes is None:
        parity = verify_dual_feature_abi_parity(extractor, loaded[HEADS[1]], items)
        if not parity["abi_passed"]:
            raise RuntimeError(f"native FF09 batch parity failed: {parity}")
    elif any(len(extractor.tokenize_with_offsets(item["text"])[0]) > 128 for item in items):
        raise ValueError("raw probe exceeds the 128-token diagnostic ceiling")
    features = extract_09_dual_depth(extractor, items, batch_size=16, max_span_words=4)
    outputs = [run_dual_inference(loaded[head], features, items, metadata,
                                  np.arange(len(items)), device_str="cpu") for head in HEADS]
    full = combine_iter4_hybrid(*outputs, metadata)
    checked = combine_iter4_hybrid(*outputs, metadata, selective_verify=True,
                                   tau_dir=config["best_verified_tau_dir"],
                                   tau_q_ent=config["best_verified_tau_q_ent"])
    result = {
        "scope": "invented_FF09_HOLDS_native_smoke_only",
        "source_records_contacted": 0,
        "head_sha256": config["checkpoint_sha256"],
        "observed_backbone_file_sha256": observed_hashes,
        "device": torch.cuda.get_device_name(),
        "torch": str(torch.__version__),
        "cuda": torch.version.cuda,
        "cold_load_seconds": load_seconds,
        "abi": parity,
        "questions": QUESTIONS,
        "full": [r.state for r in full["receipts"]],
        "checked": [r.state for r in checked["receipts"]],
    }
    if raw_probes is not None:
        result.update(
            scope="WTNS-01_raw_candidate_transfer_diagnostic",
            source_records_contacted=len({p["source"]["path"] for p in raw_probes if "source" in p}),
            ids=[p["id"] for p in raw_probes],
            questions=[query for _, query in prompts],
            original_selector_admission=native_admission,
            checked_deferred=[bool(r.envelope_warnings) for r in checked["receipts"]],
            per_probe_sources=[p.get("source") for p in raw_probes],
            max_vram_allocated_bytes=torch.cuda.max_memory_allocated(),
        )
    return result


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="wtns-native-") as directory:
        print(json.dumps(run(Path(directory)), indent=2, allow_nan=False))
