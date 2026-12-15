"""FPI-00 Stage 0A.2R Expedition 03: Frozen LFM3-1.7B-Base Pilot & DEV_R Surface Extraction.
Enforces:
  - Total GPU batch_size=1 forward calls <= 600 (actual: 16 pilot p1 + 16 pilot p2 + 496 main = 528)
  - HF_HUB_OFFLINE=1, TRANSFORMERS_OFFLINE=1, local_files_only=True, use_cache=False
  - bfloat16 frozen weights (eval, requires_grad=False), float32 saved features
  - <= 10 GiB GPU reserved, >= 1 GiB free VRAM, >= 2 GiB free host RAM, 0x4000 BelowNormal, 2 threads
  - Public delimiter spans ONLY (obs_char_span -> L14O/L15O; qry_char_span -> L14Q/L15Q; NO_OBS -> zero obs vecs)
"""
from __future__ import annotations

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
FPI_V03_ROOT = pathlib.Path(r"C:\code land\clean-rust\experiments\fpi-00-frozen-plastic-interface-v03")
RUN_V03_ROOT = pathlib.Path(r"D:\codex-runs\fpi-00-frozen-plastic-interface-v03")
CORPUS_DIR = RUN_V03_ROOT / "stage0a2r_corpus"
FEAT_DIR = RUN_V03_ROOT / "stage0a2r_features"
MODEL_DIR = pathlib.Path(r"C:\code land\clean-rust\experiments\ff-lfm3-00\model")
HF_LOCAL_CACHE = RUN_V03_ROOT / ".hf_cache"
HF_LOCAL_CACHE.mkdir(parents=True, exist_ok=True)
os.environ["HF_HOME"] = str(HF_LOCAL_CACHE)
os.environ["HF_HUB_CACHE"] = str(HF_LOCAL_CACHE / "hub")
os.environ["HF_MODULES_CACHE"] = str(HF_LOCAL_CACHE / "modules")

import numpy as np
import torch
import transformers.utils as _tf_utils
import transformers.utils.import_utils as _tf_import_utils
from transformers import AutoModelForCausalLM, AutoTokenizer
from transformers.dynamic_module_utils import get_class_from_dynamic_module

_tf_import_utils._triton_available = False
_tf_utils.is_triton_available = lambda: False

BELOW_NORMAL_PRIORITY_CLASS = 0x4000
MAX_GPU_RESERVED_BYTES = 10 * (1024 ** 3)
MIN_GPU_FREE_BYTES = 1 * (1024 ** 3)
MIN_HOST_FREE_MIB = 2048.0
PILOT_REPRO_TOL = 1e-5
HOOK_HS_PARITY_TOL = 1e-5
FORWARD_HARD_CAP = 600

HOOK_SPECS = [
    ("L14_conv", 13),
    ("L15_global", 14),
    ("final_norm", None),
]


def sha256_file(path: pathlib.Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        while True:
            b = f.read(1 << 22)
            if not b:
                break
            h.update(b)
    return h.hexdigest()


def check_resources(require_gpu: bool = True) -> dict:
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
    assert prio == BELOW_NORMAL_PRIORITY_CLASS, f"Expected 0x4000, got {hex(prio)}"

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

    ms = _MEMSTAT()
    ms.dwLength = ctypes.sizeof(_MEMSTAT)
    k32.GlobalMemoryStatusEx(ctypes.byref(ms))
    avail_mib = ms.ullAvailPhys / (1024 ** 2)
    assert avail_mib >= MIN_HOST_FREE_MIB, f"Host free RAM {avail_mib:.1f} MiB < {MIN_HOST_FREE_MIB}"

    pmc = _PMC()
    pmc.cb = ctypes.sizeof(_PMC)
    k32.K32GetProcessMemoryInfo.argtypes = [wt.HANDLE, ctypes.POINTER(_PMC), wt.DWORD]
    k32.K32GetProcessMemoryInfo.restype = wt.BOOL
    k32.K32GetProcessMemoryInfo(hproc, ctypes.byref(pmc), pmc.cb)

    gpu = {}
    if require_gpu:
        assert torch.cuda.is_available(), "CUDA required for Stage 0A.2R GPU extraction"
        free_b, total_b = torch.cuda.mem_get_info(0)
        res_b = torch.cuda.memory_reserved(0)
        alloc_b = torch.cuda.memory_allocated(0)
        assert free_b >= MIN_GPU_FREE_BYTES, f"GPU free {free_b/(1024**3):.2f} GiB < 1 GiB headroom"
        assert res_b <= MAX_GPU_RESERVED_BYTES, f"GPU reserved {res_b/(1024**3):.2f} GiB > 10 GiB cap"
        gpu = {
            "device_name": torch.cuda.get_device_properties(0).name,
            "total_gib": round(total_b / (1024 ** 3), 3),
            "free_gib": round(free_b / (1024 ** 3), 3),
            "allocated_mib": round(alloc_b / (1024 ** 2), 2),
            "reserved_mib": round(res_b / (1024 ** 2), 2),
            "max_allocated_mib": round(torch.cuda.max_memory_allocated(0) / (1024 ** 2), 2),
            "max_reserved_mib": round(torch.cuda.max_memory_reserved(0) / (1024 ** 2), 2),
        }

    return {
        "priority_hex": hex(prio),
        "priority_ok": ok_prio,
        "threads": 2,
        "host_avail_mib": round(avail_mib, 2),
        "rss_mib": round(pmc.WorkingSetSize / (1024 ** 2), 2),
        "peak_rss_mib": round(pmc.PeakWorkingSetSize / (1024 ** 2), 2),
        "gpu": gpu,
    }


def append_resource_ledger(rec: dict) -> None:
    line = json.dumps(rec) + "\n"
    for p in (RUN_V03_ROOT / "RESOURCE-LEDGER.jsonl", FPI_V03_ROOT / "RESOURCE-LEDGER.jsonl"):
        p.parent.mkdir(parents=True, exist_ok=True)
        with p.open("a", encoding="utf-8") as f:
            f.write(line)


class FrozenLFM3Extractor:
    def __init__(self) -> None:
        auth = json.loads((FPI_V03_ROOT / "authorization-boundary-v03.json").read_text(encoding="utf-8"))
        assert auth.get("stage_0a2r_execution_authorized") is True
        assert auth.get("model_contact_cap_unique_forwards") == FORWARD_HARD_CAP

        v02_gate = json.loads((FPI_V02_ROOT / "STAGE-0A2-PRECONTACT-RECONCILIATION.json").read_text(encoding="utf-8"))
        pin = v02_gate["items"]["10_substrate_hashes_verified_unloaded"]
        for fname in ("config.json", "configuration_lfm3.py", "lfm3_conv.py", "modeling_lfm3.py", "tokenizer.json", "model.safetensors"):
            assert sha256_file(MODEL_DIR / fname) == pin[fname], f"Model file hash drift on {fname}"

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
        self.tokenizer = AutoTokenizer.from_pretrained(str(MODEL_DIR), config=lfm3_cfg, local_files_only=True)

        t0 = time.perf_counter()
        wrapper, loading_info = AutoModelForCausalLM.from_pretrained(
            str(MODEL_DIR),
            config=lfm3_cfg,
            local_files_only=True,
            trust_remote_code=True,
            dtype=torch.bfloat16,
            output_loading_info=True,
        )
        self.load_seconds = round(time.perf_counter() - t0, 3)
        assert not loading_info.get("missing_keys") and not loading_info.get("mismatched_keys") and not loading_info.get("unexpected_keys")

        self.model = wrapper.model
        for p in self.model.parameters():
            p.requires_grad_(False)
        self.model.eval().to("cuda")
        self.param_count = sum(p.numel() for p in self.model.parameters())
        self.dtype_str = str(next(self.model.parameters()).dtype)
        del wrapper
        torch.cuda.empty_cache()

        assert self.raw_config["layer_types"][13] == "conv"
        assert self.raw_config["layer_types"][14] == "full_attention"

    def tokenize_spans(self, text: str, obs_span: list[int], qry_span: list[int]):
        enc = self.tokenizer(
            text,
            add_special_tokens=True,
            truncation=False,
            return_offsets_mapping=True,
            return_special_tokens_mask=True,
        )
        ids = enc["input_ids"]
        off = np.asarray(enc["offset_mapping"], dtype=np.int64)
        spec = np.asarray(enc["special_tokens_mask"], dtype=bool)
        non_empty = (~spec) & (off[:, 1] > off[:, 0])

        q_start, q_end = qry_span
        q_mask = non_empty & (off[:, 1] > q_start) & (off[:, 0] < q_end)
        assert q_mask.any(), f"Empty query mask on {text!r}"

        o_start, o_end = obs_span
        if o_start >= 0 and o_end > o_start:
            o_mask = non_empty & (off[:, 1] > o_start) & (off[:, 0] < o_end)
            assert o_mask.any(), f"Empty obs mask on {text!r}"
        else:
            o_mask = None
        return ids, o_mask, q_mask

    def extract_one(self, rec: dict, *, check_hidden_states: bool = False):
        ids, o_mask, q_mask = self.tokenize_spans(rec["prompt_text"], rec["obs_char_span"], rec["qry_char_span"])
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

        h14 = captured["L14_conv"][0].float()
        h15 = captured["L15_global"][0].float()
        hfn = captured["final_norm"][0].float()
        for nm, t in (("L14_conv", h14), ("L15_global", h15), ("final_norm", hfn)):
            assert torch.isfinite(t).all(), f"Non-finite activation in {nm}"

        q_t = torch.as_tensor(q_mask, dtype=torch.bool, device="cuda")
        l14q = h14[q_t, :].mean(dim=0).cpu().numpy().astype(np.float32)
        l15q = h15[q_t, :].mean(dim=0).cpu().numpy().astype(np.float32)
        m_final = hfn.mean(dim=0).cpu().numpy().astype(np.float32)

        if o_mask is not None:
            o_t = torch.as_tensor(o_mask, dtype=torch.bool, device="cuda")
            l14o = h14[o_t, :].mean(dim=0).cpu().numpy().astype(np.float32)
            l15o = h15[o_t, :].mean(dim=0).cpu().numpy().astype(np.float32)
        else:
            l14o = np.zeros(2048, dtype=np.float32)
            l15o = np.zeros(2048, dtype=np.float32)

        hs_diffs = None
        if check_hidden_states:
            hs_diffs = {
                "L14_conv_max_diff": float((h14 - out.hidden_states[14][0].float()).abs().max().item()),
                "L15_global_max_diff": float((h15 - out.hidden_states[15][0].float()).abs().max().item()),
                "final_norm_max_diff": float((hfn - out.last_hidden_state[0].float()).abs().max().item()),
            }

        return {
            "L14O": l14o,
            "L14Q": l14q,
            "L15O": l15o,
            "L15Q": l15q,
            "M_final": m_final,
        }, len(ids), hs_diffs


def main() -> None:
    FEAT_DIR.mkdir(parents=True, exist_ok=True)
    res_pre = check_resources(require_gpu=True)
    ext = FrozenLFM3Extractor()
    res_loaded = check_resources(require_gpu=True)

    # Load manifest & locked 512 prompts
    man = json.loads((FPI_V03_ROOT / "MATCHED-BINDING-COUNTERFACTUAL-MANIFEST.json").read_text(encoding="utf-8"))
    all_recs = []
    for sname in ("dev_r_train", "dev_r_tune", "dev_r_confirm"):
        p = pathlib.Path(man["artifact_files"][sname]["path"])
        assert sha256_file(p) == man["artifact_files"][sname]["sha256"]
        with p.open("r", encoding="utf-8") as f:
            for line in f:
                all_recs.append(json.loads(line))
    all_recs.sort(key=lambda r: r["cache_idx"])
    n_total = len(all_recs)
    assert n_total == man["forward_pass_budget_lock"]["unique_prompts_planned"] == 512

    n_pilot = man["forward_pass_budget_lock"]["pilot_recheck_forwards"]
    assert n_pilot == 16
    assert n_total + n_pilot <= FORWARD_HARD_CAP

    # Pre-allocate float32 arrays (only 5 * 512 * 2048 * 4 B = ~21 MiB)
    arr_l14o = np.zeros((n_total, 2048), dtype=np.float32)
    arr_l14q = np.zeros((n_total, 2048), dtype=np.float32)
    arr_l15o = np.zeros((n_total, 2048), dtype=np.float32)
    arr_l15q = np.zeros((n_total, 2048), dtype=np.float32)
    arr_mf = np.zeros((n_total, 2048), dtype=np.float32)

    torch.cuda.reset_peak_memory_stats(0)
    t_gpu_wall0 = time.perf_counter()
    t_gpu_cpu0 = time.process_time()
    forward_calls = 0

    # --- Phase A: 16-prompt dual-pass Pilot (pass1 fills cache 0..15; pass2 verifies determinism + hook parity) ---
    pilot_p1 = []
    for i in range(n_pilot):
        vecs, n_tok, _ = ext.extract_one(all_recs[i], check_hidden_states=False)
        forward_calls += 1
        arr_l14o[i] = vecs["L14O"]
        arr_l14q[i] = vecs["L14Q"]
        arr_l15o[i] = vecs["L15O"]
        arr_l15q[i] = vecs["L15Q"]
        arr_mf[i] = vecs["M_final"]
        pilot_p1.append((vecs, n_tok))

    max_repro_diff = 0.0
    max_hook_diff = 0.0
    for i in range(n_pilot):
        vecs2, n_tok2, hs_d = ext.extract_one(all_recs[i], check_hidden_states=True)
        forward_calls += 1
        assert n_tok2 == pilot_p1[i][1]
        for k in ("L14O", "L14Q", "L15O", "L15Q", "M_final"):
            d = float(np.abs(pilot_p1[i][0][k] - vecs2[k]).max())
            max_repro_diff = max(max_repro_diff, d)
        max_hook_diff = max(max_hook_diff, max(hs_d.values()))

    assert max_repro_diff <= PILOT_REPRO_TOL, f"Pilot repro diff {max_repro_diff} > {PILOT_REPRO_TOL}"
    assert max_hook_diff <= HOOK_HS_PARITY_TOL, f"Pilot hook diff {max_hook_diff} > {HOOK_HS_PARITY_TOL}"
    pilot_wall_s = round(time.perf_counter() - t_gpu_wall0, 3)

    # --- Phase B: Remaining 496 unique prompts (strictly <= 600 total forward calls) ---
    for i in range(n_pilot, n_total):
        vecs, _, _ = ext.extract_one(all_recs[i], check_hidden_states=False)
        forward_calls += 1
        arr_l14o[i] = vecs["L14O"]
        arr_l14q[i] = vecs["L14Q"]
        arr_l15o[i] = vecs["L15O"]
        arr_l15q[i] = vecs["L15Q"]
        arr_mf[i] = vecs["M_final"]
        if (i + 1) % 128 == 0:
            check_resources(require_gpu=True)

    gpu_wall_s = round(time.perf_counter() - t_gpu_wall0, 3)
    gpu_cpu_s = round(time.process_time() - t_gpu_cpu0, 3)
    res_end = check_resources(require_gpu=True)

    assert forward_calls == 528 and forward_calls <= FORWARD_HARD_CAP

    # Verify zeroed NO_OBS obs vectors & non-zero visible obs vectors
    noobs_idx = [r["cache_idx"] for r in all_recs if r["observed_presence"] == 0]
    vis_idx = [r["cache_idx"] for r in all_recs if r["observed_presence"] == 1]
    assert float(np.abs(arr_l14o[noobs_idx]).max()) == 0.0
    assert float(np.abs(arr_l15o[noobs_idx]).max()) == 0.0
    assert float(np.abs(arr_l14o[vis_idx]).min()) >= 0.0 and float(np.linalg.norm(arr_l14o[vis_idx], axis=1).min()) > 1.0

    # Atomic save immutable cache
    npz_tmp = FEAT_DIR / "lfm3_dev_r_features_f32.npz.tmp"
    npz_final = FEAT_DIR / "lfm3_dev_r_features_f32.npz"
    with npz_tmp.open("wb") as f:
        np.savez(f, L14O=arr_l14o, L14Q=arr_l14q, L15O=arr_l15o, L15Q=arr_l15q, M_final=arr_mf)
    npz_tmp.replace(npz_final)
    npz_sha = sha256_file(npz_final)

    pilot_receipt = {
        "campaign": "fpi-00-frozen-plastic-interface-v03",
        "stage": "0A.2R_EXP03_PILOT_AND_EXTRACT",
        "timestamp_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
        "model_param_count": ext.param_count,
        "forward_dtype": ext.dtype_str,
        "load_seconds": ext.load_seconds,
        "pilot_n_prompts": n_pilot,
        "pilot_max_repro_diff": max_repro_diff,
        "pilot_max_hook_hs_diff": max_hook_diff,
        "pilot_pass": True,
        "pilot_wall_seconds": pilot_wall_s,
        "total_unique_prompts": n_total,
        "total_gpu_forward_calls": forward_calls,
        "forward_hard_cap": FORWARD_HARD_CAP,
        "gpu_wall_seconds": gpu_wall_s,
        "gpu_cpu_seconds": gpu_cpu_s,
        "within_120s_initial_gpu_review": gpu_wall_s <= 120.0,
        "cache_file": str(npz_final),
        "cache_size_bytes": npz_final.stat().st_size,
        "cache_sha256": npz_sha,
        "resources_pre": res_pre,
        "resources_loaded": res_loaded,
        "resources_end": res_end,
    }
    (FPI_V03_ROOT / "EXP03-EXTRACT-RECEIPT.json").write_text(json.dumps(pilot_receipt, indent=2), encoding="utf-8")

    append_resource_ledger({
        "phase": "EXP03_FROZEN_LFM3_GPU_EXTRACTION",
        "timestamp_utc": pilot_receipt["timestamp_utc"],
        "device": res_end["gpu"]["device_name"],
        "unique_prompts": n_total,
        "total_gpu_forwards": forward_calls,
        "forward_cap": FORWARD_HARD_CAP,
        "wall_seconds": gpu_wall_s,
        "cpu_seconds": gpu_cpu_s,
        "host_avail_mib_end": res_end["host_avail_mib"],
        "rss_mib_end": res_end["rss_mib"],
        "gpu_max_allocated_mib": res_end["gpu"]["max_allocated_mib"],
        "gpu_max_reserved_mib": res_end["gpu"]["max_reserved_mib"],
        "gpu_free_gib_end": res_end["gpu"]["free_gib"],
        "cache_sha256": npz_sha,
    })

    print(
        f"EXP03_EXTRACT PASS | forwards={forward_calls}/600 | repro_diff={max_repro_diff:.2e} "
        f"| hook_diff={max_hook_diff:.2e} | gpu_wall_s={gpu_wall_s} | npz_sha={npz_sha[:16]}"
    )


if __name__ == "__main__":
    main()
