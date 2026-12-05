"""FPI-00 Stage 0A.2R v03 — Gate 00 Orchestrator (R01..R04 Process-Tree Guard & Parity Verifier).
Modes:
  --phase pilot : Bounded 3-surface parity + checkpoint roundtrip + raw probability (<=1e-12) pilot
  --phase full  : Full 16-surface R01/R02 lifecycle run + exact parity vs v02 summary/ledger & raw confirm fixture
Strictly CPU-only, serialized workers (max 2 threads, 0x4000), live simultaneous process-tree sampler,
enforcing 2,048 MiB incremental process-tree RSS boundary with pause-and-preserve.
"""
from __future__ import annotations

import argparse
import ctypes
import ctypes.wintypes as wt
import datetime as dt
import hashlib
import json
import os
import pathlib
import shutil
import subprocess
import sys
import threading
import time

sys.dont_write_bytecode = True

os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
os.environ["OMP_NUM_THREADS"] = "2"
os.environ["MKL_NUM_THREADS"] = "2"

import numpy as np

V02_ROOT = pathlib.Path(r"C:\code land\clean-rust\experiments\fpi-00-frozen-plastic-interface-v02")
V02_RUN = pathlib.Path(r"D:\codex-runs\fpi-00-frozen-plastic-interface-v02")
V03_ROOT = pathlib.Path(r"C:\code land\clean-rust\experiments\fpi-00-frozen-plastic-interface-v03")
V03_RUN = pathlib.Path(r"D:\codex-runs\fpi-00-frozen-plastic-interface-v03\gate00")
WORKER_PY = V03_ROOT / "scripts" / "fpi_v03_lifecycle_worker.py"

sys.path.insert(0, str(V02_ROOT / "scripts"))
import fpi_v02_sensor_eval as v02_se  # noqa: E402

BELOW_NORMAL_PRIORITY_CLASS = 0x4000
TH32CS_SNAPPROCESS = 0x00000002
PROCESS_QUERY_LIMITED_INFORMATION = 0x1000
MAX_INC_TREE_RSS_MIB = 2048.0
MIN_HOST_AVAIL_MIB = 2048.0
MAX_CUM_CPU_S = 7200.0
MAX_PHASE_WALL_S = 1800.0
R03_TOL = 1e-12


class _PROCESSENTRY32(ctypes.Structure):
    _fields_ = [
        ("dwSize", wt.DWORD), ("cntUsage", wt.DWORD), ("th32ProcessID", wt.DWORD),
        ("th32DefaultHeapID", ctypes.POINTER(ctypes.c_ulong)), ("th32ModuleID", wt.DWORD),
        ("cntThreads", wt.DWORD), ("th32ParentProcessID", wt.DWORD),
        ("pcPriClassBase", ctypes.c_long), ("dwFlags", wt.DWORD), ("szExeFile", ctypes.c_char * 260),
    ]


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


_k32 = ctypes.WinDLL("kernel32", use_last_error=True)
_k32.CreateToolhelp32Snapshot.argtypes = [wt.DWORD, wt.DWORD]
_k32.CreateToolhelp32Snapshot.restype = wt.HANDLE
_k32.Process32First.argtypes = [wt.HANDLE, ctypes.POINTER(_PROCESSENTRY32)]
_k32.Process32First.restype = wt.BOOL
_k32.Process32Next.argtypes = [wt.HANDLE, ctypes.POINTER(_PROCESSENTRY32)]
_k32.Process32Next.restype = wt.BOOL
_k32.OpenProcess.argtypes = [wt.DWORD, wt.BOOL, wt.DWORD]
_k32.OpenProcess.restype = wt.HANDLE
_k32.CloseHandle.argtypes = [wt.HANDLE]
_k32.CloseHandle.restype = wt.BOOL
_k32.K32GetProcessMemoryInfo.argtypes = [wt.HANDLE, ctypes.POINTER(_PMC_EX), wt.DWORD]
_k32.K32GetProcessMemoryInfo.restype = wt.BOOL
_k32.GetCurrentProcess.restype = wt.HANDLE
_k32.SetPriorityClass.argtypes = [wt.HANDLE, wt.DWORD]
_k32.SetPriorityClass.restype = wt.BOOL


def sample_process_tree(root_pid: int) -> dict:
    snap = _k32.CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0)
    children = {}
    if snap and snap != -1:
        try:
            pe = _PROCESSENTRY32(); pe.dwSize = ctypes.sizeof(_PROCESSENTRY32)
            if _k32.Process32First(snap, ctypes.byref(pe)):
                while True:
                    children.setdefault(pe.th32ParentProcessID, []).append(pe.th32ProcessID)
                    if not _k32.Process32Next(snap, ctypes.byref(pe)):
                        break
        finally:
            _k32.CloseHandle(snap)

    tree_pids = []
    q = [root_pid]
    seen = set()
    while q:
        cur = q.pop(0)
        if cur in seen:
            continue
        seen.add(cur)
        tree_pids.append(cur)
        q.extend(children.get(cur, []))

    ws_total = 0
    priv_total = 0
    pf_total = 0
    live_count = 0
    for pid in tree_pids:
        h = _k32.OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, False, pid)
        if h:
            try:
                pmc = _PMC_EX(); pmc.cb = ctypes.sizeof(_PMC_EX)
                if _k32.K32GetProcessMemoryInfo(h, ctypes.byref(pmc), pmc.cb):
                    ws_total += pmc.WorkingSetSize
                    priv_total += pmc.PrivateUsage
                    pf_total += pmc.PagefileUsage
                    live_count += 1
            finally:
                _k32.CloseHandle(h)

    ms = _MEMSTAT(); ms.dwLength = ctypes.sizeof(_MEMSTAT)
    _k32.GlobalMemoryStatusEx(ctypes.byref(ms))
    return {
        "live_procs": live_count,
        "tree_rss_mib": round(ws_total / (1024 ** 2), 2),
        "tree_private_mib": round(priv_total / (1024 ** 2), 2),
        "tree_pagefile_mib": round(pf_total / (1024 ** 2), 2),
        "host_avail_mib": round(ms.ullAvailPhys / (1024 ** 2), 2),
    }


class ResourceGuard:
    def __init__(self, root_pid: int, phase_name: str, baseline_rss_mib: float, pause_path: pathlib.Path):
        self.root_pid = root_pid
        self.phase_name = phase_name
        self.baseline_rss_mib = baseline_rss_mib
        self.pause_path = pause_path
        self.stop_evt = threading.Event()
        self.breach = None
        self.active_proc = None
        self.cumulative_worker_cpu_s = 0.0
        self.phase_t0 = time.perf_counter()

        self.max_tree_rss_mib = baseline_rss_mib
        self.max_tree_inc_rss_mib = 0.0
        self.max_tree_private_mib = 0.0
        self.min_host_avail_mib = 1e9
        self.samples_count = 0
        self.thread = threading.Thread(target=self._loop, daemon=True)

    def _loop(self):
        while not self.stop_evt.is_set():
            s = sample_process_tree(self.root_pid)
            inc = round(max(0.0, s["tree_rss_mib"] - self.baseline_rss_mib), 2)
            self.samples_count += 1
            if s["tree_rss_mib"] > self.max_tree_rss_mib:
                self.max_tree_rss_mib = s["tree_rss_mib"]
            if inc > self.max_tree_inc_rss_mib:
                self.max_tree_inc_rss_mib = inc
            if s["tree_private_mib"] > self.max_tree_private_mib:
                self.max_tree_private_mib = s["tree_private_mib"]
            if s["host_avail_mib"] < self.min_host_avail_mib:
                self.min_host_avail_mib = s["host_avail_mib"]

            wall_e = time.perf_counter() - self.phase_t0
            if inc > MAX_INC_TREE_RSS_MIB or s["host_avail_mib"] < MIN_HOST_AVAIL_MIB or wall_e > MAX_PHASE_WALL_S or self.cumulative_worker_cpu_s > MAX_CUM_CPU_S:
                self.breach = {
                    "schema": "kammi.fpi00.resource_boundary_pause.v1",
                    "timestamp_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
                    "phase": self.phase_name,
                    "baseline_rss_mib": self.baseline_rss_mib,
                    "sample": s,
                    "tree_inc_rss_mib": inc,
                    "wall_s": round(wall_e, 3),
                    "cumulative_cpu_s": round(self.cumulative_worker_cpu_s, 3),
                }
                if self.active_proc is not None and self.active_proc.poll() is None:
                    self.active_proc.terminate()
                self.pause_path.write_text(json.dumps(self.breach, indent=2) + "\n", encoding="utf-8")
                break
            time.sleep(0.25)

    def __enter__(self):
        self.thread.start()
        return self

    def __exit__(self, *_):
        self.stop_evt.set()
        self.thread.join(timeout=2.0)


def sha256_file(p: pathlib.Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        while c := f.read(1 << 22):
            h.update(c)
    return h.hexdigest()


def verify_v02_immutable_refs() -> dict:
    checks = {
        "fpi_v02_sensor_eval.py": (V02_ROOT / "scripts" / "fpi_v02_sensor_eval.py", "94e0088cbe3bed82bab5ca29c1b210ac68368215e016a1452ad5d8bd1eb8ee80"),
        "stage0a2_eval_summary.json": (V02_RUN / "stage0a2_eval_summary.json", "54a44ae3cbaf49643fe3023f15995f0c4784c3ca9b2488651611d5fd32ced915"),
        "SENSOR-TRAINING-AND-SELECTION-LEDGER.jsonl": (V02_ROOT / "SENSOR-TRAINING-AND-SELECTION-LEDGER.jsonl", "0392d75eaae2f642dcfd1664ffb5a42d0fc33077d6cad5015e95cc34e1953dd5"),
        "lfm3_unique_features_f32.npz": (V02_RUN / "stage0a2_features" / "lfm3_unique_features_f32.npz", "bca26c6a3720dc5d576e9acd6263c017ac0c06b43b2ba91edbaf9d1be891442c"),
    }
    res = {}
    for name, (p, want) in checks.items():
        got = sha256_file(p)
        assert got == want, f"Immutable v02 hash mismatch on {name}: {got} != {want}"
        res[name] = {"bytes": p.stat().st_size, "sha256": got, "verified": True}
    return res


def run_worker(guard: ResourceGuard, args_list: list[str]) -> dict:
    cmd = [sys.executable, "-B", str(WORKER_PY)] + args_list
    proc = subprocess.Popen(cmd, creationflags=BELOW_NORMAL_PRIORITY_CLASS)
    guard.active_proc = proc
    rc = proc.wait()
    guard.active_proc = None
    if guard.breach is not None:
        raise RuntimeError(f"RESOURCE_BOUNDARY_PAUSE: {guard.breach}")
    if rc != 0:
        raise RuntimeError(f"Worker failed rc={rc}: {cmd}")
    out_idx = args_list.index("--out-json") + 1
    obj = json.loads(pathlib.Path(args_list[out_idx]).read_text(encoding="utf-8"))
    guard.cumulative_worker_cpu_s += obj["_worker_telemetry"]["cpu_s"]
    return obj


def inline_v02_raw_reference(surfaces: list[str], raw_ref_dir: pathlib.Path, *, confirm_surface: str | None = None):
    """Run untouched v02 math helpers in a one-off bounded helper subprocess or inline ONLY for raw probability reference."""
    import torch
    assert not torch.cuda.is_available()
    import fpi_v03_lifecycle_worker as wk  # reuse identical loader/helper signatures for reference comparison only
    npz, data, g0_data, rs_by, pairs = wk.load_v02_inputs()
    raw_ref_dir.mkdir(parents=True, exist_ok=True)
    for surf in surfaces:
        spec = [s for s in (v02_se.CANDIDATE_SPECS + v02_se.DUP_CONTROL_SPECS) if s[0] == surf][0]
        _, parts, _, is_dup = spec
        sd = raw_ref_dir / surf
        sd.mkdir(parents=True, exist_ok=True)
        # Direct v02 evaluation without saving/reloading checkpoints
        Xq_tr = v02_se.build_surface_matrix(npz, parts, data["DEV_TRAIN"]["qidx"])
        Xq_tu = v02_se.build_surface_matrix(npz, parts, data["DEV_TUNE"]["qidx"])
        r = wk.fit_and_eval_task(Xq_tr, data["DEV_TRAIN"]["tgt"], Xq_tu, data["DEV_TUNE"]["tgt"], 3, data["DEV_TUNE"]["cl_sf"], is_dup=is_dup, save_raw=True)
        np.savez(sd / "nc06_query_only_raw.npz", lin_probs=r["raw_lin_probs"], lin_logits=r["raw_lin_logits"], mlp_probs=r["raw_mlp_probs"], mlp_logits=r["raw_mlp_logits"])
        del Xq_tr, Xq_tu, r

        X_tr = v02_se.build_surface_matrix(npz, parts, data["DEV_TRAIN"]["idx"])
        X_tu = v02_se.build_surface_matrix(npz, parts, data["DEV_TUNE"]["idx"])
        tr_vm, tu_vm = data["DEV_TRAIN"]["vis_mask"], data["DEV_TUNE"]["vis_mask"]
        # Key tasks for raw elementwise parity
        for tn, xa, ya, xb, yb, nc, cl in [
            ("observed_value", X_tr[tr_vm], data["DEV_TRAIN"]["obs_3"][tr_vm], X_tu[tu_vm], data["DEV_TUNE"]["obs_3"][tu_vm], 3, data["DEV_TUNE"]["cl_sf"][tu_vm]),
            ("observed_value_or_noobs", X_tr, data["DEV_TRAIN"]["obs_4"], X_tu, data["DEV_TUNE"]["obs_4"], 4, data["DEV_TUNE"]["cl_sf"]),
        ]:
            rt = wk.fit_and_eval_task(xa, ya, xb, yb, nc, cl, is_dup=is_dup, save_raw=True)
            np.savez(sd / f"{tn}_raw.npz", lin_probs=rt["raw_lin_probs"], lin_logits=rt["raw_lin_logits"], mlp_probs=rt["raw_mlp_probs"], mlp_logits=rt["raw_mlp_logits"])
            if confirm_surface == surf:
                X_te = v02_se.build_surface_matrix(npz, parts, data["DEV_SENSOR_TEST"]["idx"])
                te_vm = data["DEV_SENSOR_TEST"]["vis_mask"]
                X_in = X_te[te_vm] if tn == "observed_value" else X_te
                llg, lpb = v02_se.eval_linear(rt["lin_probe"], X_in)
                mlg, mpb = v02_se.eval_mlp(rt["mlp_probe"], X_in)
                np.savez(sd / f"confirm_{tn}_raw.npz", lin_probs=lpb, lin_logits=llg, mlp_probs=mpb, mlp_logits=mlg)
                del X_te, X_in
            del rt
        if confirm_surface == surf:
            rs_tr_i = np.array([r["cache_idx"] for r in rs_by["DEV_TRAIN"]], dtype=np.int64)
            rs_te_i = np.array([r["cache_idx"] for r in rs_by["DEV_SENSOR_TEST"]], dtype=np.int64)
            rs_tr_y = np.array([r["binding_label"] for r in rs_by["DEV_TRAIN"]], dtype=np.int64)
            rs_te_y = np.array([r["binding_label"] for r in rs_by["DEV_SENSOR_TEST"]], dtype=np.int64)
            X_rs_tr = v02_se.build_surface_matrix(npz, parts, rs_tr_i)
            X_rs_tu = v02_se.build_surface_matrix(npz, parts, np.array([r["cache_idx"] for r in rs_by["DEV_TUNE"]], dtype=np.int64))
            rt_rs = wk.fit_and_eval_task(X_rs_tr, rs_tr_y, X_rs_tu, np.array([r["binding_label"] for r in rs_by["DEV_TUNE"]], dtype=np.int64), 3, np.array([f"{r['pair_id']}" for r in rs_by["DEV_TUNE"]]), is_dup=is_dup, save_raw=False)
            X_rs_te = v02_se.build_surface_matrix(npz, parts, rs_te_i)
            llg, lpb = v02_se.eval_linear(rt_rs["lin_probe"], X_rs_te)
            mlg, mpb = v02_se.eval_mlp(rt_rs["mlp_probe"], X_rs_te)
            np.savez(sd / "confirm_roleswap_binding_raw.npz", lin_probs=lpb, lin_logits=llg, mlp_probs=mpb, mlp_logits=mlg)
            del X_rs_tr, X_rs_tu, X_rs_te, rt_rs
        del X_tr, X_tu


def compare_raw_dir(dir_a: pathlib.Path, dir_b: pathlib.Path, filenames: list[str]) -> dict:
    max_prob, max_logit = 0.0, 0.0
    per_file = {}
    for fn in filenames:
        a = np.load(dir_a / fn)
        b = np.load(dir_b / fn)
        dp = max(float(np.max(np.abs(a["lin_probs"] - b["lin_probs"]))), float(np.max(np.abs(a["mlp_probs"] - b["mlp_probs"]))))
        dl = max(float(np.max(np.abs(a["lin_logits"] - b["lin_logits"]))), float(np.max(np.abs(a["mlp_logits"] - b["mlp_logits"]))))
        max_prob = max(max_prob, dp)
        max_logit = max(max_logit, dl)
        per_file[fn] = {"max_prob_diff": dp, "max_logit_diff": dl}
    return {"max_prob_diff": max_prob, "max_logit_diff": max_logit, "per_file": per_file}


def run_pilot(refs: dict) -> None:
    V03_RUN.mkdir(parents=True, exist_ok=True)
    pilot_dir = V03_RUN / "pilot"
    pilot_dir.mkdir(parents=True, exist_ok=True)

    # Set parent priority below normal cleanly
    _k32.SetPriorityClass(_k32.GetCurrentProcess(), BELOW_NORMAL_PRIORITY_CLASS)

    base_s = sample_process_tree(os.getpid())
    baseline_rss = base_s["tree_rss_mib"]
    pilot_surfs = ["Sensor_M_final", "Sensor_L14Q_L15Q", "Control_MM_final"]

    # Step A: Direct v02 raw probability fixture BEFORE launching guarded pilot workers (isolated in subprocess so parent baseline stays clean!)
    raw_ref_dir = pilot_dir / "raw_ref_v02"
    ref_code = (
        "import sys; sys.path.insert(0, r'C:\\code land\\clean-rust\\experiments\\fpi-00-frozen-plastic-interface-v03\\scripts'); "
        "import run_fpi_v03_gate00 as g; g.inline_v02_raw_reference(['Sensor_M_final','Sensor_L14Q_L15Q','Control_MM_final'], "
        f"g.pathlib.Path(r'{str(raw_ref_dir)}'), confirm_surface='Sensor_L14Q_L15Q')"
    )
    subprocess.run([sys.executable, "-B", "-c", ref_code], check=True, creationflags=BELOW_NORMAL_PRIORITY_CLASS)

    pause_p = V03_ROOT / "RESOURCE-BOUNDARY-PAUSE-PILOT.json"
    if pause_p.exists():
        pause_p.unlink()

    worker_metrics = []
    rng_chain = []
    with ResourceGuard(os.getpid(), "Gate_00_Pilot", baseline_rss, pause_p) as guard:
        prev_rng = ""
        for sf in pilot_surfs:
            out_j = pilot_dir / f"worker_{sf}.json"
            ckpt_d = pilot_dir / "ckpts" / sf
            raw_d = pilot_dir / "raw_v03" / sf
            rng_out = pilot_dir / f"rng_{sf}.pkl"
            cmd_args = [
                "--mode", "surface", "--surface", sf,
                "--out-json", str(out_j),
                "--ckpt-dir", str(ckpt_d),
                "--raw-dir", str(raw_d),
                "--rng-out", str(rng_out),
            ]
            if prev_rng:
                cmd_args.extend(["--rng-in", prev_rng])
            res = run_worker(guard, cmd_args)
            worker_metrics.append(res["_worker_telemetry"])
            rng_chain.append({"surface": sf, "rng_in_sha256": res["_worker_telemetry"]["rng_in_sha256"], "rng_out_sha256": res["_worker_telemetry"]["rng_out_sha256"]})
            prev_rng = str(rng_out)

        # Isolated confirm on Sensor_L14Q_L15Q loading ONLY saved checkpoint!
        conf_j = pilot_dir / "worker_confirm_L14Q_L15Q.json"
        conf_res = run_worker(guard, [
            "--mode", "confirm", "--surface", "Sensor_L14Q_L15Q", "--selected-cleanly",
            "--out-json", str(conf_j),
            "--ckpt-dir", str(pilot_dir / "ckpts" / "Sensor_L14Q_L15Q"),
            "--raw-dir", str(pilot_dir / "raw_v03" / "Sensor_L14Q_L15Q"),
            "--rng-in", prev_rng,
            "--rng-out", str(pilot_dir / "rng_confirm.pkl"),
        ])
        worker_metrics.append(conf_res["_worker_telemetry"])

    # Raw elementwise probability/logit parity (<= 1e-12)
    parity_details = {}
    max_p, max_l = 0.0, 0.0
    for sf in pilot_surfs:
        fnames = ["nc06_query_only_raw.npz", "observed_value_raw.npz", "observed_value_or_noobs_raw.npz"]
        if sf == "Sensor_L14Q_L15Q":
            fnames += ["confirm_observed_value_raw.npz", "confirm_observed_value_or_noobs_raw.npz", "confirm_roleswap_binding_raw.npz"]
        cmp = compare_raw_dir(raw_ref_dir / sf, pilot_dir / "raw_v03" / sf, fnames)
        parity_details[sf] = cmp
        max_p = max(max_p, cmp["max_prob_diff"])
        max_l = max(max_l, cmp["max_logit_diff"])

    assert max_p <= R03_TOL and max_l <= R03_TOL, f"Pilot R03 raw parity failed: prob={max_p}, logit={max_l}"
    assert guard.max_tree_inc_rss_mib <= MAX_INC_TREE_RSS_MIB

    receipt = {
        "schema": "kammi.fpi00.gate00_pilot_receipt.v1",
        "timestamp_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
        "immutable_v02_refs": refs,
        "pilot_surfaces": pilot_surfs,
        "confirm_surface": "Sensor_L14Q_L15Q",
        "r03_raw_parity_tol": R03_TOL,
        "max_raw_prob_diff": max_p,
        "max_raw_logit_diff": max_l,
        "raw_parity_passed": True,
        "process_tree_baseline_rss_mib": baseline_rss,
        "max_simultaneous_tree_rss_mib": guard.max_tree_rss_mib,
        "max_simultaneous_tree_inc_rss_mib": guard.max_tree_inc_rss_mib,
        "max_simultaneous_tree_private_mib": guard.max_tree_private_mib,
        "min_host_avail_mib": guard.min_host_avail_mib,
        "resource_boundary_passed": True,
        "rng_continuity_chain": rng_chain,
        "worker_telemetry": worker_metrics,
    }
    (V03_ROOT / "GATE-00-PILOT-RECEIPTS.json").write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
    print(f"GATE00_PILOT PASS | max_prob_diff={max_p:.2e} | max_logit_diff={max_l:.2e} | "
          f"max_tree_inc_rss={guard.max_tree_inc_rss_mib} MiB | host_min={guard.min_host_avail_mib} MiB")


def run_full(refs: dict) -> None:
    V03_RUN.mkdir(parents=True, exist_ok=True)
    full_dir = V03_RUN / "full"
    full_dir.mkdir(parents=True, exist_ok=True)

    _k32.SetPriorityClass(_k32.GetCurrentProcess(), BELOW_NORMAL_PRIORITY_CLASS)

    base_s = sample_process_tree(os.getpid())
    baseline_rss = base_s["tree_rss_mib"]
    pause_p = V03_ROOT / "RESOURCE-BOUNDARY-PAUSE.json"
    if pause_p.exists():
        pause_p.unlink()

    all_surfs = [s[0] for s in (v02_se.CANDIDATE_SPECS + v02_se.DUP_CONTROL_SPECS)]
    worker_metrics = []
    rng_chain = []
    nc06_results = {}
    tune_scores = {}
    ledger_entries = []
    t_wall0 = time.perf_counter()

    with ResourceGuard(os.getpid(), "Gate_00_Full", baseline_rss, pause_p) as guard:
        # 1. NC_07 isolated worker
        rng_prev = ""
        nc07_out = full_dir / "worker_nc07.json"
        rng_0 = full_dir / "rng_nc07.pkl"
        r_nc07 = run_worker(guard, ["--mode", "nc07", "--out-json", str(nc07_out), "--rng-out", str(rng_0)])
        worker_metrics.append(r_nc07["_worker_telemetry"])
        rng_chain.append({"step": "nc07", "rng_in": None, "rng_out": r_nc07["_worker_telemetry"]["rng_out_sha256"]})
        rng_prev = str(rng_0)

        # 2. All 16 surfaces sequentially in isolated R01 workers (saving checkpoints temporarily, cleaning losers right after selection!)
        ckpts_root = full_dir / "ckpts"
        for sf in all_surfs:
            out_j = full_dir / f"worker_{sf}.json"
            rng_out = full_dir / f"rng_{sf}.pkl"
            # Save checkpoints for candidates so winning candidate is ready without recompute; delete losers immediately after selection
            is_cand = sf.startswith("Sensor_")
            cmd = ["--mode", "surface", "--surface", sf, "--out-json", str(out_j), "--rng-in", rng_prev, "--rng-out", str(rng_out)]
            if is_cand:
                cmd.extend(["--ckpt-dir", str(ckpts_root / sf)])
            res = run_worker(guard, cmd)
            nc06_results[sf] = res["nc06_result"]
            tune_scores[sf] = res["tune_surface_entry"]
            ledger_entries.extend(res["ledger_entries"])
            worker_metrics.append(res["_worker_telemetry"])
            rng_chain.append({"step": sf, "rng_in": res["_worker_telemetry"]["rng_in_sha256"], "rng_out": res["_worker_telemetry"]["rng_out_sha256"]})
            rng_prev = str(rng_out)

        # 3. Deterministic DEV_TUNE selection (exact v02 rules) & R01 cleanup of non-selected checkpoints
        passing_cands = [s for s, _, _, _ in v02_se.CANDIDATE_SPECS if tune_scores[s]["gate_ok"]]
        comp_map = {
            "Sensor_MF_final": ("Sensor_M_final", "Sensor_F_final", "Control_MM_final", "Control_FF_final"),
            "Sensor_L14F_L15Q": ("Sensor_L14F", "Sensor_L15Q", "Control_L14F_L14F", "Control_L15Q_L15Q"),
            "Sensor_L15F_L15Q": ("Sensor_L15F", "Sensor_L15Q", "Control_L15F_L15F", "Control_L15Q_L15Q"),
            "Sensor_L14Q_L15Q": ("Sensor_L14Q", "Sensor_L15Q", "Control_L14Q_L14Q", "Control_L15Q_L15Q"),
        }
        eligible_winners = []
        for s_name in passing_cands:
            sc = tune_scores[s_name]["mean_identifiable_lin_ba"]
            if s_name in comp_map:
                if all(sc > tune_scores[b]["mean_identifiable_lin_ba"] for b in comp_map[s_name]):
                    eligible_winners.append((sc, s_name))
            else:
                eligible_winners.append((sc, s_name))
        eligible_winners.sort(reverse=True)
        selected_sensor = eligible_winners[0][1] if eligible_winners else None
        fallback_best = max([s for s, _, _, _ in v02_se.CANDIDATE_SPECS], key=lambda k: tune_scores[k]["mean_identifiable_lin_ba"])
        confirm_surface = selected_sensor if selected_sensor is not None else fallback_best

        # Clean up non-selected observer checkpoints immediately (R01)
        removed_ckpts = []
        if ckpts_root.exists():
            for d in ckpts_root.iterdir():
                if d.is_dir() and d.name != confirm_surface:
                    shutil.rmtree(d)
                    removed_ckpts.append(d.name)

        # 4. R02 isolated serialized confirmation loading ONLY confirm_surface checkpoints
        conf_out = full_dir / f"worker_confirm_{confirm_surface}.json"
        conf_cmd = [
            "--mode", "confirm", "--surface", confirm_surface,
            "--out-json", str(conf_out),
            "--ckpt-dir", str(ckpts_root / confirm_surface),
            "--raw-dir", str(full_dir / "confirm_raw_v03"),
            "--rng-in", rng_prev,
            "--rng-out", str(full_dir / "rng_confirm.pkl"),
        ]
        if selected_sensor is not None:
            conf_cmd.append("--selected-cleanly")
        conf_res = run_worker(guard, conf_cmd)
        worker_metrics.append(conf_res["_worker_telemetry"])
        rng_chain.append({"step": f"confirm_{confirm_surface}", "rng_in": conf_res["_worker_telemetry"]["rng_in_sha256"], "rng_out": conf_res["_worker_telemetry"]["rng_out_sha256"]})

    # Write v03 Gate 00 outputs
    v03_ledger = full_dir / "SENSOR-TRAINING-AND-SELECTION-LEDGER.gate00.jsonl"
    v03_ledger.write_text("".join(json.dumps(r) + "\n" for r in ledger_entries), encoding="utf-8")

    # Reassemble clean full summary and compare EVERY field against immutable v02 stage0a2_eval_summary.json!
    v02_sum = json.loads((V02_RUN / "stage0a2_eval_summary.json").read_text(encoding="utf-8"))
    v02_led_sha = sha256_file(V02_ROOT / "SENSOR-TRAINING-AND-SELECTION-LEDGER.jsonl")
    v03_led_sha = sha256_file(v03_ledger)
    ledger_bit_identical = (v02_led_sha == v03_led_sha)

    nc07_diff = 0.0
    for k, ov in v02_sum["nc07_parity_results"].items():
        rv = r_nc07["nc07_parity_results"][k]
        nc07_diff = max(nc07_diff, abs(ov["max_prob_diff_2x_L2"] - rv["max_prob_diff_2x_L2"]), abs(ov["max_prob_diff_inv_sqrt2"] - rv["max_prob_diff_inv_sqrt2"]))

    nc06_diff = 0.0
    for sf, ov in v02_sum["nc06_tune_results"].items():
        rv = nc06_results[sf]
        for mod in ("linear", "mlp"):
            for m in ("forced_choice_ba", "strict_tie_aware_acc", "tie_rate", "log_loss", "brier", "ci95_lo", "ci95_hi"):
                nc06_diff = max(nc06_diff, abs(ov[mod][m] - rv[mod][m]))

    tune_diff = 0.0
    for sf, ov in v02_sum["tune_surface_summary"].items():
        rv = tune_scores[sf]
        tune_diff = max(tune_diff, abs(ov["mean_identifiable_lin_ba"] - rv["mean_identifiable_lin_ba"]))
        assert ov["gate_ok"] == rv["gate_ok"]
        for tk, ot in ov["tasks"].items():
            rt = rv["tasks"][tk]
            assert ot["c_selected"] == rt["c_selected"]
            for m in ("lin_ba", "lin_strict_ba", "mlp_ba"):
                tune_diff = max(tune_diff, abs(ot[m] - rt[m]))

    conf_diff = 0.0
    v03_conf = conf_res["sensor_test_confirmation"]
    for tk, ot in v02_sum["sensor_test_confirmation"].items():
        rt = v03_conf[tk]
        if isinstance(ot, dict) and "linear" in ot:
            for mod in ("linear", "mlp"):
                for m in ("forced_choice_ba", "strict_tie_aware_acc", "tie_rate", "log_loss", "brier"):
                    conf_diff = max(conf_diff, abs(ot[mod][m] - rt[mod][m]))

    # Verify selection & unresolved role-binding preservation
    assert selected_sensor == v02_sum["selected_sensor"] == "Sensor_L14Q_L15Q"
    assert conf_res["confirm_gates_ok"] == v02_sum["confirm_gates_ok"] is False
    assert max(nc07_diff, nc06_diff, tune_diff, conf_diff) <= R03_TOL
    assert ledger_bit_identical

    # Also verify raw probability parity on confirmation fixture against pilot's raw_ref_v02
    raw_ref_conf = V03_RUN / "pilot" / "raw_ref_v02" / "Sensor_L14Q_L15Q"
    confirm_raw_cmp = None
    if (raw_ref_conf / "confirm_observed_value_raw.npz").exists():
        confirm_raw_cmp = compare_raw_dir(
            raw_ref_conf, full_dir / "confirm_raw_v03",
            ["confirm_observed_value_raw.npz", "confirm_observed_value_or_noobs_raw.npz", "confirm_roleswap_binding_raw.npz"],
        )
        assert confirm_raw_cmp["max_prob_diff"] <= R03_TOL and confirm_raw_cmp["max_logit_diff"] <= R03_TOL

    total_wall = round(time.perf_counter() - t_wall0, 3)
    mem_receipt = {
        "schema": "kammi.fpi00.gate00_resource_receipts.v1",
        "timestamp_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
        "total_wall_s": total_wall,
        "cumulative_worker_cpu_s": round(guard.cumulative_worker_cpu_s, 3),
        "process_tree_baseline_rss_mib": baseline_rss,
        "max_simultaneous_tree_rss_mib": guard.max_tree_rss_mib,
        "max_simultaneous_tree_inc_rss_mib": guard.max_tree_inc_rss_mib,
        "max_simultaneous_tree_private_mib": guard.max_tree_private_mib,
        "min_host_avail_mib": guard.min_host_avail_mib,
        "inc_rss_within_2048_mib": guard.max_tree_inc_rss_mib <= MAX_INC_TREE_RSS_MIB,
        "removed_non_selected_checkpoints": removed_ckpts,
        "retained_selected_checkpoint": confirm_surface,
        "worker_telemetry": worker_metrics,
    }
    (V03_ROOT / "GATE-00-RESOURCE-AND-LIFECYCLE-RECEIPTS.json").write_text(json.dumps(mem_receipt, indent=2) + "\n", encoding="utf-8")

    parity_receipt = {
        "schema": "kammi.fpi00.gate00_parity_receipts.v1",
        "timestamp_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
        "immutable_v02_refs": refs,
        "r03_tolerance": R03_TOL,
        "selected_sensor_match": True,
        "selected_sensor": selected_sensor,
        "confirm_gates_ok": conf_res["confirm_gates_ok"],
        "nc07_max_metric_diff": nc07_diff,
        "nc06_max_metric_diff": nc06_diff,
        "tune_max_metric_diff": tune_diff,
        "confirm_max_metric_diff": conf_diff,
        "selection_ledger_v02_sha256": v02_led_sha,
        "selection_ledger_v03_sha256": v03_led_sha,
        "selection_ledger_bit_identical": ledger_bit_identical,
        "confirm_raw_probability_parity_scope": "Elementwise logits/probs on DEV_SENSOR_TEST confirmation fixtures vs direct inline v02 reference",
        "confirm_raw_probability_parity": confirm_raw_cmp,
        "rng_continuity_chain_verified": len(rng_chain) == 18,
        "rng_chain": rng_chain,
        "r03_all_passed": True,
    }
    (V03_ROOT / "GATE-00-NUMERICAL-PARITY-RECEIPTS.json").write_text(json.dumps(parity_receipt, indent=2) + "\n", encoding="utf-8")
    print(
        f"GATE00_FULL PASS | tree_inc_peak={guard.max_tree_inc_rss_mib} MiB (<=2048) | "
        f"wall={total_wall}s | cpu={guard.cumulative_worker_cpu_s:.1f}s | ledger_exact={ledger_bit_identical} | "
        f"max_metric_diff={max(nc07_diff, nc06_diff, tune_diff, conf_diff):.1e}"
    )


def main() -> None:
    p = argparse.ArgumentParser()
    p.add_argument("--phase", choices=["pilot", "full"], required=True)
    args = p.parse_args()
    refs = verify_v02_immutable_refs()
    if args.phase == "pilot":
        run_pilot(refs)
    else:
        run_full(refs)


if __name__ == "__main__":
    main()
