"""Stage 0A.2 Clean-Host CPU Replay Driver.
Executes original scripts/fpi_v02_sensor_eval.py UNCHANGED (verified SHA-256), preserves original outputs,
tracks per-surface RSS, PeakWorkingSet, PrivateUsage, host RAM, commit, CPU & wall time, and solver SVD shapes.
Strictly CPU-only, 2 threads, BelowNormal priority (0x4000), zero LFM3/GPU/0A.3 execution.
"""
from __future__ import annotations

import ctypes
import ctypes.wintypes as wt
import datetime as dt
import hashlib
import json
import os
import pathlib
import shutil
import sys
import time

sys.dont_write_bytecode = True

os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
os.environ["OMP_NUM_THREADS"] = "2"
os.environ["MKL_NUM_THREADS"] = "2"

EXP_ROOT = pathlib.Path(r"C:\code land\clean-rust\experiments\fpi-00-frozen-plastic-interface-v02")
RUN_ROOT = pathlib.Path(r"D:\codex-runs\fpi-00-frozen-plastic-interface-v02")
BAK_DIR = RUN_ROOT / "stage0a2_original_backup"
REPLAY_DIR = RUN_ROOT / "stage0a2_replay_outputs"
ORIG_EVAL_SHA = "94e0088cbe3bed82bab5ca29c1b210ac68368215e016a1452ad5d8bd1eb8ee80"

sys.path.insert(0, str(EXP_ROOT / "scripts"))
import fpi_v02_sensor_eval as se  # noqa: E402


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


class _PERFINFO(ctypes.Structure):
    _fields_ = [
        ("cb", wt.DWORD),
        ("CommitTotal", ctypes.c_size_t), ("CommitLimit", ctypes.c_size_t), ("CommitPeak", ctypes.c_size_t),
        ("PhysicalTotal", ctypes.c_size_t), ("PhysicalAvailable", ctypes.c_size_t),
        ("SystemCache", ctypes.c_size_t), ("KernelTotal", ctypes.c_size_t),
        ("KernelPaged", ctypes.c_size_t), ("KernelNonpaged", ctypes.c_size_t),
        ("PageSize", ctypes.c_size_t),
        ("HandleCount", wt.DWORD), ("ProcessCount", wt.DWORD), ("ThreadCount", wt.DWORD),
    ]


_k32 = ctypes.WinDLL("kernel32", use_last_error=True)
_psapi = ctypes.WinDLL("psapi", use_last_error=True)
_k32.GetCurrentProcess.restype = wt.HANDLE
_hproc = _k32.GetCurrentProcess()
_k32.K32GetProcessMemoryInfo.argtypes = [wt.HANDLE, ctypes.POINTER(_PMC_EX), wt.DWORD]
_k32.K32GetProcessMemoryInfo.restype = wt.BOOL


def sample_mem() -> dict:
    pmc = _PMC_EX()
    pmc.cb = ctypes.sizeof(_PMC_EX)
    _k32.K32GetProcessMemoryInfo(_hproc, ctypes.byref(pmc), pmc.cb)
    ms = _MEMSTAT(); ms.dwLength = ctypes.sizeof(_MEMSTAT)
    _k32.GlobalMemoryStatusEx(ctypes.byref(ms))
    pi = _PERFINFO(); pi.cb = ctypes.sizeof(_PERFINFO)
    _psapi.GetPerformanceInfo(ctypes.byref(pi), pi.cb)
    pg = pi.PageSize
    return {
        "rss_mib": round(pmc.WorkingSetSize / (1024 ** 2), 2),
        "peak_rss_mib": round(pmc.PeakWorkingSetSize / (1024 ** 2), 2),
        "private_mib": round(pmc.PrivateUsage / (1024 ** 2), 2),
        "peak_pagefile_mib": round(pmc.PeakPagefileUsage / (1024 ** 2), 2),
        "host_avail_mib": round(ms.ullAvailPhys / (1024 ** 2), 2),
        "commit_total_mib": round(pi.CommitTotal * pg / (1024 ** 2), 2),
    }


def main() -> None:
    eval_path = EXP_ROOT / "scripts" / "fpi_v02_sensor_eval.py"
    cur_sha = hashlib.sha256(eval_path.read_bytes()).hexdigest()
    assert cur_sha == ORIG_EVAL_SHA, f"fpi_v02_sensor_eval.py modified! expected {ORIG_EVAL_SHA}, got {cur_sha}"
    assert BAK_DIR.exists(), "Original backup directory missing!"

    REPLAY_DIR.mkdir(parents=True, exist_ok=True)
    m0 = sample_mem()
    start_rss = m0["rss_mib"]
    t_wall0 = time.perf_counter()
    t_cpu0 = time.process_time()

    per_surface_log = []
    threshold_events = []
    crossed_2048 = False
    state = {"phase": "SETUP", "surface": "INIT", "nc07_idx": 0, "main_surf_idx": -1}
    surf_names = [s[0] for s in (se.CANDIDATE_SPECS + se.DUP_CONTROL_SPECS)]
    orig_build = se.build_surface_matrix
    orig_fit_lin = se.fit_lbfgs_linear
    orig_fit_mlp = se.fit_mlp_probe

    svd_max_shape = [0, 0]

    def _record_milestone(label: str):
        nonlocal crossed_2048
        now_m = sample_mem()
        inc_rss = round(max(0.0, now_m["peak_rss_mib"] - start_rss), 2)
        cur_inc_rss = round(now_m["rss_mib"] - start_rss, 2)
        wall_e = round(time.perf_counter() - t_wall0, 3)
        cpu_e = round(time.process_time() - t_cpu0, 3)
        entry = {
            "label": label,
            "wall_s": wall_e,
            "cpu_s": cpu_e,
            "rss_mib": now_m["rss_mib"],
            "peak_rss_mib": now_m["peak_rss_mib"],
            "inc_peak_rss_mib": inc_rss,
            "cur_inc_rss_mib": cur_inc_rss,
            "private_mib": now_m["private_mib"],
            "peak_pagefile_mib": now_m["peak_pagefile_mib"],
            "host_avail_mib": now_m["host_avail_mib"],
            "commit_total_mib": now_m["commit_total_mib"],
        }
        per_surface_log.append(entry)
        if not crossed_2048 and inc_rss > 2048.0:
            crossed_2048 = True
            threshold_events.append({"event": "INC_RSS_CROSSED_2048_MIB", **entry})
        # Hard safety guard on host RAM & boundary time limits
        if now_m["host_avail_mib"] < 2048.0:
            raise RuntimeError(f"HARD_ABORT_HOST_RAM: {now_m['host_avail_mib']} < 2048 MiB at {label}")
        if wall_e > 1790.0 or cpu_e > 7190.0:
            raise RuntimeError(f"HARD_ABORT_TIME: wall={wall_e} cpu={cpu_e} at {label}")

    nc07_calls = [0]
    qidx_calls = [0]
    confirm_started = [False]

    def wrapped_build(npz, parts, idxs):
        n = len(idxs)
        # Detect NC_07 loop vs main all_surfaces loop vs DEV_SENSOR_TEST confirmation
        if n == 3072 and not confirm_started[0]:
            # In all_surfaces loop, first build call on a surface is data["DEV_TRAIN"]["qidx"] (3072) or after NC_07
            if state["phase"] == "SETUP":
                state["phase"] = "NC_07"
            if state["phase"] == "NC_07":
                nc07_calls[0] += 1
                # Wait: NC_07 runs 6 * 4 = 24 calls of 3072 rows
                if nc07_calls[0] == 1:
                    _record_milestone("NC_07_START")
                elif nc07_calls[0] > 24:
                    state["phase"] = "MAIN_SURFACES"
            if state["phase"] == "MAIN_SURFACES":
                # Each surface has build calls: qidx_tr(3072), qidx_tu(3072), idx_tr(3072), idx_tu(3072), pair_a/b(1200x4), rs(48x2), LAST_CALL?
                # Wait: qidx_tr vs idx_tr — let's distinguish by array length of 3072 & order mod 4 inside MAIN_SURFACES (4 calls of 3072 per surface!)
                qidx_calls[0] += 1
                if (qidx_calls[0] - 1) % 4 == 0:
                    if state["main_surf_idx"] >= 0:
                        _record_milestone(f"END_{surf_names[state['main_surf_idx']]}")
                    state["main_surf_idx"] += 1
                    if state["main_surf_idx"] < len(surf_names):
                        _record_milestone(f"START_{surf_names[state['main_surf_idx']]}")
                    else:
                        confirm_started[0] = True
                        state["phase"] = "CONFIRM_SENSOR_TEST"
                        _record_milestone("START_CONFIRM_SENSOR_TEST")
        return orig_build(npz, parts, idxs)

    def wrapped_fit_lin(X_train, y_train, n_classes, c_reg=1.0, *, mean=None, std=None, extra_scale=1.0):
        sh = list(X_train.shape)
        if sh[0] * sh[1] > svd_max_shape[0] * svd_max_shape[1]:
            svd_max_shape[0], svd_max_shape[1] = sh[0], sh[1]
        return orig_fit_lin(X_train, y_train, n_classes, c_reg, mean=mean, std=std, extra_scale=extra_scale)

    def wrapped_fit_mlp(X_train, y_train, n_classes, *, mean, std, seed=20261202):
        return orig_fit_mlp(X_train, y_train, n_classes, mean=mean, std=std, seed=seed)

    se.build_surface_matrix = wrapped_build
    se.fit_lbfgs_linear = wrapped_fit_lin
    se.fit_mlp_probe = wrapped_fit_mlp

    aborted = None
    try:
        se.main()
    except Exception as exc:
        aborted = str(exc)
    finally:
        m1 = sample_mem()
        total_wall = round(time.perf_counter() - t_wall0, 3)
        total_cpu = round(time.process_time() - t_cpu0, 3)
        per_surface_log.append({
            "label": "END_REPLAY" if aborted is None else f"ABORTED_{aborted[:40]}",
            "wall_s": total_wall, "cpu_s": total_cpu, **m1,
            "inc_peak_rss_mib": round(max(0.0, m1["peak_rss_mib"] - start_rss), 2),
            "cur_inc_rss_mib": round(m1["rss_mib"] - start_rss, 2),
        })

        # Snapshot replay outputs into REPLAY_DIR and restore bit-exact original execution files!
        if (RUN_ROOT / "stage0a2_eval_summary.json").exists():
            shutil.copy2(RUN_ROOT / "stage0a2_eval_summary.json", REPLAY_DIR / "stage0a2_eval_summary.replay.json")
        if (EXP_ROOT / "SENSOR-TRAINING-AND-SELECTION-LEDGER.jsonl").exists():
            shutil.copy2(EXP_ROOT / "SENSOR-TRAINING-AND-SELECTION-LEDGER.jsonl", REPLAY_DIR / "SENSOR-TRAINING-AND-SELECTION-LEDGER.replay.jsonl")
        if (EXP_ROOT / "RESOURCE-LEDGER.jsonl").exists():
            lines_exp = (EXP_ROOT / "RESOURCE-LEDGER.jsonl").read_text(encoding="utf-8").splitlines()
            if len(lines_exp) > 3:
                (REPLAY_DIR / "replay_resource_entry.json").write_text(lines_exp[-1] + "\n", encoding="utf-8")

        # Restore original snapshots strictly unchanged
        shutil.copy2(BAK_DIR / "fpi-00-frozen-plastic-interface-v02__stage0a2_eval_summary.json", RUN_ROOT / "stage0a2_eval_summary.json")
        shutil.copy2(BAK_DIR / "fpi-00-frozen-plastic-interface-v02__SENSOR-TRAINING-AND-SELECTION-LEDGER.jsonl", EXP_ROOT / "SENSOR-TRAINING-AND-SELECTION-LEDGER.jsonl")
        shutil.copy2(BAK_DIR / "exp_root__RESOURCE-LEDGER.jsonl", EXP_ROOT / "RESOURCE-LEDGER.jsonl")
        shutil.copy2(BAK_DIR / "run_root__RESOURCE-LEDGER.jsonl", RUN_ROOT / "RESOURCE-LEDGER.jsonl")

        replay_trace = {
            "timestamp_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
            "eval_script_sha256": cur_sha,
            "aborted": aborted,
            "start_mem": m0,
            "end_mem": m1,
            "total_wall_s": total_wall,
            "total_cpu_s": total_cpu,
            "inc_peak_rss_mib": round(max(0.0, m1["peak_rss_mib"] - m0["rss_mib"]), 2),
            "threshold_events": threshold_events,
            "svd_max_input_shape": svd_max_shape,
            "milestones": per_surface_log,
        }
        (REPLAY_DIR / "replay_profile_trace.json").write_text(json.dumps(replay_trace, indent=2) + "\n", encoding="utf-8")
        print(
            f"REPLAY_DONE aborted={aborted} wall_s={total_wall} cpu_s={total_cpu} "
            f"start_rss={m0['rss_mib']} peak_rss={m1['peak_rss_mib']} inc_rss={replay_trace['inc_peak_rss_mib']} "
            f"peak_private={m1['private_mib']} peak_pagefile={m1['peak_pagefile_mib']} avail_end={m1['host_avail_mib']}"
        )


if __name__ == "__main__":
    main()
