"""FPI-00 Stage 0A.2R v04 Expedition 02: Frozen LFM3-1.7B-Base Dual-Depth Token-Level Extraction.
Implements two-phase resource governance:
  - Phase A (Bounded Model Load): pre-load host >= 7 GiB (7,168 MiB), incremental load RSS <= 5,120 MiB
  - Phase B (Post-Load Extraction): post-load baseline -> incremental RSS <= 2,048 MiB, host >= 2 GiB,
    GPU <= 10 GiB reserved, >= 1 GiB free VRAM, total forward calls <= 2,400, wall <= 300 s
  - Saves disk-sharded float16 L14_conv + L15_global word representations using PUBLIC delimiters ONLY.
  - Zero gold spans, roles, candidate inventories, or hidden oracle labels in inference shards.
"""
from __future__ import annotations

import ctypes
import ctypes.wintypes as wt
import datetime as dt
import hashlib
import json
import os
import pathlib
import re
import sys
import time

sys.dont_write_bytecode = True
os.environ["OMP_NUM_THREADS"] = "2"
os.environ["MKL_NUM_THREADS"] = "2"
os.environ["HF_HUB_OFFLINE"] = "1"
os.environ["TRANSFORMERS_OFFLINE"] = "1"

V04_ROOT = pathlib.Path(r"C:\code land\clean-rust\experiments\fpi-00-frozen-plastic-interface-v04")
V02_ROOT = pathlib.Path(r"C:\code land\clean-rust\experiments\fpi-00-frozen-plastic-interface-v02")
RUN_V04 = pathlib.Path(r"D:\codex-runs\fpi-00-frozen-plastic-interface-v04")
SHARD_DIR = RUN_V04 / "stage0a2r_token_shards"
MODEL_DIR = pathlib.Path(r"C:\code land\clean-rust\experiments\ff-lfm3-00\model")
HF_CACHE = RUN_V04 / ".hf_cache"
HF_CACHE.mkdir(parents=True, exist_ok=True)
os.environ["HF_HOME"] = str(HF_CACHE)
os.environ["HF_HUB_CACHE"] = str(HF_CACHE / "hub")
os.environ["HF_MODULES_CACHE"] = str(HF_CACHE / "modules")

import numpy as np
import torch
import transformers.utils as _tf_utils
import transformers.utils.import_utils as _tf_import_utils
from transformers import AutoModelForCausalLM, AutoTokenizer
from transformers.dynamic_module_utils import get_class_from_dynamic_module

_tf_import_utils._triton_available = False
_tf_utils.is_triton_available = lambda: False

BELOW_NORMAL_PRIORITY_CLASS = 0x4000
MAX_SPAN_WORDS = 3
SHARD_SIZE = 64
FORWARD_CAP = 2400
MAX_GPU_RESERVED_BYTES = 10 * (1024 ** 3)
MIN_GPU_FREE_BYTES = 1 * (1024 ** 3)
PRELOAD_MIN_HOST_MIB = 7168.0
PHASE_A_LOAD_INC_CAP_MIB = 5120.0
PHASE_B_INC_CAP_MIB = 2048.0
MIN_ONGOING_HOST_MIB = 2048.0
PILOT_REPRO_TOL = 1e-5
HOOK_PARITY_TOL = 1e-5
WORD_RE = re.compile(r"[A-Za-z0-9]+(?:[-'][A-Za-z0-9]+)*")


class _PMC_EX(ctypes.Structure):
    _fields_ = [
        ("cb", wt.DWORD), ("PageFaultCount", wt.DWORD),
        ("PeakWorkingSetSize", ctypes.c_size_t), ("WorkingSetSize", ctypes.c_size_t),
        ("QuotaPeakPagedPoolUsage", ctypes.c_size_t), ("QuotaPagedPoolUsage", ctypes.c_size_t),
        ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t), ("QuotaNonPagedPoolUsage", ctypes.c_size_t),
        ("PagefileUsage", ctypes.c_size_t), ("PeakPagefileUsage", ctypes.c_size_t),
        ("PrivateUsage", ctypes.c_size_t),
    ]


class _MEMSTAT(ctypes.Structure):
    _fields_ = [
        ("dwLength", wt.DWORD), ("dwMemoryLoad", wt.DWORD),
        ("ullTotalPhys", ctypes.c_uint64), ("ullAvailPhys", ctypes.c_uint64),
        ("ullTotalPageFile", ctypes.c_uint64), ("ullAvailPageFile", ctypes.c_uint64),
        ("ullTotalVirtual", ctypes.c_uint64), ("ullAvailVirtual", ctypes.c_uint64),
        ("ullAvailExtendedVirtual", ctypes.c_uint64),
    ]


def sha256_file(p: pathlib.Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        while c := f.read(1 << 22):
            h.update(c)
    return h.hexdigest()


def sample_resources(require_gpu: bool = False) -> dict:
    torch.set_num_threads(2)
    k32 = ctypes.WinDLL("kernel32", use_last_error=True)
    k32.GetCurrentProcess.restype = wt.HANDLE
    hp = k32.GetCurrentProcess()
    k32.SetPriorityClass.argtypes = [wt.HANDLE, wt.DWORD]
    k32.SetPriorityClass.restype = wt.BOOL
    k32.GetPriorityClass.argtypes = [wt.HANDLE]
    k32.GetPriorityClass.restype = wt.DWORD
    k32.SetPriorityClass(hp, BELOW_NORMAL_PRIORITY_CLASS)
    prio = int(k32.GetPriorityClass(hp))
    assert prio == BELOW_NORMAL_PRIORITY_CLASS

    ms = _MEMSTAT()
    ms.dwLength = ctypes.sizeof(_MEMSTAT)
    k32.GlobalMemoryStatusEx(ctypes.byref(ms))
    avail_mib = round(ms.ullAvailPhys / (1024 ** 2), 2)

    pmc = _PMC_EX()
    pmc.cb = ctypes.sizeof(_PMC_EX)
    k32.K32GetProcessMemoryInfo.argtypes = [wt.HANDLE, ctypes.POINTER(_PMC_EX), wt.DWORD]
    k32.K32GetProcessMemoryInfo.restype = wt.BOOL
    k32.K32GetProcessMemoryInfo(hp, ctypes.byref(pmc), pmc.cb)

    gpu = {}
    if require_gpu:
        assert torch.cuda.is_available()
        free_b, total_b = torch.cuda.mem_get_info(0)
        res_b = torch.cuda.memory_reserved(0)
        alloc_b = torch.cuda.memory_allocated(0)
        assert free_b >= MIN_GPU_FREE_BYTES, f"GPU free {free_b/(1024**3):.2f} GiB < 1 GiB"
        assert res_b <= MAX_GPU_RESERVED_BYTES, f"GPU reserved {res_b/(1024**3):.2f} GiB > 10 GiB"
        gpu = {
            "device": torch.cuda.get_device_properties(0).name,
            "total_gib": round(total_b / (1024 ** 3), 3),
            "free_gib": round(free_b / (1024 ** 3), 3),
            "allocated_mib": round(alloc_b / (1024 ** 2), 2),
            "reserved_mib": round(res_b / (1024 ** 2), 2),
            "max_allocated_mib": round(torch.cuda.max_memory_allocated(0) / (1024 ** 2), 2),
            "max_reserved_mib": round(torch.cuda.max_memory_reserved(0) / (1024 ** 2), 2),
        }

    return {
        "priority_hex": hex(prio),
        "host_avail_mib": avail_mib,
        "rss_mib": round(pmc.WorkingSetSize / (1024 ** 2), 2),
        "peak_rss_mib": round(pmc.PeakWorkingSetSize / (1024 ** 2), 2),
        "private_mib": round(pmc.PrivateUsage / (1024 ** 2), 2),
        "gpu": gpu,
    }


def append_resource_ledger(rec: dict) -> None:
    line = json.dumps(rec) + "\n"
    for p in (RUN_V04 / "RESOURCE-LEDGER.jsonl", V04_ROOT / "RESOURCE-LEDGER.jsonl"):
        p.parent.mkdir(parents=True, exist_ok=True)
        with p.open("a", encoding="utf-8") as f:
            f.write(line)


def pause_and_abort(reason: str, snap: dict) -> None:
    pause_p = V04_ROOT / "RESOURCE-BOUNDARY-PAUSE-EXP02.json"
    pause_p.write_text(json.dumps({
        "schema": "kammi.fpi00.v04.resource_boundary_pause.v1",
        "timestamp_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
        "reason": reason,
        "snapshot": snap,
    }, indent=2), encoding="utf-8")
    raise RuntimeError(f"RESOURCE_BOUNDARY_PAUSE: {reason}")


def public_word_char_spans(text: str, char_span: list[int]) -> tuple[list[tuple[int, int]], list[str]]:
    s, e = char_span
    if s < 0 or e <= s:
        return [], []
    sub = text[s:e]
    spans, strs = [], []
    for m in WORD_RE.finditer(sub):
        spans.append((s + m.start(), s + m.end()))
        strs.append(m.group(0))
    return spans, strs


def contiguous_span_indices(n_words: int, max_span_words: int = MAX_SPAN_WORDS) -> list[tuple[int, int]]:
    out = []
    for i in range(n_words):
        for j in range(i, min(n_words, i + max_span_words)):
            out.append((i, j))
    return out


class CanonicalTokCache:
    def __init__(self, tok):
        self.tok = tok
        self.cache: dict[str, tuple[int, ...]] = {}

    def encode_phrase(self, phrase: str) -> tuple[int, ...]:
        k = phrase.strip(" ,.:;?!'\"")
        got = self.cache.get(k)
        if got is None:
            got = tuple(int(x) for x in self.tok(" " + k, add_special_tokens=False)["input_ids"]) if k else ()
            self.cache[k] = got
        return got


def load_lfm3_bounded(pre_snap: dict):
    cfg = json.loads((MODEL_DIR / "config.json").read_text(encoding="utf-8"))
    cfg_cls = get_class_from_dynamic_module("configuration_lfm3.Lfm3Config", str(MODEL_DIR), local_files_only=True)
    cfg_cls._rope_type_labels = cfg_cls._attention_layer_types
    cfg_cls.ignore_keys_at_rope_validation = {"partial_rotary_factor"}
    orig_conv = cfg_cls.convert_rope_params_to_dict

    def _patched(self_c, **kw):
        res = orig_conv(self_c, **kw)
        if isinstance(self_c.rope_parameters, dict) and "full_attention" in self_c.rope_parameters:
            self_c.rope_parameters.pop("rope_theta", None)
            self_c.rope_parameters.pop("partial_rotary_factor", None)
        return res

    cfg_cls.convert_rope_params_to_dict = _patched
    lfm3_cfg = cfg_cls.from_pretrained(str(MODEL_DIR), local_files_only=True)
    lfm3_cfg.layer_types = list(cfg["layer_types"])
    tokenizer = AutoTokenizer.from_pretrained(str(MODEL_DIR), config=lfm3_cfg, local_files_only=True)

    t0 = time.perf_counter()
    wrapper, linfo = AutoModelForCausalLM.from_pretrained(
        str(MODEL_DIR),
        config=lfm3_cfg,
        local_files_only=True,
        trust_remote_code=True,
        dtype=torch.bfloat16,
        output_loading_info=True,
    )
    assert not linfo.get("missing_keys") and not linfo.get("mismatched_keys") and not linfo.get("unexpected_keys")
    model = wrapper.model
    for p in model.parameters():
        p.requires_grad_(False)
    model.eval().to("cuda")
    load_s = round(time.perf_counter() - t0, 3)
    del wrapper
    torch.cuda.empty_cache()

    post_snap = sample_resources(require_gpu=True)
    phase_a_inc = round(post_snap["peak_rss_mib"] - pre_snap["rss_mib"], 2)
    if phase_a_inc > PHASE_A_LOAD_INC_CAP_MIB:
        pause_and_abort(f"Phase A load inc RSS {phase_a_inc} > {PHASE_A_LOAD_INC_CAP_MIB}", post_snap)
    if post_snap["host_avail_mib"] < MIN_ONGOING_HOST_MIB:
        pause_and_abort(f"Post-load host free {post_snap['host_avail_mib']} < {MIN_ONGOING_HOST_MIB}", post_snap)

    return model, tokenizer, load_s, post_snap, phase_a_inc


def extract_prompt_tokens(model, tokenizer, rec: dict, *, check_hs: bool = False):
    text = rec["prompt_text"]
    enc = tokenizer(text, add_special_tokens=True, truncation=False, return_offsets_mapping=True, return_special_tokens_mask=True)
    ids = enc["input_ids"]
    off = np.asarray(enc["offset_mapping"], dtype=np.int64)
    spec = np.asarray(enc["special_tokens_mask"], dtype=bool)
    non_spec = (~spec) & (off[:, 1] > off[:, 0])

    obs_wspans, obs_words = public_word_char_spans(text, rec["obs_char_span"])
    qry_wspans, qry_words = public_word_char_spans(text, rec["qry_char_span"])
    assert len(qry_wspans) >= 3, f"Expected >=3 query words on {text!r}"

    ids_t = torch.tensor([ids], dtype=torch.long, device="cuda")
    cap = {}
    h14_h = model.layers[13].register_forward_hook(lambda _m, _i, out: cap.__setitem__("L14", out.detach()))
    h15_h = model.layers[14].register_forward_hook(lambda _m, _i, out: cap.__setitem__("L15", out.detach()))
    try:
        with torch.inference_mode():
            out = model(input_ids=ids_t, attention_mask=None, use_cache=False, output_hidden_states=check_hs)
    finally:
        h14_h.remove()
        h15_h.remove()

    h14 = cap["L14"][0].float().cpu().numpy()
    h15 = cap["L15"][0].float().cpu().numpy()
    assert np.isfinite(h14).all() and np.isfinite(h15).all()

    hs_diff = 0.0
    if check_hs:
        d14 = float(np.abs(h14 - out.hidden_states[14][0].float().cpu().numpy()).max())
        d15 = float(np.abs(h15 - out.hidden_states[15][0].float().cpu().numpy()).max())
        hs_diff = max(d14, d15)

    def _pool_words(wspans):
        if not wspans:
            return np.zeros((0, 2048), dtype=np.float32), np.zeros((0, 2048), dtype=np.float32)
        o14, o15 = [], []
        for ws, we in wspans:
            m = non_spec & (off[:, 1] > ws) & (off[:, 0] < we)
            assert m.any(), f"Empty token mask for word ({ws}, {we}) {text[ws:we]!r} in {text!r}"
            o14.append(h14[m].mean(axis=0))
            o15.append(h15[m].mean(axis=0))
        return np.stack(o14, axis=0), np.stack(o15, axis=0)

    o14_f32, o15_f32 = _pool_words(obs_wspans)
    q14_f32, q15_f32 = _pool_words(qry_wspans)
    return {
        "n_tokens": len(ids),
        "obs_words": obs_words,
        "qry_words": qry_words,
        "obs_l14_f32": o14_f32,
        "obs_l15_f32": o15_f32,
        "qry_l14_f32": q14_f32,
        "qry_l15_f32": q15_f32,
        "obs_present": int(rec["observed_presence"]),
    }, hs_diff


def main() -> None:
    SHARD_DIR.mkdir(parents=True, exist_ok=True)
    gate00 = json.loads((V04_ROOT / "GATE-00-CUSTODY-AND-PREFLIGHT.json").read_text(encoding="utf-8"))
    assert gate00["custody_verified"] is True

    man = json.loads((V04_ROOT / "FRESH-BINDING-POPULATION-MANIFEST.json").read_text(encoding="utf-8"))
    uniq_p = pathlib.Path(man["files"]["unique_prompts"]["path"])
    assert sha256_file(uniq_p) == man["files"]["unique_prompts"]["sha256"]
    unique_items = [json.loads(l) for l in uniq_p.open("r", encoding="utf-8")]
    unique_items.sort(key=lambda r: r["cache_idx"])
    n_total = len(unique_items)
    n_pilot = man["forward_pass_budget_lock"]["pilot_recheck_forwards"]
    assert n_total + n_pilot <= FORWARD_CAP

    # Pre-load gate check (>= 7 GiB available host RAM)
    pre_snap = sample_resources(require_gpu=True)
    if pre_snap["host_avail_mib"] < PRELOAD_MIN_HOST_MIB:
        pause_and_abort(f"Pre-load host available RAM {pre_snap['host_avail_mib']} MiB < {PRELOAD_MIN_HOST_MIB} MiB (7 GiB)", pre_snap)

    # Phase A: Bounded Model Load (<= 5,120 MiB inc RSS)
    model, tokenizer, load_s, post_load_snap, phase_a_inc = load_lfm3_bounded(pre_snap)
    phase_b_base_rss = post_load_snap["rss_mib"]
    max_phase_b_inc_rss = 0.0
    min_host_avail = post_load_snap["host_avail_mib"]

    tok_cache = CanonicalTokCache(tokenizer)

    def _build_public_spans_meta(ext_item: dict, rec: dict) -> dict:
        ow = ext_item["obs_words"]
        qw = ext_item["qry_words"]
        o_sp = contiguous_span_indices(len(ow), MAX_SPAN_WORDS) if ow else []
        q_sp = contiguous_span_indices(len(qw), MAX_SPAN_WORDS)
        o_toks = [tok_cache.encode_phrase(" ".join(ow[i : j + 1])) for i, j in o_sp]
        q_toks = [tok_cache.encode_phrase(" ".join(qw[i : j + 1])) for i, j in q_sp]
        eq = np.zeros((len(o_sp), len(q_sp)), dtype=np.uint8)
        for oi, ot in enumerate(o_toks):
            for qi, qt in enumerate(q_toks):
                if ot and ot == qt:
                    eq[oi, qi] = 1
        return {
            "cache_idx": rec["cache_idx"],
            "obs_present": ext_item["obs_present"],
            "n_obs_words": len(ow),
            "n_qry_words": len(qw),
            "obs_spans": o_sp,
            "qry_spans": q_sp,
            "obs_word_strs": ow,
            "qry_word_strs": qw,
            "eq_mat": eq,
        }

    # Phase B: Pilot dual-pass + Main Extraction
    torch.cuda.reset_peak_memory_stats(0)
    t_gpu0 = time.perf_counter()
    t_cpu0 = time.process_time()
    forwards = 0

    extracted_cache = [None] * n_total
    pilot_p1 = []
    for i in range(n_pilot):
        res1, _ = extract_prompt_tokens(model, tokenizer, unique_items[i], check_hs=False)
        forwards += 1
        pilot_p1.append(res1)
        extracted_cache[i] = res1

    max_repro_diff = 0.0
    max_hook_diff = 0.0
    for i in range(n_pilot):
        res2, hsd = extract_prompt_tokens(model, tokenizer, unique_items[i], check_hs=True)
        forwards += 1
        for k in ("obs_l14_f32", "obs_l15_f32", "qry_l14_f32", "qry_l15_f32"):
            if pilot_p1[i][k].size > 0:
                max_repro_diff = max(max_repro_diff, float(np.abs(pilot_p1[i][k] - res2[k]).max()))
        max_hook_diff = max(max_hook_diff, hsd)

    assert max_repro_diff <= PILOT_REPRO_TOL, f"Pilot repro {max_repro_diff} > {PILOT_REPRO_TOL}"
    assert max_hook_diff <= HOOK_PARITY_TOL, f"Pilot hook {max_hook_diff} > {HOOK_PARITY_TOL}"
    pilot_wall_s = round(time.perf_counter() - t_gpu0, 3)

    for i in range(n_pilot, n_total):
        res, _ = extract_prompt_tokens(model, tokenizer, unique_items[i], check_hs=False)
        forwards += 1
        extracted_cache[i] = res
        if (i + 1) % 200 == 0:
            s_now = sample_resources(require_gpu=True)
            b_inc = round(max(0.0, s_now["rss_mib"] - phase_b_base_rss), 2)
            max_phase_b_inc_rss = max(max_phase_b_inc_rss, b_inc)
            min_host_avail = min(min_host_avail, s_now["host_avail_mib"])
            if b_inc > PHASE_B_INC_CAP_MIB or s_now["host_avail_mib"] < MIN_ONGOING_HOST_MIB:
                pause_and_abort(f"Phase B resource breach during extract at {i+1}: inc={b_inc}, host={s_now['host_avail_mib']}", s_now)

    gpu_wall_s = round(time.perf_counter() - t_gpu0, 3)
    gpu_cpu_s = round(time.process_time() - t_cpu0, 3)
    end_snap = sample_resources(require_gpu=True)
    max_phase_b_inc_rss = max(max_phase_b_inc_rss, round(max(0.0, end_snap["rss_mib"] - phase_b_base_rss), 2))
    min_host_avail = min(min_host_avail, end_snap["host_avail_mib"])

    # Unload GPU model cleanly BEFORE writing sharded caches
    del model
    torch.cuda.empty_cache()

    # Write disk-sharded float16 token feature shards (SHARD_SIZE=64 prompts/shard) + public metadata index
    shard_records = []
    public_index = []
    total_shard_bytes = 0
    for sh_id, start_i in enumerate(range(0, n_total, SHARD_SIZE)):
        end_i = min(n_total, start_i + SHARD_SIZE)
        arr_dict = {}
        for local_i, g_i in enumerate(range(start_i, end_i)):
            ex = extracted_cache[g_i]
            rec = unique_items[g_i]
            meta = _build_public_spans_meta(ex, rec)
            meta["shard_id"] = sh_id
            meta["local_idx"] = local_i
            meta["eq_mat"] = meta["eq_mat"].tolist()
            public_index.append(meta)

            arr_dict[f"o14_{local_i}"] = ex["obs_l14_f32"].astype(np.float16)
            arr_dict[f"o15_{local_i}"] = ex["obs_l15_f32"].astype(np.float16)
            arr_dict[f"q14_{local_i}"] = ex["qry_l14_f32"].astype(np.float16)
            arr_dict[f"q15_{local_i}"] = ex["qry_l15_f32"].astype(np.float16)

        sp = SHARD_DIR / f"shard_{sh_id:03d}.npz"
        np.savez(sp, **arr_dict)
        sz = sp.stat().st_size
        total_shard_bytes += sz
        shard_records.append({"shard_id": sh_id, "start": start_i, "end": end_i, "path": str(sp), "bytes": sz, "sha256": sha256_file(sp)})

    idx_p = SHARD_DIR / "public_token_index.json"
    idx_p.write_text(json.dumps({"shards": shard_records, "items": public_index}, indent=2), encoding="utf-8")

    receipt = {
        "schema": "kammi.fpi00.v04.exp02_extract_receipt.v1",
        "campaign": "fpi-00-frozen-plastic-interface-v04",
        "timestamp_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
        "total_unique_prompts": n_total,
        "total_gpu_forward_calls": forwards,
        "forward_cap": FORWARD_CAP,
        "pilot_n": n_pilot,
        "pilot_max_repro_diff": max_repro_diff,
        "pilot_max_hook_hs_diff": max_hook_diff,
        "pilot_wall_seconds": pilot_wall_s,
        "load_seconds": load_s,
        "gpu_wall_seconds": gpu_wall_s,
        "gpu_cpu_seconds": gpu_cpu_s,
        "within_300s_review": gpu_wall_s <= 300.0,
        "phase_a_load_inc_peak_rss_mib": phase_a_inc,
        "phase_a_load_cap_mib": PHASE_A_LOAD_INC_CAP_MIB,
        "phase_b_post_load_baseline_rss_mib": phase_b_base_rss,
        "phase_b_max_inc_rss_mib": max_phase_b_inc_rss,
        "phase_b_cap_mib": PHASE_B_INC_CAP_MIB,
        "min_host_avail_mib": min_host_avail,
        "pre_load_snap": pre_snap,
        "post_load_snap": post_load_snap,
        "end_snap": end_snap,
        "shard_count": len(shard_records),
        "total_shard_bytes": total_shard_bytes,
        "public_index_path": str(idx_p),
        "public_index_sha256": sha256_file(idx_p),
    }
    (V04_ROOT / "EXP02-EXTRACT-RECEIPT.json").write_text(json.dumps(receipt, indent=2), encoding="utf-8")

    append_resource_ledger({
        "phase": "EXP02_PHASE_A_LOAD_AND_PHASE_B_TOKEN_EXTRACTION",
        "timestamp_utc": receipt["timestamp_utc"],
        "pre_load_host_avail_mib": pre_snap["host_avail_mib"],
        "phase_a_load_inc_peak_rss_mib": phase_a_inc,
        "phase_b_max_inc_rss_mib": max_phase_b_inc_rss,
        "min_host_avail_mib": min_host_avail,
        "gpu_forwards": forwards,
        "gpu_wall_seconds": gpu_wall_s,
        "gpu_max_reserved_mib": end_snap["gpu"]["max_reserved_mib"],
        "gpu_free_gib_end": end_snap["gpu"]["free_gib"],
        "total_shard_bytes": total_shard_bytes,
    })

    print(
        f"V04_EXP02 PASS | forwards={forwards}/2400 | repro={max_repro_diff:.1e} | hook={max_hook_diff:.1e} "
        f"| load_inc={phase_a_inc:.1f} MiB | ext_inc={max_phase_b_inc_rss:.1f} MiB | wall={gpu_wall_s}s "
        f"| shards={len(shard_records)} ({total_shard_bytes/(1024**2):.1f} MiB)"
    )


if __name__ == "__main__":
    main()
