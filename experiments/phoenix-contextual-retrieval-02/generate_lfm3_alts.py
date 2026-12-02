#!/usr/bin/env python3
"""Iteration 2 Step 4 (GPU Window 1): Bounded few-shot paraphrase/rewrite generation via frozen LFM3-1.7B-Base."""
from __future__ import annotations

import argparse
import json
import os
import subprocess
import time
from collections import Counter
from pathlib import Path

from phoenix_safety import validate_alternate_query

ROOT = Path(r"c:\code land\clean-rust")
IT0_ARTIFACTS = ROOT / "experiments" / "phoenix-contextual-retrieval-00" / "artifacts"
IT2_DIR = Path(__file__).resolve().parent
CACHE_DIR = IT2_DIR / "cache"
HF_CACHE_DIR = IT2_DIR / ".hf_cache"
LFM3_MODEL_DIR = ROOT / "experiments" / "ff-lfm3-00" / "model"

FEW_SHOT_PREFIX = (
    "Rewrite the search query using alternate terminology or concise phrasing while preserving all exact identifiers and meaning.\n\n"
    "Query: Which workers failed out of memory?\n"
    "Rewrite: workers oom limit exit\n\n"
    "Query: What causes coronavirus transmission?\n"
    "Rewrite: covid 19 sars cov 2 spread vectors\n\n"
    "Query: Diagnose error ERR_404 in gateway\n"
    "Rewrite: gateway error ERR_404 not found diagnosis\n\n"
    "Query: Sentiment Analysis on Financial Microblogs\n"
    "Rewrite: opinion mining tweets financial posts\n\n"
    "Query: How can a teenager lose weight safely?\n"
    "Rewrite: healthy adolescent weight loss diet\n\n"
)


def setup_hf_env() -> None:
    (HF_CACHE_DIR / "hub").mkdir(parents=True, exist_ok=True)
    (HF_CACHE_DIR / "modules").mkdir(parents=True, exist_ok=True)
    os.environ["HF_HOME"] = str(HF_CACHE_DIR)
    os.environ["HF_HUB_CACHE"] = str(HF_CACHE_DIR / "hub")
    os.environ["HF_MODULES_CACHE"] = str(HF_CACHE_DIR / "modules")
    os.environ["TRANSFORMERS_CACHE"] = str(HF_CACHE_DIR / "hub")


def query_nvidia_smi() -> dict:
    proc = subprocess.run(
        [
            "nvidia-smi",
            "--query-gpu=name,memory.total,memory.used,memory.free",
            "--format=csv,noheader,nounits",
        ],
        capture_output=True,
        text=True,
        check=True,
    )
    parts = [p.strip() for p in proc.stdout.strip().splitlines()[0].split(",")]
    return {
        "gpu_name": parts[0],
        "memory_total_mib": int(parts[1]),
        "memory_used_mib": int(parts[2]),
        "memory_free_mib": int(parts[3]),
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


def build_prompt(query_text: str) -> str:
    words = query_text.strip().split()
    snippet = " ".join(words[:60])
    return f"{FEW_SHOT_PREFIX}Query: {snippet}\nRewrite:"


def select_trigger_cohort() -> list[dict]:
    """Select label-blind trigger cohort (~2,479 queries): all trec-covid, scidocs, arguana + lowest-L0-top1 1,000 quora."""
    dev = json.loads((IT0_ARTIFACTS / "dev_queries_and_qrels.json").read_text(encoding="utf-8"))
    q_texts: dict[tuple[str, str], str] = {}
    for ds_name in ["arguana", "quora", "trec-covid", "scidocs"]:
        for q in dev["datasets"][ds_name]["queries"]:
            q_texts[(ds_name, q["query_id"])] = q["text"]

    quora_rows: list[tuple[float, str]] = []
    l0_path = CACHE_DIR / "round1_candidates" / "l0_hits.jsonl"
    with l0_path.open("r", encoding="utf-8") as f:
        for line in f:
            if not line.strip():
                continue
            row = json.loads(line)
            if row["dataset"] == "quora":
                quora_rows.append((float(row["top1_score"]), row["query_id"]))
    quora_rows.sort(key=lambda x: (x[0], x[1]))
    chosen_quora = {qid for _, qid in quora_rows[:1000]}

    cohort = []
    for ds_name in ["trec-covid", "scidocs", "arguana", "quora"]:
        for q in dev["datasets"][ds_name]["queries"]:
            qid = q["query_id"]
            if ds_name != "quora" or qid in chosen_quora:
                cohort.append({"dataset": ds_name, "query_id": qid, "text": q["text"]})
    return cohort


def generate_batch_rewrites(tok, wrapper, queries: list[str], batch_size: int = 32, max_new_tokens: int = 20) -> list[str]:
    import torch

    prompts = [build_prompt(q) for q in queries]
    raw_outputs: list[str] = [""] * len(queries)
    # Sort by prompt char length to minimize padding waste inside each left-padded batch
    order = sorted(range(len(prompts)), key=lambda i: len(prompts[i]))
    tok.padding_side = "left"
    newline_ids = tok.encode("\n", add_special_tokens=False)
    eos_ids = [tok.eos_token_id] if tok.eos_token_id is not None else []
    if newline_ids:
        eos_ids.append(int(newline_ids[-1]))

    for s in range(0, len(order), batch_size):
        idxs = order[s : s + batch_size]
        batch_prompts = [prompts[i] for i in idxs]
        enc = tok(batch_prompts, padding=True, truncation=True, max_length=320, return_tensors="pt")
        in_len = int(enc["input_ids"].shape[1])
        input_ids = enc["input_ids"].to("cuda")
        attn_mask = enc["attention_mask"].to("cuda")
        with torch.inference_mode():
            gen = wrapper.generate(
                input_ids=input_ids,
                attention_mask=attn_mask,
                max_new_tokens=max_new_tokens,
                do_sample=False,
                use_cache=True,
                pad_token_id=tok.pad_token_id,
                eos_token_id=eos_ids if eos_ids else tok.eos_token_id,
            )
        gen_only = gen[:, in_len:].cpu().tolist()
        for bi, orig_idx in enumerate(idxs):
            txt = tok.decode(gen_only[bi], skip_special_tokens=True)
            # Keep only first line before any continuation "Query:"
            line = txt.split("\n")[0].split("Query:")[0].strip()
            raw_outputs[orig_idx] = line
    return raw_outputs


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--sanity-only", action="store_true")
    parser.add_argument("--batch-size", type=int, default=32)
    args = parser.parse_args()

    setup_hf_env()
    smi_before = query_nvidia_smi()
    print(f"GPU preflight: {smi_before}", flush=True)
    if smi_before["memory_free_mib"] < 4500:
        raise RuntimeError(f"Insufficient free VRAM for LFM3-1.7B (<4500 MiB): {smi_before}")

    import torch
    import transformers.utils as _tf_utils
    import transformers.utils.import_utils as _tf_import_utils

    _tf_import_utils._triton_available = False
    _tf_utils.is_triton_available = lambda: False

    from transformers import AutoModelForCausalLM, AutoTokenizer

    t0 = time.perf_counter()
    lfm3_cfg = load_lfm3_config_local()
    tok = AutoTokenizer.from_pretrained(str(LFM3_MODEL_DIR), config=lfm3_cfg, local_files_only=True)
    if tok.pad_token_id is None:
        tok.pad_token_id = tok.eos_token_id
    wrapper, loading_info = AutoModelForCausalLM.from_pretrained(
        str(LFM3_MODEL_DIR),
        config=lfm3_cfg,
        local_files_only=True,
        trust_remote_code=True,
        dtype=torch.bfloat16,
        output_loading_info=True,
    )
    if loading_info.get("missing_keys") or loading_info.get("mismatched_keys") or loading_info.get("unexpected_keys"):
        raise RuntimeError(f"LFM3 load error: {loading_info}")
    for p in wrapper.parameters():
        p.requires_grad_(False)
    wrapper.eval().to("cuda")
    torch.cuda.reset_peak_memory_stats()
    load_s = time.perf_counter() - t0
    print(f"Loaded LFM3-1.7B-Base in {load_s:.2f}s", flush=True)

    if args.sanity_only:
        sample_qs = [
            "Being vegetarian helps the environment Becoming a vegetarian is an environmentally friendly thing to do.",
            "what is the origin of COVID-19",
            "Predicting defects in SAP Java code: An experience report",
            "How do I stop caring about what other people think?",
            "Load checkpoint FF-LFM3-09 weights.",
        ]
        tg = time.perf_counter()
        outs = generate_batch_rewrites(tok, wrapper, sample_qs, batch_size=5, max_new_tokens=20)
        dt = time.perf_counter() - tg
        print(f"\n5-query sanity generation ({dt:.2f}s):", flush=True)
        for q, o in zip(sample_qs, outs):
            ok, reason, norm = validate_alternate_query(q, o, allow_named_disease_aliases=True)
            print(f"  Q: {q[:75]!r}\n  Raw: {o!r} -> valid={ok} ({reason}) norm={norm!r}", flush=True)
        del wrapper
        torch.cuda.empty_cache()
        print("Cleaned VRAM:", query_nvidia_smi(), flush=True)
        return 0

    cohort = select_trigger_cohort()
    adv_cases = []
    with (IT0_ARTIFACTS / "phoenix_dev_adversarial_suite.jsonl").open("r", encoding="utf-8") as f:
        for line in f:
            if line.strip():
                adv_cases.append(json.loads(line))

    print(f"Generating LFM3 alternates for {len(cohort)} BEIR cohort queries + {len(adv_cases)} adv cases...", flush=True)
    tg = time.perf_counter()
    raw_beir = generate_batch_rewrites(tok, wrapper, [c["text"] for c in cohort], batch_size=args.batch_size, max_new_tokens=20)
    raw_adv = generate_batch_rewrites(tok, wrapper, [c["query"] for c in adv_cases], batch_size=args.batch_size, max_new_tokens=20)
    gen_s = time.perf_counter() - tg

    torch.cuda.synchronize()
    peak_alloc = round(torch.cuda.max_memory_allocated() / (1024**2), 2)
    peak_res = round(torch.cuda.max_memory_reserved() / (1024**2), 2)
    del wrapper
    torch.cuda.empty_cache()
    smi_after = query_nvidia_smi()
    total_s = round(time.perf_counter() - t0, 3)

    # Validate & emit A4_LFM3_Paraphrase and A123_plus_A4 (and strict safety count on adv_36)
    a123_map: dict[tuple[str, str], list[str]] = {}
    with (CACHE_DIR / "alts_A123_Combined_CPU.jsonl").open("r", encoding="utf-8") as f:
        for line in f:
            if line.strip():
                r = json.loads(line)
                a123_map[(r["dataset"], r["query_id"])] = r["alternates"]

    reasons = Counter()
    valid_by_ds = Counter()
    a4_rows: list[tuple[str, str, list[str]]] = []
    a4_lookup: dict[tuple[str, str], str] = {}

    for row, raw in zip(cohort, raw_beir):
        ok, reason, norm = validate_alternate_query(row["text"], raw, allow_named_disease_aliases=True)
        reasons[reason] += 1
        if ok:
            valid_by_ds[row["dataset"]] += 1
            a4_rows.append((row["dataset"], row["query_id"], [norm]))
            a4_lookup[(row["dataset"], row["query_id"])] = norm

    a4_path = CACHE_DIR / "alts_A4_LFM3_Paraphrase.jsonl"
    with a4_path.open("w", encoding="utf-8", newline="\n") as f:
        for dn, qid, cands in a4_rows:
            f.write(json.dumps({"dataset": dn, "query_id": qid, "alternates": cands}) + "\n")

    # Build A123_plus_A4 over ALL 10,363 queries (1st alt A4 if valid else A123[0], 2nd alt A123[0] if A4 took 1st slot else A123[1])
    plus_path = CACHE_DIR / "alts_A123_plus_A4.jsonl"
    n_plus_rows = 0
    with plus_path.open("w", encoding="utf-8", newline="\n") as f:
        dev = json.loads((IT0_ARTIFACTS / "dev_queries_and_qrels.json").read_text(encoding="utf-8"))
        for ds_name in ["arguana", "quora", "trec-covid", "scidocs"]:
            for q in dev["datasets"][ds_name]["queries"]:
                qid = q["query_id"]
                cpu_cands = a123_map.get((ds_name, qid), [])
                lfm_cand = a4_lookup.get((ds_name, qid))
                comb = []
                if lfm_cand:
                    comb.append(lfm_cand)
                for c in cpu_cands:
                    if c not in comb:
                        comb.append(c)
                    if len(comb) >= 2:
                        break
                if comb:
                    n_plus_rows += 1
                    f.write(json.dumps({"dataset": ds_name, "query_id": qid, "alternates": comb[:2]}) + "\n")

    adv_eval = []
    adv_reasons = Counter()
    for c, raw in zip(adv_cases, raw_adv):
        ok, reason, norm = validate_alternate_query(c["query"], raw, allow_named_disease_aliases=True)
        adv_reasons[reason] += 1
        adv_eval.append({
            "id": c["id"],
            "category": c["category"],
            "expected_gate": c["expected_gate"],
            "query": c["query"],
            "raw_lfm3": raw,
            "valid": ok,
            "reason": reason,
            "alternates": [norm] if ok else [],
        })
    (CACHE_DIR / "adv_36_lfm3_alts.json").write_text(json.dumps(adv_eval, indent=2), encoding="utf-8")

    receipt = {
        "schema": "phoenix.contextual_retrieval_02.lfm3_alts_receipt/v1",
        "model": "LiquidAI/LFM3-1.7B-Base",
        "dtype": "bf16",
        "cohort_queries": len(cohort),
        "adv_queries": len(adv_cases),
        "load_seconds": round(load_s, 3),
        "generate_seconds": round(gen_s, 3),
        "total_gpu_window_seconds": total_s,
        "ms_per_query_amortized": round((gen_s * 1000.0) / max(1, len(cohort) + len(adv_cases)), 2),
        "peak_cuda_allocated_mib": peak_alloc,
        "peak_cuda_reserved_mib": peak_res,
        "nvidia_smi_before": smi_before,
        "nvidia_smi_after_cleanup": smi_after,
        "beir_validation_reasons": dict(reasons),
        "valid_by_dataset": dict(valid_by_ds),
        "adv_validation_reasons": dict(adv_reasons),
        "a123_plus_a4_rows": n_plus_rows,
    }
    (CACHE_DIR / "lfm3_alts_receipt.json").write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
    print(f"LFM3 GPU Window 1 finished in {total_s}s (gen={gen_s:.1f}s, valid={sum(valid_by_ds.values())}/{len(cohort)}, reasons={dict(reasons)})", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
