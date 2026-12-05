"""FPI-00 Stage 0A.2R v03 Gate 00 — Isolated Lifecycle Worker (R01, R02, R03, R04).
Strictly CPU-only (CUDA_VISIBLE_DEVICES=-1, 2 threads, BelowNormal 0x4000).
Imports exact mathematical primitives directly from immutable v02 fpi_v02_sensor_eval.py.
Reclaims non-selected probes & large matrices per task; serializes RNG & winning checkpoints cleanly.
"""
from __future__ import annotations

import argparse
import ctypes
import ctypes.wintypes as wt
import gc
import hashlib
import json
import math
import os
import pathlib
import pickle
import random
import sys
import time

sys.dont_write_bytecode = True

os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
os.environ["OMP_NUM_THREADS"] = "2"
os.environ["MKL_NUM_THREADS"] = "2"

import numpy as np
import torch

V02_ROOT = pathlib.Path(r"C:\code land\clean-rust\experiments\fpi-00-frozen-plastic-interface-v02")
V03_ROOT = pathlib.Path(r"C:\code land\clean-rust\experiments\fpi-00-frozen-plastic-interface-v03")
V03_RUN_ROOT = pathlib.Path(r"D:\codex-runs\fpi-00-frozen-plastic-interface-v03\gate00")

sys.path.insert(0, str(V02_ROOT / "scripts"))
import fpi_v02_sensor_eval as v02_se  # noqa: E402
import fpi_v02_world as fw  # noqa: E402

BELOW_NORMAL_PRIORITY_CLASS = 0x4000


class _PMC_EX(ctypes.Structure):
    _fields_ = [
        ("cb", wt.DWORD), ("PageFaultCount", wt.DWORD),
        ("PeakWorkingSetSize", ctypes.c_size_t), ("WorkingSetSize", ctypes.c_size_t),
        ("QuotaPeakPagedPoolUsage", ctypes.c_size_t), ("QuotaPagedPoolUsage", ctypes.c_size_t),
        ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t), ("QuotaNonPagedPoolUsage", ctypes.c_size_t),
        ("PagefileUsage", ctypes.c_size_t), ("PeakPagefileUsage", ctypes.c_size_t),
        ("PrivateUsage", ctypes.c_size_t),
    ]


def setup_worker_env() -> dict:
    assert not torch.cuda.is_available(), "CUDA must be strictly disabled!"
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
    return {"priority_hex": hex(prio), "threads": 2, "cuda_available": False}


def worker_mem_snapshot() -> dict:
    k32 = ctypes.WinDLL("kernel32", use_last_error=True)
    k32.GetCurrentProcess.restype = wt.HANDLE
    hp = k32.GetCurrentProcess()
    pmc = _PMC_EX(); pmc.cb = ctypes.sizeof(_PMC_EX)
    k32.K32GetProcessMemoryInfo.argtypes = [wt.HANDLE, ctypes.POINTER(_PMC_EX), wt.DWORD]
    k32.K32GetProcessMemoryInfo.restype = wt.BOOL
    k32.K32GetProcessMemoryInfo(hp, ctypes.byref(pmc), pmc.cb)
    return {
        "rss_mib": round(pmc.WorkingSetSize / (1024 ** 2), 2),
        "peak_rss_mib": round(pmc.PeakWorkingSetSize / (1024 ** 2), 2),
        "private_mib": round(pmc.PrivateUsage / (1024 ** 2), 2),
        "peak_pagefile_mib": round(pmc.PeakPagefileUsage / (1024 ** 2), 2),
    }


def load_rng_state(path: pathlib.Path | None) -> str | None:
    if path is None or not path.exists():
        return None
    st = pickle.loads(path.read_bytes())
    random.setstate(st["py_random"])
    np.random.set_state(st["np_random"])
    torch.set_rng_state(st["torch_rng"])
    return hashlib.sha256(path.read_bytes()).hexdigest()


def save_rng_state(path: pathlib.Path) -> str:
    st = {
        "py_random": random.getstate(),
        "np_random": np.random.get_state(),
        "torch_rng": torch.get_rng_state(),
    }
    raw = pickle.dumps(st)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(raw)
    return hashlib.sha256(raw).hexdigest()


def load_v02_inputs():
    fc = json.loads((V02_ROOT / "FEATURE-CACHE-MANIFEST.json").read_text(encoding="utf-8"))
    npz_path = pathlib.Path(fc["npz_path"])
    npz = np.load(npz_path)
    cache_dir = npz_path.parent
    main_rows = [json.loads(line) for line in (cache_dir / "main_event_rows_meta.jsonl").open("r", encoding="utf-8")]
    rs_rows = [json.loads(line) for line in (cache_dir / "roleswap_rows_meta.jsonl").open("r", encoding="utf-8")]

    by_g4 = {s: [r for r in main_rows if r["split"] == s and r["cohort"] == "G4"] for s in ("DEV_TRAIN", "DEV_TUNE", "DEV_SENSOR_TEST")}
    by_g0 = {s: [r for r in main_rows if r["split"] == s and r["cohort"] == "G0"] for s in ("DEV_TRAIN", "DEV_TUNE", "DEV_SENSOR_TEST")}
    rs_by = {s: [r for r in rs_rows if r["split"] == s] for s in ("DEV_TRAIN", "DEV_TUNE", "DEV_SENSOR_TEST")}

    def _split_arrays(rows):
        return {
            "idx": np.array([r["cache_idx"] for r in rows], dtype=np.int64),
            "qidx": np.array([r["query_only_cache_idx"] for r in rows], dtype=np.int64),
            "vis_mask": np.array([r["has_observation"] for r in rows], dtype=bool),
            "obs_3": np.array([0 if r["observed_answer_index"] is None else r["observed_answer_index"] for r in rows], dtype=np.int64),
            "obs_4": np.array([r["observed_or_noobs"] for r in rows], dtype=np.int64),
            "rel": np.array([r["relation_id"] for r in rows], dtype=np.int64),
            "mrk": np.array([r["has_marker"] for r in rows], dtype=np.int64),
            "tgt": np.array([r["target_index"] for r in rows], dtype=np.int64),
            "slot_ctx": np.array([r["context_id"] for r in rows], dtype=np.int64),
            "slot_ent": np.array([r["entity_id"] for r in rows], dtype=np.int64),
            "cl_sf": np.array([f"{r['world_seed']}|{r['family']}" for r in rows]),
        }

    data = {s: _split_arrays(by_g4[s]) for s in by_g4}
    g0_data = {s: _split_arrays(by_g0[s]) for s in by_g0}
    pairs = {s: v02_se.build_within_split_pairs(by_g4[s], seed=7000 + i) for i, s in enumerate(("DEV_TRAIN", "DEV_TUNE", "DEV_SENSOR_TEST"))}
    return npz, data, g0_data, rs_by, pairs


def fit_and_eval_task(X_tr, y_tr, X_tu, y_tu, n_cls, cl_tu, is_dup=False, *, save_raw=False):
    mean_tr = X_tr.mean(axis=0)
    std_tr = np.maximum(X_tr.std(axis=0), 1e-5)
    best_c, best_ba, best_lin = None, -1.0, None
    for c_base in (0.1, 1.0, 10.0):
        c_eff = (c_base / 2.0) if is_dup else c_base
        pr = v02_se.fit_lbfgs_linear(X_tr, y_tr, n_cls, c_eff, mean=mean_tr, std=std_tr)
        lg, pb = v02_se.eval_linear(pr, X_tu)
        m = v02_se.compute_tie_aware_metrics(y_tu, lg, pb, n_cls)
        if m["forced_choice_ba"] > best_ba:
            best_ba = m["forced_choice_ba"]
            best_c = c_base
            best_lin = (pr, lg, pb, m)
    lin_pr, lin_lg, lin_pb, lin_m = best_lin
    lin_ci = v02_se.cluster_bootstrap_ba(y_tu, lin_lg.argmax(axis=1), cl_tu, n_cls)
    mlp_pr = v02_se.fit_mlp_probe(X_tr, y_tr, n_cls, mean=mean_tr, std=std_tr)
    mlp_lg, mlp_pb = v02_se.eval_mlp(mlp_pr, X_tu)
    mlp_m = v02_se.compute_tie_aware_metrics(y_tu, mlp_lg, mlp_pb, n_cls)
    mlp_ci = v02_se.cluster_bootstrap_ba(y_tu, mlp_lg.argmax(axis=1), cl_tu, n_cls)
    res = {
        "c_selected": best_c,
        "lin_metrics": lin_m, "lin_ci": lin_ci,
        "mlp_metrics": mlp_m, "mlp_ci": mlp_ci,
        "lin_probe": lin_pr, "mlp_probe": mlp_pr,
    }
    if save_raw:
        res["raw_lin_probs"] = lin_pb
        res["raw_lin_logits"] = lin_lg
        res["raw_mlp_probs"] = mlp_pb
        res["raw_mlp_logits"] = mlp_lg
    return res


def mode_nc07(out_json: pathlib.Path, save_raw: bool) -> dict:
    npz, data, _, _, _ = load_v02_inputs()
    y_tr = data["DEV_TRAIN"]["obs_4"]
    y_tu = data["DEV_TUNE"]["obs_4"]
    nc07_results = {}
    for s_name, s_parts, _, _ in v02_se.CANDIDATE_SPECS[:6]:
        dup_name = [d[0] for d in v02_se.DUP_CONTROL_SPECS if d[1][0] == s_parts[0]][0]
        X_tr_1 = v02_se.build_surface_matrix(npz, s_parts, data["DEV_TRAIN"]["idx"])
        X_tu_1 = v02_se.build_surface_matrix(npz, s_parts, data["DEV_TUNE"]["idx"])
        pr1 = v02_se.fit_lbfgs_linear(X_tr_1, y_tr, 4, 1.0)
        _, pb1 = v02_se.eval_linear(pr1, X_tu_1)

        X_tr_2 = v02_se.build_surface_matrix(npz, (s_parts[0], s_parts[0]), data["DEV_TRAIN"]["idx"])
        X_tu_2 = v02_se.build_surface_matrix(npz, (s_parts[0], s_parts[0]), data["DEV_TUNE"]["idx"])
        pr2_c2 = v02_se.fit_lbfgs_linear(X_tr_2, y_tr, 4, 0.5)
        _, pb2_c2 = v02_se.eval_linear(pr2_c2, X_tu_2)
        diff_c2 = float(np.max(np.abs(pb1 - pb2_c2)))
        del X_tr_2, X_tu_2, pr2_c2

        X_tr_s = (X_tr_1 - pr1["mean"]) / pr1["std"]
        X_tu_s = (X_tu_1 - pr1["mean"]) / pr1["std"]
        del X_tr_1, X_tu_1
        X_tr_sq = np.concatenate([X_tr_s, X_tr_s], axis=1) / math.sqrt(2.0)
        X_tu_sq = np.concatenate([X_tu_s, X_tu_s], axis=1) / math.sqrt(2.0)
        del X_tr_s, X_tu_s
        pr2_sq = v02_se.fit_lbfgs_linear(X_tr_sq, y_tr, 4, 1.0, mean=np.zeros(4096), std=np.ones(4096))
        _, pb2_sq = v02_se.eval_linear(pr2_sq, X_tu_sq)
        diff_sq = float(np.max(np.abs(pb1 - pb2_sq)))
        del X_tr_sq, X_tu_sq, pr1, pr2_sq, pb1, pb2_c2, pb2_sq
        gc.collect()

        assert diff_c2 <= 1e-4 and diff_sq <= 1e-4
        nc07_results[f"{s_name}_vs_{dup_name}"] = {
            "passed": True,
            "max_prob_diff_2x_L2": round(diff_c2, 9),
            "max_prob_diff_inv_sqrt2": round(diff_sq, 9),
        }
    return {"nc07_parity_results": nc07_results}


def _strip_probes_and_save(tname: str, obj: dict, ckpt_dir: pathlib.Path | None, raw_dir: pathlib.Path | None) -> dict:
    if ckpt_dir is not None:
        ckpt_dir.mkdir(parents=True, exist_ok=True)
        torch.save({"lin_probe": obj["lin_probe"], "mlp_probe": obj["mlp_probe"]}, ckpt_dir / f"{tname}.pt")
    if raw_dir is not None and "raw_lin_probs" in obj:
        raw_dir.mkdir(parents=True, exist_ok=True)
        np.savez(
            raw_dir / f"{tname}_raw.npz",
            lin_probs=obj["raw_lin_probs"], lin_logits=obj["raw_lin_logits"],
            mlp_probs=obj["raw_mlp_probs"], mlp_logits=obj["raw_mlp_logits"],
        )
    return {
        "c_selected": obj["c_selected"],
        "lin_metrics": obj["lin_metrics"],
        "lin_ci": obj["lin_ci"],
        "mlp_metrics": obj["mlp_metrics"],
        "mlp_ci": obj["mlp_ci"],
    }


def mode_surface(surf_name: str, ckpt_dir: pathlib.Path | None, raw_dir: pathlib.Path | None) -> dict:
    spec = [s for s in (v02_se.CANDIDATE_SPECS + v02_se.DUP_CONTROL_SPECS) if s[0] == surf_name][0]
    _, parts, _, is_dup = spec
    npz, data, _, rs_by, pairs = load_v02_inputs()

    save_raw = raw_dir is not None

    # 1. NC_06 query-only (free arrays immediately after task)
    Xq_tr = v02_se.build_surface_matrix(npz, parts, data["DEV_TRAIN"]["qidx"])
    Xq_tu = v02_se.build_surface_matrix(npz, parts, data["DEV_TUNE"]["qidx"])
    res_nc06 = fit_and_eval_task(Xq_tr, data["DEV_TRAIN"]["tgt"], Xq_tu, data["DEV_TUNE"]["tgt"], 3, data["DEV_TUNE"]["cl_sf"], is_dup=is_dup, save_raw=save_raw)
    del Xq_tr, Xq_tu
    nc06_summary = _strip_probes_and_save("nc06_query_only", res_nc06, None, raw_dir)
    del res_nc06
    gc.collect()
    nc06_pass = (
        nc06_summary["lin_metrics"]["forced_choice_ba"] <= 0.40 and nc06_summary["lin_ci"]["ci95_hi"] <= 0.45
        and nc06_summary["mlp_metrics"]["forced_choice_ba"] <= 0.40 and nc06_summary["mlp_ci"]["ci95_hi"] <= 0.45
    )
    assert nc06_pass

    # 2. Single-event tasks (TRAIN -> TUNE), releasing probes per task (R01)
    X_tr = v02_se.build_surface_matrix(npz, parts, data["DEV_TRAIN"]["idx"])
    X_tu = v02_se.build_surface_matrix(npz, parts, data["DEV_TUNE"]["idx"])
    mean_ev = X_tr.mean(axis=0)
    std_ev = np.maximum(X_tr.std(axis=0), 1e-5)
    tr_vis_m, tu_vis_m = data["DEV_TRAIN"]["vis_mask"], data["DEV_TUNE"]["vis_mask"]

    tune_tasks = {}
    single_jobs = [
        ("observed_value", X_tr[tr_vis_m], data["DEV_TRAIN"]["obs_3"][tr_vis_m], X_tu[tu_vis_m], data["DEV_TUNE"]["obs_3"][tu_vis_m], 3, data["DEV_TUNE"]["cl_sf"][tu_vis_m]),
        ("observed_value_or_noobs", X_tr, data["DEV_TRAIN"]["obs_4"], X_tu, data["DEV_TUNE"]["obs_4"], 4, data["DEV_TUNE"]["cl_sf"]),
        ("observed_presence", X_tr, tr_vis_m.astype(np.int64), X_tu, tu_vis_m.astype(np.int64), 2, data["DEV_TUNE"]["cl_sf"]),
        ("relation_role", X_tr, data["DEV_TRAIN"]["rel"], X_tu, data["DEV_TUNE"]["rel"], 2, data["DEV_TUNE"]["cl_sf"]),
        ("marker_presence", X_tr, data["DEV_TRAIN"]["mrk"], X_tu, data["DEV_TUNE"]["mrk"], 2, data["DEV_TUNE"]["cl_sf"]),
        ("latent_truth", X_tr, data["DEV_TRAIN"]["tgt"], X_tu, data["DEV_TUNE"]["tgt"], 3, data["DEV_TUNE"]["cl_sf"]),
        ("raw_context_slot_ceiling", X_tr, data["DEV_TRAIN"]["slot_ctx"], X_tu, data["DEV_TUNE"]["slot_ctx"], 2, data["DEV_TUNE"]["cl_sf"]),
        ("raw_entity_slot_ceiling", X_tr, data["DEV_TRAIN"]["slot_ent"], X_tu, data["DEV_TUNE"]["slot_ent"], 2, data["DEV_TUNE"]["cl_sf"]),
    ]
    for tn, xa, ya, xb, yb, nc, cl in single_jobs:
        obj = fit_and_eval_task(xa, ya, xb, yb, nc, cl, is_dup=is_dup, save_raw=save_raw)
        tune_tasks[tn] = _strip_probes_and_save(tn, obj, ckpt_dir, raw_dir)
        del obj
        gc.collect()
    del X_tr, X_tu, single_jobs
    gc.collect()

    # 3. Pairwise referential correspondence (built once, freed immediately after 3 tasks!)
    def _pair_feat(sp):
        Xa = (v02_se.build_surface_matrix(npz, parts, pairs[sp]["idx_a"]) - mean_ev) / std_ev
        Xb = (v02_se.build_surface_matrix(npz, parts, pairs[sp]["idx_b"]) - mean_ev) / std_ev
        res = (Xa - Xb) ** 2
        del Xa, Xb
        return res

    Xp_tr, Xp_tu = _pair_feat("DEV_TRAIN"), _pair_feat("DEV_TUNE")
    for tn, pk in (("same_context", "same_ctx"), ("same_entity", "same_ent"), ("same_address_key", "same_key")):
        obj = fit_and_eval_task(Xp_tr, pairs["DEV_TRAIN"][pk], Xp_tu, pairs["DEV_TUNE"][pk], 2, pairs["DEV_TUNE"]["cluster_seed_fam"], is_dup=is_dup, save_raw=save_raw)
        tune_tasks[tn] = _strip_probes_and_save(tn, obj, ckpt_dir, raw_dir)
        del obj
        gc.collect()
    del Xp_tr, Xp_tu
    gc.collect()

    # 4. Role-swap binding
    rs_tr_idx = np.array([r["cache_idx"] for r in rs_by["DEV_TRAIN"]], dtype=np.int64)
    rs_tu_idx = np.array([r["cache_idx"] for r in rs_by["DEV_TUNE"]], dtype=np.int64)
    rs_tr_y = np.array([r["binding_label"] for r in rs_by["DEV_TRAIN"]], dtype=np.int64)
    rs_tu_y = np.array([r["binding_label"] for r in rs_by["DEV_TUNE"]], dtype=np.int64)
    rs_tu_cl = np.array([f"{r['pair_id']}" for r in rs_by["DEV_TUNE"]])
    X_rs_tr = v02_se.build_surface_matrix(npz, parts, rs_tr_idx)
    X_rs_tu = v02_se.build_surface_matrix(npz, parts, rs_tu_idx)
    obj_rs = fit_and_eval_task(X_rs_tr, rs_tr_y, X_rs_tu, rs_tu_y, 3, rs_tu_cl, is_dup=is_dup, save_raw=save_raw)
    tune_tasks["roleswap_binding"] = _strip_probes_and_save("roleswap_binding", obj_rs, ckpt_dir, raw_dir)
    del X_rs_tr, X_rs_tu, obj_rs
    gc.collect()

    # Exact v02 task order for ledger parity
    ordered_task_keys = [
        "observed_presence", "observed_value", "observed_value_or_noobs",
        "relation_role", "marker_presence", "latent_truth",
        "same_context", "same_entity", "same_address_key",
        "roleswap_binding", "raw_context_slot_ceiling", "raw_entity_slot_ceiling",
    ]
    mean_id = round(float(np.mean([
        tune_tasks[tk]["lin_metrics"]["forced_choice_ba"]
        for tk in ("observed_value", "observed_value_or_noobs", "relation_role", "same_context", "same_entity", "same_address_key", "roleswap_binding")
    ])), 6)

    ledger_entries = [
        {
            "stage": "DEV_TUNE_SELECTION",
            "surface": surf_name,
            "task": tk,
            "c_selected": tune_tasks[tk]["c_selected"],
            "linear_ba": tune_tasks[tk]["lin_metrics"]["forced_choice_ba"],
            "linear_strict_ba": tune_tasks[tk]["lin_metrics"]["strict_tie_aware_ba"],
            "linear_ci": tune_tasks[tk]["lin_ci"],
            "mlp_ba": tune_tasks[tk]["mlp_metrics"]["forced_choice_ba"],
            "mlp_ci": tune_tasks[tk]["mlp_ci"],
        }
        for tk in ordered_task_keys
    ]

    t = tune_tasks
    gate_ok = (
        t["observed_value"]["lin_metrics"]["forced_choice_ba"] >= 0.90
        and t["relation_role"]["lin_metrics"]["forced_choice_ba"] >= 0.90
        and t["same_context"]["lin_metrics"]["forced_choice_ba"] >= 0.60
        and t["same_entity"]["lin_metrics"]["forced_choice_ba"] >= 0.60
        and t["same_address_key"]["lin_metrics"]["forced_choice_ba"] >= 0.60
        and t["roleswap_binding"]["lin_metrics"]["forced_choice_ba"] >= 0.60
    )

    return {
        "surface": surf_name,
        "nc06_result": {
            "linear": {**nc06_summary["lin_metrics"], **nc06_summary["lin_ci"]},
            "mlp": {**nc06_summary["mlp_metrics"], **nc06_summary["mlp_ci"]},
            "passed": nc06_pass,
        },
        "tune_surface_entry": {
            "mean_identifiable_lin_ba": mean_id,
            "gate_ok": gate_ok,
            "tasks": {
                tk: {
                    "c_selected": tune_tasks[tk]["c_selected"],
                    "lin_ba": tune_tasks[tk]["lin_metrics"]["forced_choice_ba"],
                    "lin_strict_ba": tune_tasks[tk]["lin_metrics"]["strict_tie_aware_ba"],
                    "lin_ci": tune_tasks[tk]["lin_ci"],
                    "mlp_ba": tune_tasks[tk]["mlp_metrics"]["forced_choice_ba"],
                    "mlp_ci": tune_tasks[tk]["mlp_ci"],
                }
                for tk in ordered_task_keys
            },
        },
        "ledger_entries": ledger_entries,
    }


def mode_confirm(surf_name: str, selected_cleanly: bool, ckpt_dir: pathlib.Path, raw_dir: pathlib.Path | None) -> dict:
    """R02: Load ONLY selected surface checkpoints; serialize confirmation tasks freeing matrices per task."""
    spec = [s for s in (v02_se.CANDIDATE_SPECS + v02_se.DUP_CONTROL_SPECS) if s[0] == surf_name][0]
    _, parts, _, _ = spec
    npz, data, g0_data, rs_by, pairs = load_v02_inputs()
    save_raw = raw_dir is not None

    def _eval_ckpt(task_key, X_te, y_te, cl_te, n_cls, *, raw_prefix="confirm"):
        ck = torch.load(ckpt_dir / f"{task_key}.pt", map_location="cpu", weights_only=False)
        l_lg, l_pb = v02_se.eval_linear(ck["lin_probe"], X_te)
        m_lg, m_pb = v02_se.eval_mlp(ck["mlp_probe"], X_te)
        if save_raw:
            raw_dir.mkdir(parents=True, exist_ok=True)
            np.savez(raw_dir / f"{raw_prefix}_{task_key}_raw.npz", lin_probs=l_pb, lin_logits=l_lg, mlp_probs=m_pb, mlp_logits=m_lg)
        res = {
            "linear": {**v02_se.compute_tie_aware_metrics(y_te, l_lg, l_pb, n_cls), **v02_se.cluster_bootstrap_ba(y_te, l_lg.argmax(axis=1), cl_te, n_cls)},
            "mlp": {**v02_se.compute_tie_aware_metrics(y_te, m_lg, m_pb, n_cls), **v02_se.cluster_bootstrap_ba(y_te, m_lg.argmax(axis=1), cl_te, n_cls)},
        }
        del ck, l_lg, l_pb, m_lg, m_pb
        gc.collect()
        return res

    # Task 1: NC_06 query-only on DEV_SENSOR_TEST (free Xq immediately!)
    Xq_tr = v02_se.build_surface_matrix(npz, parts, data["DEV_TRAIN"]["qidx"])
    Xq_te = v02_se.build_surface_matrix(npz, parts, data["DEV_SENSOR_TEST"]["qidx"])
    pr_q = fit_and_eval_task(Xq_tr, data["DEV_TRAIN"]["tgt"], Xq_te, data["DEV_SENSOR_TEST"]["tgt"], 3, data["DEV_SENSOR_TEST"]["cl_sf"], is_dup=False, save_raw=save_raw)
    if save_raw:
        raw_dir.mkdir(parents=True, exist_ok=True)
        np.savez(raw_dir / "confirm_nc06_query_only_test_raw.npz", lin_probs=pr_q["raw_lin_probs"], mlp_probs=pr_q["raw_mlp_probs"])
    nc06_test = {
        "linear": {**pr_q["lin_metrics"], **pr_q["lin_ci"]},
        "mlp": {**pr_q["mlp_metrics"], **pr_q["mlp_ci"]},
    }
    del Xq_tr, Xq_te, pr_q
    gc.collect()

    # Compute TRAIN normalization statistics cleanly from DEV_TRAIN, then free X_tr before building X_te!
    X_tr = v02_se.build_surface_matrix(npz, parts, data["DEV_TRAIN"]["idx"])
    mean_ev = X_tr.mean(axis=0)
    std_ev = np.maximum(X_tr.std(axis=0), 1e-5)
    del X_tr
    gc.collect()

    # Task 2: All single-event G4 test targets sequentially (using one X_te allocation, then freed!)
    X_te = v02_se.build_surface_matrix(npz, parts, data["DEV_SENSOR_TEST"]["idx"])
    te_vis_m = data["DEV_SENSOR_TEST"]["vis_mask"]
    test_conf = {
        "surface": surf_name,
        "selected_cleanly": selected_cleanly,
        "retired_after_single_eval": True,
        "nc06_query_only_test": nc06_test,
        "observed_presence": _eval_ckpt("observed_presence", X_te, te_vis_m.astype(np.int64), data["DEV_SENSOR_TEST"]["cl_sf"], 2),
        "observed_value": _eval_ckpt("observed_value", X_te[te_vis_m], data["DEV_SENSOR_TEST"]["obs_3"][te_vis_m], data["DEV_SENSOR_TEST"]["cl_sf"][te_vis_m], 3),
        "observed_value_or_noobs": _eval_ckpt("observed_value_or_noobs", X_te, data["DEV_SENSOR_TEST"]["obs_4"], data["DEV_SENSOR_TEST"]["cl_sf"], 4),
        "relation_role": _eval_ckpt("relation_role", X_te, data["DEV_SENSOR_TEST"]["rel"], data["DEV_SENSOR_TEST"]["cl_sf"], 2),
        "marker_presence": _eval_ckpt("marker_presence", X_te, data["DEV_SENSOR_TEST"]["mrk"], data["DEV_SENSOR_TEST"]["cl_sf"], 2),
        "latent_truth": _eval_ckpt("latent_truth", X_te, data["DEV_SENSOR_TEST"]["tgt"], data["DEV_SENSOR_TEST"]["cl_sf"], 3),
        "raw_context_slot_ceiling": _eval_ckpt("raw_context_slot_ceiling", X_te, data["DEV_SENSOR_TEST"]["slot_ctx"], data["DEV_SENSOR_TEST"]["cl_sf"], 2),
        "raw_entity_slot_ceiling": _eval_ckpt("raw_entity_slot_ceiling", X_te, data["DEV_SENSOR_TEST"]["slot_ent"], data["DEV_SENSOR_TEST"]["cl_sf"], 2),
    }
    del X_te
    gc.collect()

    # Task 3: Pairwise referential correspondence (built & freed sequentially!)
    Xa_te = (v02_se.build_surface_matrix(npz, parts, pairs["DEV_SENSOR_TEST"]["idx_a"]) - mean_ev) / std_ev
    Xb_te = (v02_se.build_surface_matrix(npz, parts, pairs["DEV_SENSOR_TEST"]["idx_b"]) - mean_ev) / std_ev
    Xp_te = (Xa_te - Xb_te) ** 2
    del Xa_te, Xb_te
    gc.collect()
    test_conf["same_context"] = _eval_ckpt("same_context", Xp_te, pairs["DEV_SENSOR_TEST"]["same_ctx"], pairs["DEV_SENSOR_TEST"]["cluster_seed_fam"], 2)
    test_conf["same_entity"] = _eval_ckpt("same_entity", Xp_te, pairs["DEV_SENSOR_TEST"]["same_ent"], pairs["DEV_SENSOR_TEST"]["cluster_seed_fam"], 2)
    test_conf["same_address_key"] = _eval_ckpt("same_address_key", Xp_te, pairs["DEV_SENSOR_TEST"]["same_key"], pairs["DEV_SENSOR_TEST"]["cluster_seed_fam"], 2)
    del Xp_te
    gc.collect()

    # Task 4: Role-swap binding
    rs_te_idx = np.array([r["cache_idx"] for r in rs_by["DEV_SENSOR_TEST"]], dtype=np.int64)
    rs_te_y = np.array([r["binding_label"] for r in rs_by["DEV_SENSOR_TEST"]], dtype=np.int64)
    rs_te_cl = np.array([f"{r['pair_id']}" for r in rs_by["DEV_SENSOR_TEST"]])
    X_rs_te = v02_se.build_surface_matrix(npz, parts, rs_te_idx)
    test_conf["roleswap_binding"] = _eval_ckpt("roleswap_binding", X_rs_te, rs_te_y, rs_te_cl, 3)
    del X_rs_te
    gc.collect()

    # Task 5: Historical G0 reference
    X_g0_te = v02_se.build_surface_matrix(npz, parts, g0_data["DEV_SENSOR_TEST"]["idx"])
    g0_vis_m = g0_data["DEV_SENSOR_TEST"]["vis_mask"]
    test_conf["g0_historical_reference"] = {
        "observed_value": _eval_ckpt("observed_value", X_g0_te[g0_vis_m], g0_data["DEV_SENSOR_TEST"]["obs_3"][g0_vis_m], g0_data["DEV_SENSOR_TEST"]["cl_sf"][g0_vis_m], 3, raw_prefix="g0"),
        "observed_value_or_noobs": _eval_ckpt("observed_value_or_noobs", X_g0_te, g0_data["DEV_SENSOR_TEST"]["obs_4"], g0_data["DEV_SENSOR_TEST"]["cl_sf"], 4, raw_prefix="g0"),
    }
    del X_g0_te
    gc.collect()

    confirm_ok = (
        selected_cleanly
        and test_conf["nc06_query_only_test"]["linear"]["forced_choice_ba"] <= 0.40
        and test_conf["nc06_query_only_test"]["mlp"]["forced_choice_ba"] <= 0.40
        and test_conf["observed_value"]["linear"]["forced_choice_ba"] >= 0.90
        and test_conf["relation_role"]["linear"]["forced_choice_ba"] >= 0.90
        and test_conf["same_context"]["linear"]["forced_choice_ba"] >= 0.60
        and test_conf["same_entity"]["linear"]["forced_choice_ba"] >= 0.60
        and test_conf["same_address_key"]["linear"]["forced_choice_ba"] >= 0.60
        and test_conf["roleswap_binding"]["linear"]["forced_choice_ba"] >= 0.60
    )
    return {"confirm_gates_ok": confirm_ok, "sensor_test_confirmation": test_conf}


def main() -> None:
    p = argparse.ArgumentParser()
    p.add_argument("--mode", choices=["nc07", "surface", "confirm"], required=True)
    p.add_argument("--surface", default="")
    p.add_argument("--selected-cleanly", action="store_true")
    p.add_argument("--out-json", required=True)
    p.add_argument("--ckpt-dir", default="")
    p.add_argument("--raw-dir", default="")
    p.add_argument("--rng-in", default="")
    p.add_argument("--rng-out", default="")
    args = p.parse_args()

    env = setup_worker_env()
    m0 = worker_mem_snapshot()
    t0 = time.perf_counter()
    c0 = time.process_time()

    rng_in_sha = load_rng_state(pathlib.Path(args.rng_in) if args.rng_in else None)
    ckpt_dir = pathlib.Path(args.ckpt_dir) if args.ckpt_dir else None
    raw_dir = pathlib.Path(args.raw_dir) if args.raw_dir else None

    if args.mode == "nc07":
        payload = mode_nc07(pathlib.Path(args.out_json), raw_dir is not None)
    elif args.mode == "surface":
        payload = mode_surface(args.surface, ckpt_dir, raw_dir)
    else:
        payload = mode_confirm(args.surface, args.selected_cleanly, ckpt_dir, raw_dir)

    rng_out_sha = save_rng_state(pathlib.Path(args.rng_out)) if args.rng_out else None
    m1 = worker_mem_snapshot()
    payload["_worker_telemetry"] = {
        "mode": args.mode,
        "surface": args.surface or "ALL_NC07",
        "env": env,
        "wall_s": round(time.perf_counter() - t0, 3),
        "cpu_s": round(time.process_time() - c0, 3),
        "start_mem": m0,
        "end_mem": m1,
        "worker_inc_peak_rss_mib": round(max(0.0, m1["peak_rss_mib"] - m0["rss_mib"]), 2),
        "rng_in_sha256": rng_in_sha,
        "rng_out_sha256": rng_out_sha,
    }
    out_p = pathlib.Path(args.out_json)
    out_p.parent.mkdir(parents=True, exist_ok=True)
    out_p.write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
