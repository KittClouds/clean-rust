"""FPI-00 Stage 0A.2 Frozen LFM3-1.7B-Base Extractor (Pilot & Main Deduplicated Cache).
Requires Gate 0A.2-00 PASS receipt before executing.
Strict invariant rules:
  - local_files_only=True, HF_HUB_OFFLINE=1, TRANSFORMERS_OFFLINE=1 (zero downloads)
  - use_cache=False, batch_size=1, zero padding, zero next-token generation
  - backbone frozen, eval(), requires_grad_(False), zero optimizer/LoRA
  - 2 CPU threads, BELOW_NORMAL_PRIORITY_CLASS (0x4000), RTX 3080 <= 10 GiB reserved, >= 1 GiB free
"""
from __future__ import annotations

import argparse
from collections import Counter
import ctypes
import ctypes.wintypes as wt
import datetime as dt
import hashlib
import json
import os
import pathlib
import sys
import time

sys.dont_write_bytecode = True

os.environ["OMP_NUM_THREADS"] = "2"
os.environ["MKL_NUM_THREADS"] = "2"
os.environ["HF_HUB_OFFLINE"] = "1"
os.environ["TRANSFORMERS_OFFLINE"] = "1"

FPI_V02_ROOT = pathlib.Path(r"C:\code land\clean-rust\experiments\fpi-00-frozen-plastic-interface-v02")
FPI_RUN_ROOT = pathlib.Path(r"D:\codex-runs\fpi-00-frozen-plastic-interface-v02")
MODEL_DIR = pathlib.Path(r"C:\code land\clean-rust\experiments\ff-lfm3-00\model")
HF_LOCAL_CACHE = FPI_RUN_ROOT / ".hf_cache"
HF_LOCAL_CACHE.mkdir(parents=True, exist_ok=True)
os.environ["HF_HOME"] = str(HF_LOCAL_CACHE)
os.environ["HF_HUB_CACHE"] = str(HF_LOCAL_CACHE / "hub")
os.environ["HF_MODULES_CACHE"] = str(HF_LOCAL_CACHE / "modules")

import numpy as np
import torch
import transformers
import transformers.utils as _tf_utils
import transformers.utils.import_utils as _tf_import_utils
from transformers import AutoModelForCausalLM, AutoTokenizer
from transformers.dynamic_module_utils import get_class_from_dynamic_module

_tf_import_utils._triton_available = False
_tf_utils.is_triton_available = lambda: False

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import fpi_v02_world as fw  # noqa: E402

BELOW_NORMAL_PRIORITY_CLASS = 0x4000
MAX_GPU_RESERVED_BYTES = 10 * (1024 ** 3)
MIN_GPU_FREE_BYTES = 1 * (1024 ** 3)

# Locked tolerances BEFORE inspecting any model outputs
PILOT_REPRO_TOL = 1e-5
HOOK_HS_PARITY_TOL = 1e-5

HOOK_SPECS = [
    ("L14_conv", 13),
    ("L15_global", 14),
    ("final_norm", None),
]


def check_and_pin_resources(device_check: bool = True) -> dict:
    torch.set_num_threads(2)
    k32 = ctypes.WinDLL("kernel32", use_last_error=True)
    k32.GetCurrentProcess.restype = wt.HANDLE
    hproc = k32.GetCurrentProcess()
    k32.SetPriorityClass.argtypes = [wt.HANDLE, wt.DWORD]
    k32.SetPriorityClass.restype = wt.BOOL
    k32.GetPriorityClass.argtypes = [wt.HANDLE]
    k32.GetPriorityClass.restype = wt.DWORD
    ok_prio = bool(k32.SetPriorityClass(hproc, BELOW_NORMAL_PRIORITY_CLASS))
    prio = int(k32.GetPriorityClass(hproc))
    assert prio == BELOW_NORMAL_PRIORITY_CLASS, f"Expected 0x4000 BelowNormal, got {hex(prio)}"

    class _PMC(ctypes.Structure):
        _fields_ = [
            ("cb", wt.DWORD), ("PageFaultCount", wt.DWORD),
            ("PeakWorkingSetSize", ctypes.c_size_t), ("WorkingSetSize", ctypes.c_size_t),
            ("QuotaPeakPagedPoolUsage", ctypes.c_size_t), ("QuotaPagedPoolUsage", ctypes.c_size_t),
            ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t), ("QuotaNonPagedPoolUsage", ctypes.c_size_t),
            ("PagefileUsage", ctypes.c_size_t), ("PeakPagefileUsage", ctypes.c_size_t),
        ]

    class _MEMSTAT(ctypes.Structure):
        _fields_ = [
            ("dwLength", wt.DWORD), ("dwMemoryLoad", wt.DWORD),
            ("ullTotalPhys", ctypes.c_uint64), ("ullAvailPhys", ctypes.c_uint64),
            ("ullTotalPageFile", ctypes.c_uint64), ("ullAvailPageFile", ctypes.c_uint64),
            ("ullTotalVirtual", ctypes.c_uint64), ("ullAvailVirtual", ctypes.c_uint64),
            ("ullAvailExtendedVirtual", ctypes.c_uint64),
        ]

    ms = _MEMSTAT(); ms.dwLength = ctypes.sizeof(_MEMSTAT)
    k32.GlobalMemoryStatusEx(ctypes.byref(ms))
    avail_mib = ms.ullAvailPhys / (1024 ** 2)
    assert avail_mib >= 2048.0, f"Host free RAM {avail_mib:.1f} MiB < 2048 MiB"

    pmc = _PMC(); pmc.cb = ctypes.sizeof(_PMC)
    k32.K32GetProcessMemoryInfo.argtypes = [wt.HANDLE, ctypes.POINTER(_PMC), wt.DWORD]
    k32.K32GetProcessMemoryInfo.restype = wt.BOOL
    k32.K32GetProcessMemoryInfo(hproc, ctypes.byref(pmc), pmc.cb)

    gpu_info = {}
    if device_check:
        assert torch.cuda.is_available(), "CUDA required for authorized Stage 0A.2 GPU extraction (do not auto-fallback CPU)."
        free_b, total_b = torch.cuda.mem_get_info(0)
        res_b = torch.cuda.memory_reserved(0)
        alloc_b = torch.cuda.memory_allocated(0)
        max_alloc_b = torch.cuda.max_memory_allocated(0)
        max_res_b = torch.cuda.max_memory_reserved(0)
        assert free_b >= MIN_GPU_FREE_BYTES, f"GPU free {free_b/(1024**3):.2f} GiB < 1 GiB headroom"
        assert res_b <= MAX_GPU_RESERVED_BYTES, f"GPU reserved {res_b/(1024**3):.2f} GiB > 10 GiB cap"
        gpu_info = {
            "device_name": torch.cuda.get_device_properties(0).name,
            "total_gib": round(total_b / (1024 ** 3), 3),
            "free_gib": round(free_b / (1024 ** 3), 3),
            "allocated_mib": round(alloc_b / (1024 ** 2), 2),
            "reserved_mib": round(res_b / (1024 ** 2), 2),
            "max_allocated_mib": round(max_alloc_b / (1024 ** 2), 2),
            "max_reserved_mib": round(max_res_b / (1024 ** 2), 2),
        }

    return {
        "priority_hex": hex(prio),
        "priority_set_ok": ok_prio,
        "threads": 2,
        "host_avail_mib": round(avail_mib, 2),
        "rss_mib": round(pmc.WorkingSetSize / (1024 ** 2), 2),
        "peak_rss_mib": round(pmc.PeakWorkingSetSize / (1024 ** 2), 2),
        "gpu": gpu_info,
    }


def format_public_prompt(observation: str | None, query: str, candidates: tuple | list) -> tuple[str, int, int]:
    """Strictly public formatting with NO oracle span or hidden labels; returns (text, qry_start, qry_end)."""
    obs_part = f"Observation: {observation}\n" if observation is not None else "Observation: None.\n"
    qry_prefix = f"{obs_part}Query: "
    qry_start = len(qry_prefix)
    qry_end = qry_start + len(query)
    full = f"{qry_prefix}{query}\nCandidates: {', '.join(candidates)}."
    return full, qry_start, qry_end


def sha256_file(path: pathlib.Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        while True:
            chunk = f.read(1 << 22)
            if not chunk:
                break
            h.update(chunk)
    return h.hexdigest()


class FrozenLFM3Substrate:
    def __init__(self):
        # Enforce Gate 0A.2-00 passed before loading weights
        gate_path = FPI_V02_ROOT / "STAGE-0A2-PRECONTACT-RECONCILIATION.json"
        gate = json.loads(gate_path.read_text(encoding="utf-8"))
        assert gate.get("status") == "PASS_READY_FOR_FROZEN_MODEL_CONTACT", "Gate 0A.2-00 not passed!"

        pin = gate["items"]["10_substrate_hashes_verified_unloaded"]
        for fname in ("config.json", "configuration_lfm3.py", "lfm3_conv.py", "modeling_lfm3.py", "tokenizer.json"):
            assert sha256_file(MODEL_DIR / fname) == pin[fname], f"Hash drift on {fname}"

        self.raw_config = json.loads((MODEL_DIR / "config.json").read_text(encoding="utf-8"))
        cfg_cls = get_class_from_dynamic_module("configuration_lfm3.Lfm3Config", str(MODEL_DIR), local_files_only=True)
        cfg_cls._rope_type_labels = cfg_cls._attention_layer_types
        cfg_cls.ignore_keys_at_rope_validation = {"partial_rotary_factor"}
        orig_convert = cfg_cls.convert_rope_params_to_dict

        def _patched_convert(self_cfg, **kwargs):
            res = orig_convert(self_cfg, **kwargs)
            if isinstance(self_cfg.rope_parameters, dict) and "full_attention" in self_cfg.rope_parameters:
                self_cfg.rope_parameters.pop("rope_theta", None)
                self_cfg.rope_parameters.pop("partial_rotary_factor", None)
            return res

        cfg_cls.convert_rope_params_to_dict = _patched_convert
        lfm3_cfg = cfg_cls.from_pretrained(str(MODEL_DIR), local_files_only=True)
        lfm3_cfg.layer_types = list(self.raw_config["layer_types"])
        self.lfm3_config = lfm3_cfg

        self.tokenizer = AutoTokenizer.from_pretrained(str(MODEL_DIR), config=lfm3_cfg, local_files_only=True)
        t_load = time.perf_counter()
        wrapper, loading_info = AutoModelForCausalLM.from_pretrained(
            str(MODEL_DIR),
            config=lfm3_cfg,
            local_files_only=True,
            trust_remote_code=True,
            dtype=torch.bfloat16,
            output_loading_info=True,
        )
        self.load_seconds = round(time.perf_counter() - t_load, 3)
        assert not loading_info.get("missing_keys") and not loading_info.get("mismatched_keys") and not loading_info.get("unexpected_keys")

        self.model = wrapper.model
        for p in self.model.parameters():
            p.requires_grad_(False)
        self.model.eval().to("cuda")
        self.param_count = sum(p.numel() for p in self.model.parameters())
        self.actual_forward_dtype = str(next(self.model.parameters()).dtype)
        del wrapper
        torch.cuda.empty_cache()

        assert self.raw_config["layer_types"][13] == "conv"
        assert self.raw_config["layer_types"][14] == "full_attention"
        assert hasattr(self.model, "embedding_norm")

    def tokenize_with_query_mask(self, text: str, q_start: int, q_end: int):
        enc = self.tokenizer(text, add_special_tokens=True, truncation=False,
                             return_offsets_mapping=True, return_special_tokens_mask=True)
        ids = enc["input_ids"]
        off = np.asarray(enc["offset_mapping"], dtype=np.int64)
        spec = np.asarray(enc["special_tokens_mask"], dtype=bool)
        q_mask = (off[:, 1] > q_start) & (off[:, 0] < q_end) & (~spec) & (off[:, 1] > off[:, 0])
        assert q_mask.any(), f"Empty query token mask for ({q_start}, {q_end}) on {text!r}"
        return ids, q_mask

    def extract_single_event(self, text: str, q_start: int, q_end: int, *, check_hidden_states: bool = False):
        ids, q_mask = self.tokenize_with_query_mask(text, q_start, q_end)
        ids_t = torch.tensor([ids], dtype=torch.long, device="cuda")
        captured = {}
        handles = []
        for name, l_idx in HOOK_SPECS:
            if l_idx is not None:
                def _mk(k):
                    def _hk(_mod, _inp, out):
                        captured[k] = out.detach()
                    return _hk
                handles.append(self.model.layers[l_idx].register_forward_hook(_mk(name)))
            else:
                def _nhk(_mod, _inp, out):
                    captured[name] = out.detach()
                handles.append(self.model.embedding_norm.register_forward_hook(_nhk))
        try:
            with torch.inference_mode():
                out = self.model(
                    input_ids=ids_t,
                    attention_mask=None,
                    use_cache=False,
                    output_hidden_states=check_hidden_states,
                )
        finally:
            for h in handles:
                h.remove()

        h14 = captured["L14_conv"][0].float()       # (L, 2048)
        h15 = captured["L15_global"][0].float()     # (L, 2048)
        hfn = captured["final_norm"][0].float()     # (L, 2048)
        for nm, tens in (("L14_conv", h14), ("L15_global", h15), ("final_norm", hfn)):
            assert torch.isfinite(tens).all(), f"Non-finite activation in {nm}"

        q_t = torch.as_tensor(q_mask, dtype=torch.bool, device="cuda")
        vecs = {
            "M_final": hfn.mean(dim=0).cpu().numpy().astype(np.float32),
            "F_final": hfn[-1, :].cpu().numpy().astype(np.float32),
            "L14F": h14[-1, :].cpu().numpy().astype(np.float32),
            "L14Q": h14[q_t, :].mean(dim=0).cpu().numpy().astype(np.float32),
            "L15F": h15[-1, :].cpu().numpy().astype(np.float32),
            "L15Q": h15[q_t, :].mean(dim=0).cpu().numpy().astype(np.float32),
        }

        hs_diffs = None
        if check_hidden_states:
            hs_14 = out.hidden_states[14][0].float()
            hs_15 = out.hidden_states[15][0].float()
            hs_fn = out.last_hidden_state[0].float()
            hs_diffs = {
                "L14_conv_max_diff": float((h14 - hs_14).abs().max().item()),
                "L15_global_max_diff": float((h15 - hs_15).abs().max().item()),
                "final_norm_max_diff": float((hfn - hs_fn).abs().max().item()),
            }

        return vecs, len(ids), int(q_mask.sum()), [self.tokenizer.decode([tid]) for tid, m in zip(ids, q_mask) if m], hs_diffs


def append_resource_ledger(rec: dict) -> None:
    line = json.dumps(rec) + "\n"
    with (FPI_RUN_ROOT / "RESOURCE-LEDGER.jsonl").open("a", encoding="utf-8") as f:
        f.write(line)
    with (FPI_V02_ROOT / "RESOURCE-LEDGER.jsonl").open("a", encoding="utf-8") as f:
        f.write(line)


def run_pilot(sub: FrozenLFM3Substrate, res0: dict) -> None:
    torch.cuda.reset_peak_memory_stats(0)
    t_wall0 = time.perf_counter()
    t_cpu0 = time.process_time()

    # First 32 events of DEV_TRAIN G4 seed 104000 STABLE CONTEXT_BOUND DELAYED8 rot=0
    train_p = FPI_RUN_ROOT / "stage0a1" / "dev_train_worlds.jsonl"
    pilot_row = None
    with train_p.open("r", encoding="utf-8") as f:
        for line in f:
            row = json.loads(line)
            c = row["config"]
            if c["world_seed"] == 104000 and c["stratum"] == "G4_JOINT_STRESS" and c["family"] == "STABLE" and c["track"] == "CONTEXT_BOUND" and c["feedback"] == "DELAYED8" and c["label_rotation"] == 0:
                pilot_row = row
                break
    assert pilot_row is not None
    evs = pilot_row["events"][:32]

    pass1, pass2 = [], []
    hook_diffs = []
    span_examples = []
    latencies = []

    for pass_idx, out_list in ((1, pass1), (2, pass2)):
        for i, ev in enumerate(evs):
            ex = ev["exposure"]
            txt, qs, qe = format_public_prompt(ex["observation"], ex["query"], ex["candidates"])
            t_ev0 = time.perf_counter()
            vecs, seq_len, q_cnt, q_toks, hdiff = sub.extract_single_event(
                txt, qs, qe, check_hidden_states=(pass_idx == 1 and i < 4)
            )
            torch.cuda.synchronize()
            latencies.append((time.perf_counter() - t_ev0) * 1000.0)
            out_list.append(vecs)
            if hdiff is not None:
                hook_diffs.append(hdiff)
            if pass_idx == 1 and i < 3:
                span_examples.append({
                    "step": ex["step"],
                    "query_text": ex["query"],
                    "seq_len": seq_len,
                    "query_token_count": q_cnt,
                    "decoded_query_tokens": q_toks,
                })

    max_repro_diff = {}
    for k in pass1[0]:
        a = np.stack([r[k] for r in pass1], axis=0)
        b = np.stack([r[k] for r in pass2], axis=0)
        max_repro_diff[k] = float(np.max(np.abs(a - b)))
        assert max_repro_diff[k] <= PILOT_REPRO_TOL, f"Repro tolerance exceeded for {k}: {max_repro_diff[k]}"

    max_hook_diff = max(max(d.values()) for d in hook_diffs)
    assert max_hook_diff <= HOOK_HS_PARITY_TOL, f"Hook parity failed: {max_hook_diff}"

    res1 = check_and_pin_resources(device_check=True)
    wall_s = round(time.perf_counter() - t_wall0, 3)
    cpu_s = round(time.process_time() - t_cpu0, 3)

    # Save binding, integrity, and parity receipts
    binding = {
        "schema": "kammi.fpi00.lfm3_substrate_binding.v1",
        "timestamp_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
        "model_id": "LiquidAI/LFM3-1.7B-Base",
        "local_snapshot_dir": str(MODEL_DIR),
        "torch_version": torch.__version__,
        "cuda_version": torch.version.cuda,
        "transformers_version": transformers.__version__,
        "triton_forced_disabled": True,
        "stored_weight_dtype": sub.raw_config["dtype"],
        "actual_forward_dtype": sub.actual_forward_dtype,
        "exported_feature_dtype": "float32",
        "backbone_params": sub.param_count,
        "use_cache": False,
        "batch_size": 1,
        "padding": False,
        "requires_grad": False,
        "eval_mode": True,
        "no_generation": True,
        "one_based_to_zero_based_hooks": {
            "L14_conv": {"one_based": 14, "zero_based_idx": 13, "layer_type": sub.raw_config["layer_types"][13]},
            "L15_global": {"one_based": 15, "zero_based_idx": 14, "layer_type": sub.raw_config["layer_types"][14]},
            "final_norm": {"zero_based_pre_norm_idx": 23, "module": "model.embedding_norm"},
        },
        "load_seconds": sub.load_seconds,
    }
    (FPI_V02_ROOT / "LFM3-SUBSTRATE-BINDING.json").write_text(json.dumps(binding, indent=2) + "\n", encoding="utf-8")

    integrity = {
        "schema": "kammi.fpi00.frozen_model_integrity_receipts.v1",
        "timestamp_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
        "frozen_backbone_requires_grad_any": any(p.requires_grad for p in sub.model.parameters()),
        "eval_mode": not sub.model.training,
        "loading_info_clean": True,
        "offline_env_enforced": {"HF_HUB_OFFLINE": os.environ["HF_HUB_OFFLINE"], "TRANSFORMERS_OFFLINE": os.environ["TRANSFORMERS_OFFLINE"]},
        "hook_vs_output_hidden_states_max_diff": hook_diffs,
        "max_hook_vs_hs_diff": max_hook_diff,
        "hook_parity_tolerance": HOOK_HS_PARITY_TOL,
        "hook_parity_passed": max_hook_diff <= HOOK_HS_PARITY_TOL,
        "query_span_examples": span_examples,
    }
    (FPI_V02_ROOT / "FROZEN-MODEL-INTEGRITY-RECEIPTS.json").write_text(json.dumps(integrity, indent=2) + "\n", encoding="utf-8")

    actual_cache_bytes = len(pass1) * 6 * 2048 * 4
    parity = {
        "schema": "kammi.fpi00.numerical_parity_receipts.v1",
        "timestamp_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
        "pilot_events": 32,
        "passes_per_event": 2,
        "total_pilot_forwards": 64,
        "locked_repro_tolerance": PILOT_REPRO_TOL,
        "locked_hook_tolerance": HOOK_HS_PARITY_TOL,
        "max_dual_pass_abs_diff": max_repro_diff,
        "max_hook_vs_hs_abs_diff": max_hook_diff,
        "all_finite": True,
        "mean_latency_ms_per_event": round(float(np.mean(latencies)), 3),
        "p95_latency_ms_per_event": round(float(np.percentile(latencies, 95)), 3),
        "pilot_float32_atomic_cache_bytes": actual_cache_bytes,
        "peak_cuda_allocated_mib": res1["gpu"]["max_allocated_mib"],
        "peak_cuda_reserved_mib": res1["gpu"]["max_reserved_mib"],
        "gpu_free_gib_after": res1["gpu"]["free_gib"],
        "host_peak_rss_mib": res1["peak_rss_mib"],
        "passed": True,
    }
    (FPI_V02_ROOT / "NUMERICAL-PARITY-RECEIPTS.json").write_text(json.dumps(parity, indent=2) + "\n", encoding="utf-8")

    append_resource_ledger({
        "timestamp_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
        "stage": "Stage_0A_2_Pilot",
        "task": "lfm3_dual_pass_32_events",
        "wall_s": wall_s,
        "cpu_s": cpu_s,
        "forwards_executed": 64,
        "host_start_rss_mib": res0["rss_mib"],
        "host_peak_rss_mib": res1["peak_rss_mib"],
        "host_avail_mib": res1["host_avail_mib"],
        "gpu_max_allocated_mib": res1["gpu"]["max_allocated_mib"],
        "gpu_max_reserved_mib": res1["gpu"]["max_reserved_mib"],
        "gpu_free_gib": res1["gpu"]["free_gib"],
    })
    print(f"PILOT_0A2 PASS | max_repro={max(max_repro_diff.values()):.2e} | max_hook={max_hook_diff:.2e} | "
          f"mean_ms={parity['mean_latency_ms_per_event']} | vram_res_mib={res1['gpu']['max_reserved_mib']}")


def build_role_swap_prompts(split: str) -> list[dict]:
    """Generate 48 counterfactual role-swap/mismatch diagnostic prompts strictly in-split lexicon & template."""
    lex = fw.DISJOINT_LEXICONS[split]
    ctxs = lex["contexts"]
    ents = lex["entities"]
    t_id = lex["template_ids"][0]
    obs_tpl, qry_tpl = fw.TEMPLATES_V02[t_id]
    rows = []
    # 16 base configurations x 3 binding variants = 48 prompts/split
    for i in range(16):
        c0 = ctxs[i % len(ctxs)]
        c1 = ctxs[(i + 1) % len(ctxs)]
        e0 = ents[i % len(ents)]
        e1 = ents[(i + 1) % len(ents)]
        rel = "status" if (i % 2 == 0) else "mode"
        lbl = fw.LABELS[i % 3]
        cands = tuple(fw.LABELS[(j + i) % 3] for j in range(3))

        # 0: MATCHED_BINDING
        obs0 = obs_tpl.format(ctx=c0, ent=e0, rel=rel, lbl=lbl)
        qry0 = qry_tpl.format(ctx=c0, ent=e0, rel=rel)
        # 1: ROLE_SWAPPED_BINDING (observation swaps entity and context names!)
        obs1 = obs_tpl.format(ctx=e0, ent=c0, rel=rel, lbl=lbl)
        qry1 = qry0
        # 2: REFERENT_MISMATCH (observation refers to different entity or context than query)
        if i % 2 == 0:
            obs2 = obs_tpl.format(ctx=c1, ent=e0, rel=rel, lbl=lbl)
        else:
            obs2 = obs_tpl.format(ctx=c0, ent=e1, rel=rel, lbl=lbl)
        qry2 = qry0

        for label_cls, obs_s, qry_s in ((0, obs0, qry0), (1, obs1, qry1), (2, obs2, qry2)):
            rows.append({
                "split": split,
                "pair_id": i,
                "binding_label": label_cls,  # 0=MATCHED, 1=ROLE_SWAPPED, 2=REFERENT_MISMATCH
                "observation": obs_s,
                "query": qry_s,
                "candidates": cands,
            })
    return rows


def run_extract(sub: FrozenLFM3Substrate, res0: dict) -> None:
    torch.cuda.reset_peak_memory_stats(0)
    t_wall0 = time.perf_counter()
    t_cpu0 = time.process_time()

    manifest = json.loads((FPI_V02_ROOT / "EXTRACTION-POPULATION-MANIFEST.json").read_text(encoding="utf-8"))
    stage0a1_dir = FPI_RUN_ROOT / "stage0a1"
    cache_dir = FPI_RUN_ROOT / "stage0a2_features"
    cache_dir.mkdir(parents=True, exist_ok=True)

    # Collect exact rows declared in EXTRACTION-POPULATION-MANIFEST.json
    event_rows = []
    g0_targets = manifest["partitions"]["G0_HISTORICAL_REFERENCE"]["membership_by_partition"]

    for split, g4_key in [("DEV_TRAIN", "DEV_TRAIN_G4"), ("DEV_TUNE", "DEV_TUNE_G4"), ("DEV_SENSOR_TEST", "DEV_SENSOR_TEST_G4")]:
        want_seeds = set(manifest["partitions"][g4_key]["world_seeds"])
        g0_seed = g0_targets[split]["world_seed"]
        g0_fams = set(manifest["partitions"]["G0_HISTORICAL_REFERENCE"]["families"])
        lex = fw.DISJOINT_LEXICONS[split]
        p = stage0a1_dir / f"{split.lower()}_worlds.jsonl"
        with p.open("r", encoding="utf-8") as f:
            for line in f:
                row = json.loads(line)
                c = row["config"]
                cohort = None
                if c["stratum"] == "G4_JOINT_STRESS" and c["track"] == "CONTEXT_BOUND" and c["feedback"] == "DELAYED8" and c["world_seed"] in want_seeds:
                    cohort = "G4"
                elif (
                    c["stratum"] == "G0_LEGACY" and c["track"] == "CONTEXT_BOUND" and c["feedback"] == "DELAYED8"
                    and c["world_seed"] == g0_seed and c["family"] in g0_fams and c["label_rotation"] == 0
                ):
                    cohort = "G0"
                if cohort is None:
                    continue

                if cohort == "G4":
                    ctx_pool, ent_pool = lex["contexts"], lex["entities"]
                else:
                    ctx_pool, ent_pool = fw.LEGACY_DEV_CTX, fw.LEGACY_DEV_ENT
                c_off = fw._draw(c["world_seed"], 0, 12, len(ctx_pool))
                e_off = fw._draw(c["world_seed"], 0, 11, len(ent_pool))

                for ev in row["events"]:
                    ex = ev["exposure"]
                    tr = ev["truth"]
                    txt, qs, qe = format_public_prompt(ex["observation"], ex["query"], ex["candidates"])
                    q_txt, q_qs, q_qe = format_public_prompt(None, ex["query"], ex["candidates"])
                    ckey = hashlib.sha256(f"{txt}|{qs}|{qe}".encode("utf-8")).hexdigest()[:24]
                    q_ckey = hashlib.sha256(f"{q_txt}|{q_qs}|{q_qe}".encode("utf-8")).hexdigest()[:24]

                    ctx_tok = ctx_pool[(ex["context_id"] + c_off) % len(ctx_pool)]
                    ent_tok = ent_pool[(ex["entity_id"] + e_off) % len(ent_pool)]
                    rel_tok = "status" if ex["relation_id"] == 0 else "mode"

                    event_rows.append({
                        "split": split,
                        "cohort": cohort,
                        "world_seed": c["world_seed"],
                        "family": c["family"],
                        "label_rotation": c["label_rotation"],
                        "step": ex["step"],
                        "event_id": ex["event_id"],
                        "cache_key": ckey,
                        "query_only_cache_key": q_ckey,
                        "prompt_text": txt,
                        "qry_start": qs,
                        "qry_end": qe,
                        "query_only_text": q_txt,
                        "q_qry_start": q_qs,
                        "q_qry_end": q_qe,
                        "has_observation": ex["observation"] is not None,
                        "observed_answer_index": ex["observed_answer_index"],
                        "observed_or_noobs": 3 if ex["observed_answer_index"] is None else ex["observed_answer_index"],
                        "target_index": tr["target_index"],
                        "relation_id": ex["relation_id"],
                        "context_id": ex["context_id"],
                        "entity_id": ex["entity_id"],
                        "has_marker": int(ex["has_marker"]),
                        "surface_ctx": ctx_tok,
                        "surface_ent": ent_tok,
                        "surface_rel": rel_tok,
                        "surface_key": f"{ctx_tok}|{ent_tok}|{rel_tok}",
                    })

    assert len(event_rows) == manifest["explicit_controls_and_budget"]["main_event_rows"], f"Expected 9984 rows, got {len(event_rows)}"

    # Role-swap diagnostic prompts
    roleswap_rows = []
    for sp in ("DEV_TRAIN", "DEV_TUNE", "DEV_SENSOR_TEST"):
        for r in build_role_swap_prompts(sp):
            txt, qs, qe = format_public_prompt(r["observation"], r["query"], r["candidates"])
            ckey = hashlib.sha256(f"{txt}|{qs}|{qe}".encode("utf-8")).hexdigest()[:24]
            r["cache_key"] = ckey
            r["prompt_text"] = txt
            r["qry_start"] = qs
            r["qry_end"] = qe
            roleswap_rows.append(r)

    # Deduplicate all permitted inputs
    unique_inputs = {}  # ckey -> (text, qs, qe, source_kind)
    for row in event_rows:
        unique_inputs.setdefault(row["cache_key"], (row["prompt_text"], row["qry_start"], row["qry_end"], f"main_{row['cohort']}"))
        unique_inputs.setdefault(row["query_only_cache_key"], (row["query_only_text"], row["q_qry_start"], row["q_qry_end"], "query_only"))
    for r in roleswap_rows:
        unique_inputs.setdefault(r["cache_key"], (r["prompt_text"], r["qry_start"], r["qry_end"], "roleswap"))

    assert len(unique_inputs) <= manifest["explicit_controls_and_budget"]["max_unique_forward_passes_cap"], (
        f"Unique forward count {len(unique_inputs)} exceeds cap!"
    )

    ordered_keys = sorted(unique_inputs.keys())
    key_to_idx = {k: i for i, k in enumerate(ordered_keys)}
    n_uniq = len(ordered_keys)

    feats = {k: np.empty((n_uniq, 2048), dtype=np.float32) for k in ("M_final", "F_final", "L14F", "L14Q", "L15F", "L15Q")}
    lengths = np.empty(n_uniq, dtype=np.int32)
    q_counts = np.empty(n_uniq, dtype=np.int32)
    source_kinds = Counter()

    for i, ckey in enumerate(ordered_keys):
        txt, qs, qe, sk = unique_inputs[ckey]
        source_kinds[sk] += 1
        vecs, slen, qcnt, _, _ = sub.extract_single_event(txt, qs, qe, check_hidden_states=False)
        for fk, arr in vecs.items():
            feats[fk][i] = arr
        lengths[i] = slen
        q_counts[i] = qcnt

    torch.cuda.synchronize()
    res1 = check_and_pin_resources(device_check=True)
    wall_s = round(time.perf_counter() - t_wall0, 3)
    cpu_s = round(time.process_time() - t_cpu0, 3)

    # Save immutable float32 arrays + metadata tables (drop raw prompt texts into manifest/index only as needed)
    npz_path = cache_dir / "lfm3_unique_features_f32.npz"
    np.savez(npz_path, **feats, lengths=lengths, q_counts=q_counts)
    npz_sha = sha256_file(npz_path)

    key_index_path = cache_dir / "unique_cache_index.json"
    key_index_path.write_text(json.dumps({
        "ordered_keys": ordered_keys,
        "key_to_idx": key_to_idx,
        "source_kind_counts": dict(source_kinds),
    }) + "\n", encoding="utf-8")

    # Strip prompt_text before saving lightweight row ledgers
    main_meta_path = cache_dir / "main_event_rows_meta.jsonl"
    with main_meta_path.open("w", encoding="utf-8") as f:
        for r in event_rows:
            rc = {k: v for k, v in r.items() if k not in ("prompt_text", "query_only_text")}
            rc["cache_idx"] = key_to_idx[r["cache_key"]]
            rc["query_only_cache_idx"] = key_to_idx[r["query_only_cache_key"]]
            f.write(json.dumps(rc) + "\n")

    rs_meta_path = cache_dir / "roleswap_rows_meta.jsonl"
    with rs_meta_path.open("w", encoding="utf-8") as f:
        for r in roleswap_rows:
            rc = {k: v for k, v in r.items() if k != "prompt_text"}
            rc["cache_idx"] = key_to_idx[r["cache_key"]]
            f.write(json.dumps(rc) + "\n")

    fc_manifest = {
        "schema": "kammi.fpi00.feature_cache_manifest.v1",
        "timestamp_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
        "cache_policy": "Immutable float32 read-only Stage 0A.2 cache; NEVER reusable as free historical memory in adaptive stages.",
        "unique_forward_passes_executed": n_uniq,
        "source_kind_counts": dict(source_kinds),
        "expanded_main_event_rows_covered": len(event_rows),
        "expanded_query_only_rows_covered": len(event_rows),
        "roleswap_prompts_covered": len(roleswap_rows),
        "tensors_saved": sorted(list(feats.keys())),
        "dtype": "float32",
        "shape_per_tensor": [n_uniq, 2048],
        "npz_path": str(npz_path),
        "npz_bytes": npz_path.stat().st_size,
        "npz_sha256": npz_sha,
        "key_index_sha256": sha256_file(key_index_path),
        "main_meta_sha256": sha256_file(main_meta_path),
        "roleswap_meta_sha256": sha256_file(rs_meta_path),
    }
    (FPI_V02_ROOT / "FEATURE-CACHE-MANIFEST.json").write_text(json.dumps(fc_manifest, indent=2) + "\n", encoding="utf-8")

    append_resource_ledger({
        "timestamp_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
        "stage": "Stage_0A_2_Main_Extract",
        "task": "lfm3_unique_public_inputs_extract",
        "wall_s": wall_s,
        "cpu_s": cpu_s,
        "unique_forwards_executed": n_uniq,
        "main_event_rows_covered": len(event_rows),
        "host_start_rss_mib": res0["rss_mib"],
        "host_peak_rss_mib": res1["peak_rss_mib"],
        "host_avail_mib": res1["host_avail_mib"],
        "gpu_max_allocated_mib": res1["gpu"]["max_allocated_mib"],
        "gpu_max_reserved_mib": res1["gpu"]["max_reserved_mib"],
        "gpu_free_gib": res1["gpu"]["free_gib"],
    })
    print(f"EXTRACT_0A2 PASS | uniq_forwards={n_uniq} | main_rows={len(event_rows)} | roleswap={len(roleswap_rows)} | "
          f"wall_s={wall_s} | vram_res_mib={res1['gpu']['max_reserved_mib']} | npz_mib={npz_path.stat().st_size/(1024**2):.2f}")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--phase", choices=["pilot", "extract"], required=True)
    args = parser.parse_args()

    res0 = check_and_pin_resources(device_check=True)
    sub = FrozenLFM3Substrate()
    if args.phase == "pilot":
        run_pilot(sub, res0)
    else:
        run_extract(sub, res0)


if __name__ == "__main__":
    main()
