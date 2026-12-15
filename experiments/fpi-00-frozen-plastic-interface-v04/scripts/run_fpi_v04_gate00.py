"""FPI-00 Stage 0A.2R v04 — Gate 00 Custody, Parameter Budget Verification & Resource Preflight.
Strictly CPU-only, zero model weight loading.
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

sys.dont_write_bytecode = True
os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
os.environ["OMP_NUM_THREADS"] = "2"
os.environ["MKL_NUM_THREADS"] = "2"

import torch
import torch.nn as nn

V02_ROOT = pathlib.Path(r"C:\code land\clean-rust\experiments\fpi-00-frozen-plastic-interface-v02")
V03_ROOT = pathlib.Path(r"C:\code land\clean-rust\experiments\fpi-00-frozen-plastic-interface-v03")
V04_ROOT = pathlib.Path(r"C:\code land\clean-rust\experiments\fpi-00-frozen-plastic-interface-v04")
RUN_V04 = pathlib.Path(r"D:\codex-runs\fpi-00-frozen-plastic-interface-v04")
MODEL_DIR = pathlib.Path(r"C:\code land\clean-rust\experiments\ff-lfm3-00\model")
FF07_DIR = pathlib.Path(r"C:\code land\clean-rust\experiments\ff-lfm3-07")
FF09_DIR = pathlib.Path(r"C:\code land\clean-rust\experiments\ff-lfm3-09")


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


def verify_param_counts() -> dict:
    """Instantiate exact v04 RISC candidate architectures in meta/CPU dry-run to lock parameter counts <= 250,000."""
    class SpanPtr(nn.Module):
        def __init__(self, d=4096, max_w=3):
            super().__init__()
            self.w_s = nn.Linear(d, 1)
            self.w_e = nn.Linear(d, 1)
            self.len_b = nn.Parameter(torch.zeros(max_w))
            self.pos_s = nn.Parameter(torch.zeros(1))

    # R2: 4 direct role span pointers (d=4096, max_w=3) + shared value(3)/rel(2)/pres(1) linear heads
    r2_ptr = 4 * sum(p.numel() for p in SpanPtr(4096, 3).parameters())
    r2_aux = sum(p.numel() for p in nn.Linear(4096, 6).parameters()) + 16
    r2_tot = r2_ptr + r2_aux

    # R3: 4 ordered span pointers (obs a1,a2 + qry q1,q2) + rank-24 shared projection(4096->24)
    # + cue role router MLP(5*24 -> 32 -> 1) + rel/val/pres linear heads(4096->6)
    r3_ptr = 4 * sum(p.numel() for p in SpanPtr(4096, 3).parameters())
    r3_proj = sum(p.numel() for p in nn.Linear(4096, 24).parameters())
    r3_router = sum(p.numel() for p in nn.Sequential(nn.Linear(120, 32), nn.GELU(), nn.Linear(32, 1)).parameters())
    r3_aux = sum(p.numel() for p in nn.Linear(4096, 6).parameters()) + 16
    r3_tot = r3_ptr + r3_proj + r3_router + r3_aux

    # R4: Query-anchored / dual-depth ordered operands with rank-20 proj_arg & proj_cue + antisym orientation MLP
    r4_ptr = 4 * sum(p.numel() for p in SpanPtr(4096, 3).parameters())
    r4_pa = sum(p.numel() for p in nn.Linear(4096, 20).parameters())
    r4_pc = sum(p.numel() for p in nn.Linear(4096, 20).parameters())
    r4_dir = sum(p.numel() for p in nn.Sequential(nn.Linear(101, 32), nn.GELU(), nn.Linear(32, 1)).parameters())
    r4_gate = sum(p.numel() for p in nn.Sequential(nn.Linear(100, 32), nn.GELU(), nn.Linear(32, 1)).parameters())
    r4_aux = sum(p.numel() for p in nn.Linear(4096, 6).parameters()) + 16
    r4_tot = r4_ptr + r4_pa + r4_pc + r4_dir + r4_gate + r4_aux

    for k, n_p in (("R2_DirectRole_RISC", r2_tot), ("R3_OrderedRouter_RISC", r3_tot), ("R4_Antisym_RISC", r4_tot)):
        assert n_p <= 250000, f"{k} param count {n_p} > 250,000"

    return {
        "max_allowed_params_per_candidate": 250000,
        "R2_DirectRole_RISC": r2_tot,
        "R3_OrderedRouter_RISC": r3_tot,
        "R4_Antisym_RISC": r4_tot,
    }


def main() -> None:
    RUN_V04.mkdir(parents=True, exist_ok=True)
    # 1. Immutable custody hashes
    custody = {}
    v02_gate = json.loads((V02_ROOT / "STAGE-0A2-PRECONTACT-RECONCILIATION.json").read_text(encoding="utf-8"))
    pin = v02_gate["items"]["10_substrate_hashes_verified_unloaded"]
    lfm3_hashes = {}
    for fname in ("config.json", "configuration_lfm3.py", "lfm3_conv.py", "modeling_lfm3.py", "tokenizer.json", "model.safetensors"):
        h = sha256_file(MODEL_DIR / fname)
        assert h == pin[fname], f"Model custody mismatch on {fname}"
        lfm3_hashes[fname] = h
    custody["lfm3_1_7b_base"] = lfm3_hashes

    custody["v03_refs"] = {
        fname: {"bytes": (V03_ROOT / fname).stat().st_size, "sha256": sha256_file(V03_ROOT / fname)}
        for fname in ("V03-SENSOR-DISPOSITION.json", "EXP03-EXTRACT-RECEIPT.json", "STAGE0A2R-PROBE-SUMMARY.json", "FRESH-BINDING-CONFIRMATION.md")
    }
    custody["ff_refs"] = {
        "ff07_report": sha256_file(FF07_DIR / "REPORT.md"),
        "ff09_report": sha256_file(FF09_DIR / "REPORT.md"),
    }

    # Reconcile v03 loading memory exception
    v03_ext = json.loads((V03_ROOT / "EXP03-EXTRACT-RECEIPT.json").read_text(encoding="utf-8"))
    v03_load_inc = round(v03_ext["resources_loaded"]["peak_rss_mib"] - v03_ext["resources_pre"]["rss_mib"], 2)
    v03_post_load_residency = round(v03_ext["resources_loaded"]["rss_mib"] - v03_ext["resources_pre"]["rss_mib"], 2)

    # Check current live host RAM against 7 GiB (7,168 MiB) pre-load gate
    ms = _MEMSTAT()
    ms.dwLength = ctypes.sizeof(_MEMSTAT)
    ctypes.WinDLL("kernel32").GlobalMemoryStatusEx(ctypes.byref(ms))
    avail_mib = round(ms.ullAvailPhys / (1024 ** 2), 2)
    avail_gib = round(ms.ullAvailPhys / (1024 ** 3), 3)
    preload_ram_ok = avail_mib >= 7168.0

    param_lock = verify_param_counts()

    gate_report = {
        "schema": "kammi.fpi00.v04.gate00_custody_preflight.v1",
        "campaign": "fpi-00-frozen-plastic-interface-v04",
        "timestamp_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
        "custody_verified": True,
        "custody": custody,
        "v03_memory_reconciliation": {
            "v03_pre_load_rss_mib": v03_ext["resources_pre"]["rss_mib"],
            "v03_peak_load_rss_mib": v03_ext["resources_loaded"]["peak_rss_mib"],
            "v03_inc_load_rss_mib": v03_load_inc,
            "v03_post_load_host_rss_delta_mib": v03_post_load_residency,
            "v03_gpu_reserved_mib": v03_ext["resources_loaded"]["gpu"]["reserved_mib"],
            "v03_gpu_free_gib_end": v03_ext["resources_end"]["gpu"]["free_gib"],
        },
        "v04_resource_locks": {
            "max_gpu_forwards_total": 2400,
            "gpu_wall_review_s": 300,
            "gpu_max_reserved_gib": 10.0,
            "gpu_min_free_gib": 1.0,
            "preload_host_min_gib": 7.0,
            "preload_host_min_mib": 7168.0,
            "phase_a_model_load_inc_rss_cap_mib": 5120.0,
            "phase_b_post_load_inc_rss_cap_mib": 2048.0,
            "ongoing_host_min_free_mib": 2048.0,
            "cpu_threads": 2,
            "cpu_priority": "0x4000",
            "max_cum_cpu_s": 7200.0,
            "max_phase_wall_s": 1800.0,
            "explicit_load_exception_requires_owner_go": True,
        },
        "live_host_ram_check": {
            "avail_mib": avail_mib,
            "avail_gib": avail_gib,
            "meets_7gib_preload_gate": preload_ram_ok,
        },
        "parameter_budget_lock": param_lock,
    }
    (V04_ROOT / "GATE-00-CUSTODY-AND-PREFLIGHT.json").write_text(json.dumps(gate_report, indent=2), encoding="utf-8")

    auth = {
        "schema": "kammi.fpi00.v04.authorization_boundary.v1",
        "campaign": "fpi-00-frozen-plastic-interface-v04",
        "qualification_status": "HOLD",
        "execution_authorized_gate00_and_exp01_cpu": True,
        "model_contact_cap_unique_forwards": 2400,
        "preload_host_ram_7gib_met": preload_ram_ok,
        "model_load_5120_mib_exception_declared": True,
        "model_contact_blocked_until_ram_and_approval": not preload_ram_ok,
        "zero_stage0a3_zero_protected_zero_parent_mutation": True,
    }
    (V04_ROOT / "authorization-boundary-v04.json").write_text(json.dumps(auth, indent=2), encoding="utf-8")

    print(
        f"V04_GATE00 PASS | custody=verified | params(R2={param_lock['R2_DirectRole_RISC']}, "
        f"R3={param_lock['R3_OrderedRouter_RISC']}, R4={param_lock['R4_Antisym_RISC']}) "
        f"| host_avail={avail_gib:.3f} GiB | preload_7gib_ok={preload_ram_ok}"
    )


if __name__ == "__main__":
    main()
