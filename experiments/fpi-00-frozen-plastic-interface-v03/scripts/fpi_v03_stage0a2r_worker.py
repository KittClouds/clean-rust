"""FPI-00 Stage 0A.2R Isolated CPU Probe Worker (Gate 00 R01-R04 compliant).
Runs individual task / surface evaluations cleanly in fresh Python subprocesses:
  - CUDA_VISIBLE_DEVICES="-1", OMP/MKL/torch threads=2, BelowNormal (0x4000)
  - Reuses immutable v02 SVD-Newton-CG linear probe, 128-ReLU MLP, tie-guarded BA, cluster bootstrap CI
  - Supports NC-07 (including 6144-dim C/3), linear concatenation, pairwise |z_O - z_Q|,
    Hadamard z_O * z_Q, hybrid 4096 [|z_O - z_Q|, z_O * z_Q], and 128-ReLU MLP observers
"""
from __future__ import annotations

import argparse
import ctypes
import ctypes.wintypes as wt
import gc
import json
import os
import pathlib
import sys

sys.dont_write_bytecode = True
os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
os.environ["OMP_NUM_THREADS"] = "2"
os.environ["MKL_NUM_THREADS"] = "2"

import numpy as np
import torch

V02_ROOT = pathlib.Path(r"C:\code land\clean-rust\experiments\fpi-00-frozen-plastic-interface-v02")
V03_ROOT = pathlib.Path(r"C:\code land\clean-rust\experiments\fpi-00-frozen-plastic-interface-v03")
RUN_V03 = pathlib.Path(r"D:\codex-runs\fpi-00-frozen-plastic-interface-v03")
CORPUS_DIR = RUN_V03 / "stage0a2r_corpus"
FEAT_PATH = RUN_V03 / "stage0a2r_features" / "lfm3_dev_r_features_f32.npz"

sys.path.insert(0, str(V02_ROOT / "scripts"))
import fpi_v02_sensor_eval as v02_se  # noqa: E402

BELOW_NORMAL_PRIORITY_CLASS = 0x4000

CANDIDATE_SURFACES = [
    ("Sensor_L14Q_L15Q", ("L14Q", "L15Q"), 4096, "std_4096"),
    ("Sensor_L14O", ("L14O",), 2048, "std_2048"),
    ("Sensor_L15O", ("L15O",), 2048, "std_2048"),
    ("Sensor_L14Q", ("L14Q",), 2048, "std_2048"),
    ("Sensor_L15Q", ("L15Q",), 2048, "std_2048"),
    ("Sensor_M_final", ("M_final",), 2048, "std_2048"),
    ("Sensor_L14O_L14Q", ("L14O", "L14Q"), 4096, "std_4096"),
    ("Sensor_L15O_L15Q", ("L15O", "L15Q"), 4096, "std_4096"),
    ("Sensor_L14O_L15Q", ("L14O", "L15Q"), 4096, "std_4096"),
    ("Sensor_L14O_L15O_L15Q", ("L14O", "L15O", "L15Q"), 6144, "tier_6144"),
]

DUP_CONTROLS = [
    ("Dup_L14O_x2", ("L14O", "L14O"), "Sensor_L14O", 2),
    ("Dup_L15O_x2", ("L15O", "L15O"), "Sensor_L15O", 2),
    ("Dup_L14Q_x2", ("L14Q", "L14Q"), "Sensor_L14Q", 2),
    ("Dup_L15Q_x2", ("L15Q", "L15Q"), "Sensor_L15Q", 2),
    ("Dup_M_final_x2", ("M_final", "M_final"), "Sensor_M_final", 2),
    ("Dup_L15Q_x3", ("L15Q", "L15Q", "L15Q"), "Sensor_L15Q", 3),
]

PAIRWISE_CF_SPECS = [
    ("Pair_L14O_L14Q", "L14O", "L14Q"),
    ("Pair_L15O_L15Q", "L15O", "L15Q"),
    ("Pair_L14O_L15Q", "L14O", "L15Q"),
    ("Pair_L15O_L14Q", "L15O", "L14Q"),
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


def setup_worker() -> dict:
    assert not torch.cuda.is_available()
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
    return {"priority_hex": hex(prio), "threads": 2, "cuda": False}


def mem_snapshot() -> dict:
    k32 = ctypes.WinDLL("kernel32", use_last_error=True)
    k32.GetCurrentProcess.restype = wt.HANDLE
    hp = k32.GetCurrentProcess()
    pmc = _PMC_EX()
    pmc.cb = ctypes.sizeof(_PMC_EX)
    k32.K32GetProcessMemoryInfo.argtypes = [wt.HANDLE, ctypes.POINTER(_PMC_EX), wt.DWORD]
    k32.K32GetProcessMemoryInfo.restype = wt.BOOL
    k32.K32GetProcessMemoryInfo(hp, ctypes.byref(pmc), pmc.cb)
    return {
        "rss_mib": round(pmc.WorkingSetSize / (1024 ** 2), 2),
        "peak_rss_mib": round(pmc.PeakWorkingSetSize / (1024 ** 2), 2),
        "private_mib": round(pmc.PrivateUsage / (1024 ** 2), 2),
    }


def load_dev_r_data():
    npz = np.load(FEAT_PATH)
    by_split = {}
    for split in ("DEV_R_TRAIN", "DEV_R_TUNE", "DEV_R_CONFIRM"):
        rows = [json.loads(l) for l in (CORPUS_DIR / f"{split.lower()}_prompts.jsonl").open("r", encoding="utf-8")]
        by_split[split] = {
            "rows": rows,
            "idx": np.array([r["cache_idx"] for r in rows], dtype=np.int64),
            "vis": np.array([bool(r["observed_presence"]) for r in rows], dtype=bool),
            "obs_3": np.array([r["obs_label_3"] for r in rows], dtype=np.int64),
            "obs_4": np.array([r["obs_label_4"] for r in rows], dtype=np.int64),
            "rel": np.array([r["relation_id"] for r in rows], dtype=np.int64),
            "mrk": np.array([r["has_marker"] for r in rows], dtype=np.int64),
            "lat": np.array([r["latent_target_3"] for r in rows], dtype=np.int64),
            "corr3": np.array([r["correspondence_3cls"] for r in rows], dtype=np.int64),
            "binswap": np.array([r["bin_role_swap"] for r in rows], dtype=np.int64),
            "cl_unit": np.array([r["cluster_unit"] for r in rows]),
            "cl_super": np.array([r["cluster_super"] for r in rows]),
        }
    pairs = json.loads((CORPUS_DIR / "dev_r_pairs.json").read_text(encoding="utf-8"))
    pair_arrs = {}
    for split, plist in pairs.items():
        pair_arrs[split] = {
            "ia": np.array([p["cache_idx_a"] for p in plist], dtype=np.int64),
            "ib": np.array([p["cache_idx_b"] for p in plist], dtype=np.int64),
            "same_ctx": np.array([p["same_ctx"] for p in plist], dtype=np.int64),
            "same_ent": np.array([p["same_ent"] for p in plist], dtype=np.int64),
            "same_key": np.array([p["same_key"] for p in plist], dtype=np.int64),
            "cl": np.array([p["cluster_unit"] for p in plist]),
        }
    return npz, by_split, pair_arrs


def build_surf(npz, parts: tuple[str, ...], idx: np.ndarray) -> np.ndarray:
    return np.concatenate([npz[p][idx] for p in parts], axis=1).astype(np.float32)


def build_pairwise_obs_qry(npz, o_part: str, q_part: str, idx_tr: np.ndarray, idx_ev: np.ndarray, mode: str) -> tuple[np.ndarray, np.ndarray]:
    zo_tr = npz[o_part][idx_tr].astype(np.float32)
    zq_tr = npz[q_part][idx_tr].astype(np.float32)
    mo, so = zo_tr.mean(axis=0), np.maximum(zo_tr.std(axis=0), 1e-5)
    mq, sq = zq_tr.mean(axis=0), np.maximum(zq_tr.std(axis=0), 1e-5)
    zo_tr_n = (zo_tr - mo) / so
    zq_tr_n = (zq_tr - mq) / sq

    zo_ev_n = (npz[o_part][idx_ev].astype(np.float32) - mo) / so
    zq_ev_n = (npz[q_part][idx_ev].astype(np.float32) - mq) / sq

    def _feat(a, b):
        if mode == "abs_diff":
            return np.abs(a - b).astype(np.float32)
        if mode == "hadamard":
            return (a * b).astype(np.float32)
        if mode == "hybrid_4096":
            return np.concatenate([np.abs(a - b), a * b], axis=1).astype(np.float32)
        raise ValueError(mode)

    return _feat(zo_tr_n, zq_tr_n), _feat(zo_ev_n, zq_ev_n)


def build_within_pair_matrix(npz, parts: tuple[str, ...], idx_fit: np.ndarray, ia: np.ndarray, ib: np.ndarray, mode: str) -> np.ndarray:
    X_fit = build_surf(npz, parts, idx_fit)
    m = X_fit.mean(axis=0)
    s = np.maximum(X_fit.std(axis=0), 1e-5)
    Xa = (build_surf(npz, parts, ia) - m) / s
    Xb = (build_surf(npz, parts, ib) - m) / s
    if mode == "abs_diff":
        return np.abs(Xa - Xb).astype(np.float32)
    if mode == "sq_diff":
        return ((Xa - Xb) ** 2).astype(np.float32)
    if mode == "hadamard":
        return (Xa * Xb).astype(np.float32)
    raise ValueError(mode)


def fit_eval_lin_mlp(X_tr, y_tr, X_ev, y_ev, n_cls: int, cl_ev, *, c_sel_override: float | None = None, seed: int = 20261202):
    torch.manual_seed(seed)
    np.random.seed(seed)
    mean_tr = X_tr.mean(axis=0)
    std_tr = np.maximum(X_tr.std(axis=0), 1e-5)

    if c_sel_override is None:
        best_c, best_ba, best_lin = None, -1.0, None
        for c_base in (0.1, 1.0, 10.0):
            pr = v02_se.fit_lbfgs_linear(X_tr, y_tr, n_cls, c_base, mean=mean_tr, std=std_tr)
            lg, pb = v02_se.eval_linear(pr, X_ev)
            m = v02_se.compute_tie_aware_metrics(y_ev, lg, pb, n_cls)
            if m["forced_choice_ba"] > best_ba:
                best_ba, best_c, best_lin = m["forced_choice_ba"], c_base, (pr, lg, pb, m)
    else:
        best_c = c_sel_override
        pr = v02_se.fit_lbfgs_linear(X_tr, y_tr, n_cls, best_c, mean=mean_tr, std=std_tr)
        lg, pb = v02_se.eval_linear(pr, X_ev)
        best_lin = (pr, lg, pb, v02_se.compute_tie_aware_metrics(y_ev, lg, pb, n_cls))

    lin_pr, lin_lg, lin_pb, lin_m = best_lin
    lin_ci = v02_se.cluster_bootstrap_ba(y_ev, lin_lg.argmax(axis=1), cl_ev, n_cls)

    mlp_pr = v02_se.fit_mlp_probe(X_tr, y_tr, n_cls, mean=mean_tr, std=std_tr)
    mlp_lg, mlp_pb = v02_se.eval_mlp(mlp_pr, X_ev)
    mlp_m = v02_se.compute_tie_aware_metrics(y_ev, mlp_lg, mlp_pb, n_cls)
    mlp_ci = v02_se.cluster_bootstrap_ba(y_ev, mlp_lg.argmax(axis=1), cl_ev, n_cls)

    def _per_cls_recall(preds, truth):
        out = {}
        for c in range(n_cls):
            msk = truth == c
            out[str(c)] = round(float((preds[msk] == c).mean()), 6) if msk.any() else None
        return out

    return {
        "c_selected": best_c,
        "lin": {
            **lin_m,
            **lin_ci,
            "per_class_recall": _per_cls_recall(lin_lg.argmax(axis=1), y_ev),
        },
        "mlp": {
            **mlp_m,
            **mlp_ci,
            "per_class_recall": _per_cls_recall(mlp_lg.argmax(axis=1), y_ev),
        },
    }


def run_nc07(out_json: pathlib.Path) -> dict:
    npz, data, _ = load_dev_r_data()
    tr, tu = data["DEV_R_TRAIN"], data["DEV_R_TUNE"]
    y_tr = tr["obs_4"]
    y_tu = tu["obs_4"]
    results = {}
    surf_map = {s[0]: s[1] for s in CANDIDATE_SURFACES}
    for dname, dparts, ref_name, mult in DUP_CONTROLS:
        ref_parts = surf_map[ref_name]
        X_tr_1 = build_surf(npz, ref_parts, tr["idx"])
        X_tu_1 = build_surf(npz, ref_parts, tu["idx"])
        pr1 = v02_se.fit_lbfgs_linear(X_tr_1, y_tr, 4, 1.0)
        _, pb1 = v02_se.eval_linear(pr1, X_tu_1)

        X_tr_d = build_surf(npz, dparts, tr["idx"])
        X_tu_d = build_surf(npz, dparts, tu["idx"])
        pr_d = v02_se.fit_lbfgs_linear(X_tr_d, y_tr, 4, 1.0 / float(mult))
        _, pb_d = v02_se.eval_linear(pr_d, X_tu_d)
        diff = float(np.max(np.abs(pb1 - pb_d)))
        assert diff <= 1e-4, f"NC-07 width parity failed on {dname} vs {ref_name}: {diff}"
        results[dname] = {
            "reference": ref_name,
            "mult": mult,
            "max_abs_prob_diff": diff,
            "pass": diff <= 1e-4,
        }
        del X_tr_1, X_tu_1, X_tr_d, X_tu_d, pr1, pr_d
        gc.collect()
    res = {"task": "nc07", "results": results, "memory": mem_snapshot()}
    out_json.write_text(json.dumps(res, indent=2), encoding="utf-8")
    return res


def run_surface_tune(surface: str, out_json: pathlib.Path) -> dict:
    npz, data, pair_arrs = load_dev_r_data()
    tr, tu = data["DEV_R_TRAIN"], data["DEV_R_TUNE"]
    parts = dict((s[0], s[1]) for s in CANDIDATE_SURFACES)[surface]

    tasks = {}
    # 1. NC_06 on NO_OBS subset (query-only leakage control)
    no_tr = ~tr["vis"]
    no_tu = ~tu["vis"]
    X_no_tr = build_surf(npz, parts, tr["idx"][no_tr])
    X_no_tu = build_surf(npz, parts, tu["idx"][no_tu])
    tasks["nc06_noobs_latent"] = fit_eval_lin_mlp(X_no_tr, tr["lat"][no_tr], X_no_tu, tu["lat"][no_tu], 3, tu["cl_unit"][no_tu])
    del X_no_tr, X_no_tu

    # 2. Visible observed_value, relation_role, observed_presence, observed_value_or_noobs, marker_presence
    vis_tr = tr["vis"]
    vis_tu = tu["vis"]
    X_vis_tr = build_surf(npz, parts, tr["idx"][vis_tr])
    X_vis_tu = build_surf(npz, parts, tu["idx"][vis_tu])
    tasks["observed_value"] = fit_eval_lin_mlp(X_vis_tr, tr["obs_3"][vis_tr], X_vis_tu, tu["obs_3"][vis_tu], 3, tu["cl_unit"][vis_tu])
    del X_vis_tr, X_vis_tu

    X_tr = build_surf(npz, parts, tr["idx"])
    X_tu = build_surf(npz, parts, tu["idx"])
    tasks["observed_presence"] = fit_eval_lin_mlp(X_tr, tr["vis"].astype(np.int64), X_tu, tu["vis"].astype(np.int64), 2, tu["cl_unit"])
    tasks["observed_value_or_noobs"] = fit_eval_lin_mlp(X_tr, tr["obs_4"], X_tu, tu["obs_4"], 4, tu["cl_unit"])
    tasks["relation_role"] = fit_eval_lin_mlp(X_tr, tr["rel"], X_tu, tu["rel"], 2, tu["cl_unit"])
    tasks["marker_presence"] = fit_eval_lin_mlp(X_tr, tr["mrk"], X_tu, tu["mrk"], 2, tu["cl_unit"])

    # 3. Correspondence 3-class (visible) & Binary MATCH vs SWAP
    X_c3_tr = X_tr[vis_tr]
    X_c3_tu = X_tu[vis_tu]
    tasks["correspondence_3cls"] = fit_eval_lin_mlp(X_c3_tr, tr["corr3"][vis_tr], X_c3_tu, tu["corr3"][vis_tu], 3, tu["cl_unit"][vis_tu])
    bs_tr = tr["binswap"] >= 0
    bs_tu = tu["binswap"] >= 0
    tasks["bin_role_swap"] = fit_eval_lin_mlp(X_tr[bs_tr], tr["binswap"][bs_tr], X_tu[bs_tu], tu["binswap"][bs_tu], 2, tu["cl_unit"][bs_tu])
    del X_tr, X_tu, X_c3_tr, X_c3_tu

    # 4. Within-split pairs (abs_diff primary + sq_diff comparison)
    for pmode in ("abs_diff", "sq_diff"):
        Xp_tr = build_within_pair_matrix(npz, parts, tr["idx"], pair_arrs["DEV_R_TRAIN"]["ia"], pair_arrs["DEV_R_TRAIN"]["ib"], pmode)
        Xp_tu = build_within_pair_matrix(npz, parts, tu["idx"], pair_arrs["DEV_R_TUNE"]["ia"], pair_arrs["DEV_R_TUNE"]["ib"], pmode)
        for ptask in ("same_ctx", "same_ent", "same_key"):
            tasks[f"{ptask}__{pmode}"] = fit_eval_lin_mlp(Xp_tr, pair_arrs["DEV_R_TRAIN"][ptask], Xp_tu, pair_arrs["DEV_R_TUNE"][ptask], 2, pair_arrs["DEV_R_TUNE"]["cl"])
        del Xp_tr, Xp_tu
    gc.collect()

    res = {"task": "surface_tune", "surface": surface, "parts": parts, "tasks": tasks, "memory": mem_snapshot()}
    out_json.write_text(json.dumps(res, indent=2), encoding="utf-8")
    return res


def run_pairwise_tune(pair_name: str, out_json: pathlib.Path) -> dict:
    npz, data, _ = load_dev_r_data()
    tr, tu = data["DEV_R_TRAIN"], data["DEV_R_TUNE"]
    _, o_part, q_part = [p for p in PAIRWISE_CF_SPECS if p[0] == pair_name][0]
    vis_tr, vis_tu = tr["vis"], tu["vis"]
    bs_tr, bs_tu = tr["binswap"] >= 0, tu["binswap"] >= 0

    modes = {}
    for gmode in ("abs_diff", "hadamard", "hybrid_4096"):
        Xc_tr, Xc_tu = build_pairwise_obs_qry(npz, o_part, q_part, tr["idx"][vis_tr], tu["idx"][vis_tu], gmode)
        r_corr = fit_eval_lin_mlp(Xc_tr, tr["corr3"][vis_tr], Xc_tu, tu["corr3"][vis_tu], 3, tu["cl_unit"][vis_tu])
        del Xc_tr, Xc_tu

        Xb_tr, Xb_tu = build_pairwise_obs_qry(npz, o_part, q_part, tr["idx"][bs_tr], tu["idx"][bs_tu], gmode)
        r_bin = fit_eval_lin_mlp(Xb_tr, tr["binswap"][bs_tr], Xb_tu, tu["binswap"][bs_tu], 2, tu["cl_unit"][bs_tu])
        del Xb_tr, Xb_tu
        modes[gmode] = {"correspondence_3cls": r_corr, "bin_role_swap": r_bin}
        gc.collect()

    res = {"task": "pairwise_tune", "pair_name": pair_name, "o_part": o_part, "q_part": q_part, "modes": modes, "memory": mem_snapshot()}
    out_json.write_text(json.dumps(res, indent=2), encoding="utf-8")
    return res


def run_confirm(surface: str, binding_mode: str, binding_pair: str, binding_arch: str, out_json: pathlib.Path) -> dict:
    """Single clean evaluation on untouched DEV_R_CONFIRM (with per-cluster & per-syntax breakdown)."""
    npz, data, pair_arrs = load_dev_r_data()
    tr, tu, cf = data["DEV_R_TRAIN"], data["DEV_R_TUNE"], data["DEV_R_CONFIRM"]
    parts = dict((s[0], s[1]) for s in CANDIDATE_SURFACES)[surface]

    # Select C on TRAIN->TUNE cleanly, refit on TRAIN (preserving v02 fit convention) and evaluate ONCE on CONFIRM
    def _tune_c_and_confirm(X_tr, y_tr, X_tu, y_tu, X_cf, y_cf, n_cls, cl_cf, *, rows_cf=None, is_cf_rows=False):
        r_tu = fit_eval_lin_mlp(X_tr, y_tr, X_tu, y_tu, n_cls, np.arange(len(y_tu)))
        c_sel = r_tu["c_selected"]
        mean_tr = X_tr.mean(axis=0)
        std_tr = np.maximum(X_tr.std(axis=0), 1e-5)
        pr_l = v02_se.fit_lbfgs_linear(X_tr, y_tr, n_cls, c_sel, mean=mean_tr, std=std_tr)
        lg_l, pb_l = v02_se.eval_linear(pr_l, X_cf)
        pr_m = v02_se.fit_mlp_probe(X_tr, y_tr, n_cls, mean=mean_tr, std=std_tr)
        lg_m, pb_m = v02_se.eval_mlp(pr_m, X_cf)

        res = {
            "c_selected_from_tune": c_sel,
            "lin": {
                **v02_se.compute_tie_aware_metrics(y_cf, lg_l, pb_l, n_cls),
                **v02_se.cluster_bootstrap_ba(y_cf, lg_l.argmax(axis=1), cl_cf, n_cls),
            },
            "mlp": {
                **v02_se.compute_tie_aware_metrics(y_cf, lg_m, pb_m, n_cls),
                **v02_se.cluster_bootstrap_ba(y_cf, lg_m.argmax(axis=1), cl_cf, n_cls),
            },
        }
        if rows_cf is not None:
            by_sc = {}
            preds_l = lg_l.argmax(axis=1)
            preds_m = lg_m.argmax(axis=1)
            for sc in ("R_C1_SLASH", "R_C2_ARROW", "R_C3_CROSS"):
                msk = np.array([r["cluster_super"] == sc for r in rows_cf], dtype=bool)
                if msk.any():
                    by_sc[sc] = {
                        "n": int(msk.sum()),
                        "lin_ba": v02_se.compute_tie_aware_metrics(y_cf[msk], lg_l[msk], pb_l[msk], n_cls)["forced_choice_ba"],
                        "mlp_ba": v02_se.compute_tie_aware_metrics(y_cf[msk], lg_m[msk], pb_m[msk], n_cls)["forced_choice_ba"],
                        "lin_per_cls": {str(c): round(float((preds_l[msk][y_cf[msk] == c] == c).mean()), 4) for c in range(n_cls)},
                        "mlp_per_cls": {str(c): round(float((preds_m[msk][y_cf[msk] == c] == c).mean()), 4) for c in range(n_cls)},
                    }
            res["by_super_cluster"] = by_sc
        return res

    out_tasks = {}
    # Standard surface tasks
    no_tr, no_tu, no_cf = ~tr["vis"], ~tu["vis"], ~cf["vis"]
    out_tasks["nc06_noobs_latent"] = _tune_c_and_confirm(
        build_surf(npz, parts, tr["idx"][no_tr]), tr["lat"][no_tr],
        build_surf(npz, parts, tu["idx"][no_tu]), tu["lat"][no_tu],
        build_surf(npz, parts, cf["idx"][no_cf]), cf["lat"][no_cf],
        3, cf["cl_unit"][no_cf],
    )

    vis_tr, vis_tu, vis_cf = tr["vis"], tu["vis"], cf["vis"]
    out_tasks["observed_value"] = _tune_c_and_confirm(
        build_surf(npz, parts, tr["idx"][vis_tr]), tr["obs_3"][vis_tr],
        build_surf(npz, parts, tu["idx"][vis_tu]), tu["obs_3"][vis_tu],
        build_surf(npz, parts, cf["idx"][vis_cf]), cf["obs_3"][vis_cf],
        3, cf["cl_unit"][vis_cf],
    )

    X_tr = build_surf(npz, parts, tr["idx"])
    X_tu = build_surf(npz, parts, tu["idx"])
    X_cf = build_surf(npz, parts, cf["idx"])
    out_tasks["observed_presence"] = _tune_c_and_confirm(X_tr, tr["vis"].astype(np.int64), X_tu, tu["vis"].astype(np.int64), X_cf, cf["vis"].astype(np.int64), 2, cf["cl_unit"])
    out_tasks["observed_value_or_noobs"] = _tune_c_and_confirm(X_tr, tr["obs_4"], X_tu, tu["obs_4"], X_cf, cf["obs_4"], 4, cf["cl_unit"])
    out_tasks["relation_role"] = _tune_c_and_confirm(X_tr, tr["rel"], X_tu, tu["rel"], X_cf, cf["rel"], 2, cf["cl_unit"])
    out_tasks["marker_presence"] = _tune_c_and_confirm(X_tr, tr["mrk"], X_tu, tu["mrk"], X_cf, cf["mrk"], 2, cf["cl_unit"])

    # Within-split correspondence pairs using abs_diff
    Xp_tr = build_within_pair_matrix(npz, parts, tr["idx"], pair_arrs["DEV_R_TRAIN"]["ia"], pair_arrs["DEV_R_TRAIN"]["ib"], "abs_diff")
    Xp_tu = build_within_pair_matrix(npz, parts, tu["idx"], pair_arrs["DEV_R_TUNE"]["ia"], pair_arrs["DEV_R_TUNE"]["ib"], "abs_diff")
    Xp_cf = build_within_pair_matrix(npz, parts, cf["idx"], pair_arrs["DEV_R_CONFIRM"]["ia"], pair_arrs["DEV_R_CONFIRM"]["ib"], "abs_diff")
    for ptask in ("same_ctx", "same_ent", "same_key"):
        out_tasks[ptask] = _tune_c_and_confirm(
            Xp_tr, pair_arrs["DEV_R_TRAIN"][ptask],
            Xp_tu, pair_arrs["DEV_R_TUNE"][ptask],
            Xp_cf, pair_arrs["DEV_R_CONFIRM"][ptask],
            2, pair_arrs["DEV_R_CONFIRM"]["cl"],
        )
    del X_tr, X_tu, X_cf, Xp_tr, Xp_tu, Xp_cf

    # Role-binding tasks under selected binding_mode (surface_concat vs pairwise feature)
    bs_tr, bs_tu, bs_cf = tr["binswap"] >= 0, tu["binswap"] >= 0, cf["binswap"] >= 0
    rows_vis_cf = [r for r in cf["rows"] if r["observed_presence"] == 1]
    rows_bs_cf = [r for r in cf["rows"] if r["bin_role_swap"] >= 0]

    if binding_mode == "surface_concat":
        Xb_c3_tr, Xb_c3_tu, Xb_c3_cf = build_surf(npz, parts, tr["idx"][vis_tr]), build_surf(npz, parts, tu["idx"][vis_tu]), build_surf(npz, parts, cf["idx"][vis_cf])
        Xb_bs_tr, Xb_bs_tu, Xb_bs_cf = build_surf(npz, parts, tr["idx"][bs_tr]), build_surf(npz, parts, tu["idx"][bs_tu]), build_surf(npz, parts, cf["idx"][bs_cf])
    else:
        _, op, qp = [p for p in PAIRWISE_CF_SPECS if p[0] == binding_pair][0]
        Xb_c3_tr, Xb_c3_tu = build_pairwise_obs_qry(npz, op, qp, tr["idx"][vis_tr], tu["idx"][vis_tu], binding_mode)
        _, Xb_c3_cf = build_pairwise_obs_qry(npz, op, qp, tr["idx"][vis_tr], cf["idx"][vis_cf], binding_mode)
        Xb_bs_tr, Xb_bs_tu = build_pairwise_obs_qry(npz, op, qp, tr["idx"][bs_tr], tu["idx"][bs_tu], binding_mode)
        _, Xb_bs_cf = build_pairwise_obs_qry(npz, op, qp, tr["idx"][bs_tr], cf["idx"][bs_cf], binding_mode)

    out_tasks["correspondence_3cls"] = _tune_c_and_confirm(
        Xb_c3_tr, tr["corr3"][vis_tr], Xb_c3_tu, tu["corr3"][vis_tu], Xb_c3_cf, cf["corr3"][vis_cf],
        3, cf["cl_unit"][vis_cf], rows_cf=rows_vis_cf,
    )
    out_tasks["bin_role_swap"] = _tune_c_and_confirm(
        Xb_bs_tr, tr["binswap"][bs_tr], Xb_bs_tu, tu["binswap"][bs_tu], Xb_bs_cf, cf["binswap"][bs_cf],
        2, cf["cl_unit"][bs_cf], rows_cf=rows_bs_cf,
    )

    # Query-span NC_06 correspondence check: verify Sensor_L14Q_L15Q CANNOT tell MATCH from SWAP/MISMATCH on Query alone
    # Note: here we just evaluate confirm tasks cleanly. Also evaluate v02 baseline Sensor_L14Q_L15Q reference on CONFIRM.
    if surface != "Sensor_L14Q_L15Q" or binding_mode != "surface_concat":
        p_ref = ("L14Q", "L15Q")
        out_tasks["v02_ref_Sensor_L14Q_L15Q_correspondence_3cls"] = _tune_c_and_confirm(
            build_surf(npz, p_ref, tr["idx"][vis_tr]), tr["corr3"][vis_tr],
            build_surf(npz, p_ref, tu["idx"][vis_tu]), tu["corr3"][vis_tu],
            build_surf(npz, p_ref, cf["idx"][vis_cf]), cf["corr3"][vis_cf],
            3, cf["cl_unit"][vis_cf], rows_cf=rows_vis_cf,
        )
        out_tasks["v02_ref_Sensor_L14Q_L15Q_bin_role_swap"] = _tune_c_and_confirm(
            build_surf(npz, p_ref, tr["idx"][bs_tr]), tr["binswap"][bs_tr],
            build_surf(npz, p_ref, tu["idx"][bs_tu]), tu["binswap"][bs_tu],
            build_surf(npz, p_ref, cf["idx"][bs_cf]), cf["binswap"][bs_cf],
            2, cf["cl_unit"][bs_cf], rows_cf=rows_bs_cf,
        )

    res = {
        "task": "confirm",
        "selected": {
            "surface": surface,
            "binding_mode": binding_mode,
            "binding_pair": binding_pair,
            "binding_arch": binding_arch,
        },
        "tasks": out_tasks,
        "memory": mem_snapshot(),
    }
    out_json.write_text(json.dumps(res, indent=2), encoding="utf-8")
    return res


def main() -> None:
    setup_worker()
    ap = argparse.ArgumentParser()
    ap.add_argument("--mode", required=True, choices=["nc07", "surface_tune", "pairwise_tune", "confirm"])
    ap.add_argument("--surface", default="Sensor_L14O_L15Q")
    ap.add_argument("--pair-name", default="Pair_L14O_L15Q")
    ap.add_argument("--binding-mode", default="surface_concat")
    ap.add_argument("--binding-pair", default="Pair_L14O_L15Q")
    ap.add_argument("--binding-arch", default="lin")
    ap.add_argument("--out-json", required=True)
    args = ap.parse_args()

    out_p = pathlib.Path(args.out_json)
    out_p.parent.mkdir(parents=True, exist_ok=True)
    if args.mode == "nc07":
        run_nc07(out_p)
    elif args.mode == "surface_tune":
        run_surface_tune(args.surface, out_p)
    elif args.mode == "pairwise_tune":
        run_pairwise_tune(args.pair_name, out_p)
    elif args.mode == "confirm":
        run_confirm(args.surface, args.binding_mode, args.binding_pair, args.binding_arch, out_p)


if __name__ == "__main__":
    main()
