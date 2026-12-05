"""FPI-00 Stage 0A.2 Observer Qualification, NC-06/NC-07 Controls, Referential Correspondence & Selection.
Strictly CPU-only (CUDA_VISIBLE_DEVICES="-1", threads=2, BelowNormal 0x4000). Zero adaptive/baseline training.
"""
from __future__ import annotations

import datetime as dt
import hashlib
import json
import math
import os
import pathlib
import random
import sys
import time
from collections import Counter, defaultdict

sys.dont_write_bytecode = True

os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
os.environ["OMP_NUM_THREADS"] = "2"
os.environ["MKL_NUM_THREADS"] = "2"

import numpy as np
import torch
import torch.nn as nn
import torch.nn.functional as F

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import fpi_v02_world as fw  # noqa: E402

FPI_V02_ROOT = fw.FPI_V02_ROOT
FPI_RUN_ROOT = fw.FPI_RUN_ROOT

ATOMIC_NAMES = ("M_final", "F_final", "L14F", "L14Q", "L15F", "L15Q")
CANDIDATE_SPECS = [
    ("Sensor_M_final", ("M_final",), 1.0, False),
    ("Sensor_F_final", ("F_final",), 1.0, False),
    ("Sensor_L14F", ("L14F",), 1.0, False),
    ("Sensor_L14Q", ("L14Q",), 1.0, False),
    ("Sensor_L15F", ("L15F",), 1.0, False),
    ("Sensor_L15Q", ("L15Q",), 1.0, False),
    ("Sensor_MF_final", ("M_final", "F_final"), 1.0, False),
    ("Sensor_L14F_L15Q", ("L14F", "L15Q"), 1.0, False),
    ("Sensor_L15F_L15Q", ("L15F", "L15Q"), 1.0, False),
    ("Sensor_L14Q_L15Q", ("L14Q", "L15Q"), 1.0, False),
]
DUP_CONTROL_SPECS = [
    ("Control_MM_final", ("M_final", "M_final"), 1.0, True),
    ("Control_FF_final", ("F_final", "F_final"), 1.0, True),
    ("Control_L14F_L14F", ("L14F", "L14F"), 1.0, True),
    ("Control_L14Q_L14Q", ("L14Q", "L14Q"), 1.0, True),
    ("Control_L15F_L15F", ("L15F", "L15F"), 1.0, True),
    ("Control_L15Q_L15Q", ("L15Q", "L15Q"), 1.0, True),
]


def build_surface_matrix(npz, parts: tuple[str, ...], idxs: np.ndarray) -> np.ndarray:
    if len(parts) == 1:
        return npz[parts[0]][idxs].astype(np.float64)
    return np.concatenate([npz[p][idxs] for p in parts], axis=1).astype(np.float64)


def _dedup_weighted(Xs: np.ndarray, y: np.ndarray):
    groups = {}
    for i in range(len(y)):
        k = (Xs[i].tobytes(), int(y[i]))
        if k in groups:
            groups[k][2] += 1.0
        else:
            groups[k] = [Xs[i], int(y[i]), 1.0]
    vals = list(groups.values())
    Xu = np.stack([v[0] for v in vals], axis=0)
    yu = np.array([v[1] for v in vals], dtype=np.int64)
    mu = np.array([v[2] for v in vals], dtype=np.float64)
    return Xu, yu, mu


def fit_lbfgs_linear(X_train: np.ndarray, y_train: np.ndarray, n_classes: int, c_reg: float = 1.0,
                     *, mean: np.ndarray | None = None, std: np.ndarray | None = None,
                     extra_scale: float = 1.0):
    X_raw = np.asarray(X_train, dtype=np.float64)
    y = np.asarray(y_train, dtype=np.int64)
    n_samples, n_features = X_raw.shape
    if mean is None:
        mean = X_raw.mean(axis=0)
    if std is None:
        std = np.maximum(X_raw.std(axis=0), 1e-5)
    Xs = ((X_raw - mean) / std) * extra_scale

    Xu, yu, mu = _dedup_weighted(Xs, y)
    xx = torch.as_tensor(Xu, dtype=torch.float64)
    yy = torch.as_tensor(yu, dtype=torch.long)
    counts = np.bincount(y, minlength=n_classes)
    cw_np = np.where(counts > 0, n_samples / (n_classes * np.maximum(counts, 1)), 0.0)
    sw = torch.as_tensor(cw_np[yu] * mu, dtype=torch.float64)
    sw_sum = sw.sum()

    lam = 1.0 / (c_reg * n_samples)
    alpha_w = sw / sw_sum
    Y_oh = F.one_hot(yy, n_classes).to(torch.float64)

    U_mat, S_vec, Vt_mat = torch.linalg.svd(xx, full_matrices=False)
    smax = float(S_vec.max()) if S_vec.numel() else 0.0
    if smax > 0.0:
        keep = S_vec > 1e-12 * smax
        K = U_mat[:, keep] * S_vec[keep]
        Vt = Vt_mat[keep, :]
    else:
        K = torch.zeros((xx.shape[0], 1), dtype=torch.float64)
        Vt = torch.zeros((1, n_features), dtype=torch.float64)

    r_dim = K.shape[1]
    A = torch.zeros((n_classes, r_dim), dtype=torch.float64)
    bt = torch.zeros(n_classes, dtype=torch.float64)

    def _loss(At, b_vec):
        lg = K @ At.t() + b_vec
        ce = (alpha_w * F.cross_entropy(lg, yy, reduction="none")).sum()
        return ce + 0.5 * lam * At.square().sum()

    for _ in range(25):
        lg = K @ A.t() + bt
        P = torch.softmax(lg, dim=1)
        R = alpha_w[:, None] * (P - Y_oh)
        gA = R.t() @ K + lam * A
        gb = R.sum(dim=0)
        gnorm = float(torch.sqrt(gA.square().sum() + gb.square().sum()))
        if gnorm < 1e-13:
            break

        def hv(vA, vb):
            z = K @ vA.t() + vb
            pz = (P * z).sum(dim=1, keepdim=True)
            hz = alpha_w[:, None] * (P * (z - pz))
            return hz.t() @ K + lam * vA, hz.sum(dim=0)

        dA = torch.zeros_like(A)
        db = torch.zeros_like(bt)
        rA, rb = -gA, -gb
        pA, pb = rA.clone(), rb.clone()
        rsold = rA.square().sum() + rb.square().sum()
        for _cg in range(min(200, r_dim * n_classes + 20)):
            hA, hb = hv(pA, pb)
            denom = (pA * hA).sum() + (pb * hb).sum()
            if denom <= 1e-30:
                break
            a = rsold / denom
            dA = dA + a * pA
            db = db + a * pb
            rA = rA - a * hA
            rb = rb - a * hb
            rsnew = rA.square().sum() + rb.square().sum()
            if rsnew < 1e-30:
                break
            pA = rA + (rsnew / rsold) * pA
            pb = rb + (rsnew / rsold) * pb
            rsold = rsnew

        base_l = _loss(A, bt)
        step = 1.0
        for _ls in range(12):
            if _loss(A + step * dA, bt + step * db) <= base_l:
                break
            step *= 0.5
        A = A + step * dA
        bt = bt + step * db

    wt = (A @ Vt).numpy().copy()
    return {"mean": mean, "std": std, "extra_scale": extra_scale,
            "w": wt, "b": bt.numpy().copy(),
            "n_classes": n_classes, "c_reg": c_reg}


def eval_linear(probe: dict, X: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    Xs = ((np.asarray(X, dtype=np.float64) - probe["mean"]) / probe["std"]) * probe["extra_scale"]
    logits = Xs @ probe["w"].T + probe["b"]
    sh = logits - logits.max(axis=1, keepdims=True)
    ex = np.exp(sh)
    probs = ex / ex.sum(axis=1, keepdims=True)
    return logits, probs


def fit_mlp_probe(X_train: np.ndarray, y_train: np.ndarray, n_classes: int,
                  *, mean: np.ndarray, std: np.ndarray, seed: int = 20261202):
    torch.manual_seed(seed)
    Xs = ((np.asarray(X_train, dtype=np.float64) - mean) / std)
    Xu, yu, mu = _dedup_weighted(Xs, y_train)
    xx = torch.from_numpy(Xu.astype(np.float32))
    yy = torch.as_tensor(yu, dtype=torch.long)
    counts = np.bincount(y_train, minlength=n_classes)
    cw_np = np.where(counts > 0, len(y_train) / (n_classes * np.maximum(counts, 1)), 0.0)
    sw = torch.from_numpy((cw_np[yu] * mu).astype(np.float32))
    sw_sum = sw.sum()

    net = nn.Sequential(nn.Linear(Xs.shape[1], 128), nn.ReLU(), nn.Linear(128, n_classes))
    opt = torch.optim.AdamW(net.parameters(), lr=1e-3, weight_decay=1e-2)
    net.train()
    for _ in range(150):
        opt.zero_grad(set_to_none=True)
        logits = net(xx)
        loss = (sw * F.cross_entropy(logits, yy, reduction="none")).sum() / sw_sum
        loss.backward()
        opt.step()
    net.eval()
    return {"mean": mean, "std": std, "net": net, "n_classes": n_classes}


def eval_mlp(probe: dict, X: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    Xs = ((np.asarray(X, dtype=np.float64) - probe["mean"]) / probe["std"]).astype(np.float32)
    with torch.no_grad():
        logits = probe["net"](torch.from_numpy(Xs)).numpy().astype(np.float64)
    sh = logits - logits.max(axis=1, keepdims=True)
    ex = np.exp(sh)
    probs = ex / ex.sum(axis=1, keepdims=True)
    return logits, probs


def compute_tie_aware_metrics(y_true: np.ndarray, logits: np.ndarray, probs: np.ndarray, n_classes: int) -> dict:
    y = np.asarray(y_true, dtype=np.int64)
    n = len(y)
    # Strict tie detection (exact float match OR probability spread between top-2 < 1e-9)
    sorted_p = np.sort(probs, axis=1)
    tied_mask = (sorted_p[:, -1] - sorted_p[:, -2]) < 1e-9
    fc_preds = logits.argmax(axis=1)
    strict_preds = np.where(tied_mask, -1, fc_preds)

    def _ba(preds, allow_missing=False):
        recalls = []
        for c in range(n_classes):
            m = (y == c)
            if m.sum() == 0:
                continue
            hit = np.sum((preds[m] == c)) if not allow_missing else np.sum((preds[m] == c))
            recalls.append(float(hit / m.sum()))
        return float(np.mean(recalls)) if recalls else 0.0

    fc_acc = float(np.mean(fc_preds == y))
    fc_ba = _ba(fc_preds)
    strict_acc = float(np.mean(strict_preds == y))
    strict_ba = _ba(strict_preds, allow_missing=True)
    tie_rate = float(np.mean(tied_mask))
    ll = float(np.mean(-np.log(np.maximum(probs[np.arange(n), y], 1e-12))))
    # Multiclass Brier
    oh = np.eye(n_classes, dtype=np.float64)[y]
    brier = float(np.mean(np.sum((probs - oh) ** 2, axis=1)))
    # 10-bin ECE on top confidence
    conf = probs.max(axis=1)
    cor = (strict_preds == y).astype(np.float64)
    ece = 0.0
    for bi in range(10):
        lo, hi = bi * 0.1, (bi + 1) * 0.1
        in_b = (conf >= lo) & (conf <= hi if bi == 9 else conf < hi)
        if in_b.any():
            ece += (in_b.sum() / n) * abs(cor[in_b].mean() - conf[in_b].mean())

    cls_bal = {str(c): int(np.sum(y == c)) for c in range(n_classes)}
    return {
        "n": int(n),
        "forced_choice_acc": round(fc_acc, 6),
        "forced_choice_ba": round(fc_ba, 6),
        "strict_tie_aware_acc": round(strict_acc, 6),
        "strict_tie_aware_ba": round(strict_ba, 6),
        "tie_rate": round(tie_rate, 6),
        "unknown_rate": round(tie_rate, 6),
        "log_loss": round(ll, 6),
        "brier": round(brier, 6),
        "ece_10bin": round(float(ece), 6),
        "class_balance": cls_bal,
    }


def cluster_bootstrap_ba(y_true: np.ndarray, preds: np.ndarray, clusters: np.ndarray, n_classes: int, B: int = 1000) -> dict:
    uniq_cl = np.unique(clusters)
    k = len(uniq_cl)
    cl_rows = [np.where(clusters == c)[0] for c in uniq_cl]
    rng = random.Random(20261202)
    boots = []
    for _ in range(B):
        chosen = [cl_rows[rng.randrange(k)] for _ in range(k)]
        idx = np.concatenate(chosen)
        yt = y_true[idx]
        yp = preds[idx]
        recs = [float(np.mean(yp[yt == c] == c)) for c in range(n_classes) if np.any(yt == c)]
        boots.append(float(np.mean(recs)) if recs else 0.0)
    return {
        "n_clusters": int(k),
        "ci95_lo": round(float(np.percentile(boots, 2.5)), 6),
        "ci95_hi": round(float(np.percentile(boots, 97.5)), 6),
    }


def build_within_split_pairs(rows: list[dict], seed: int, n_pairs: int = 1200) -> dict:
    """Build balanced pairs (x_i, x_j) using unique cache rows within one split for referential identity."""
    # Deduplicate by cache_idx preserving first metadata occurrence per unique event
    seen = {}
    for r in rows:
        if r["cohort"] == "G4":
            seen.setdefault(r["cache_idx"], r)
    uniq = list(seen.values())
    rng = random.Random(seed)
    all_pairs = []
    # Build stratified pool of same-key, same-ctx-diff-ent, diff-ctx-same-ent, diff-both
    same_key, same_ctx, same_ent, diff_all = [], [], [], []
    for i in range(len(uniq)):
        for j in range(i + 1, len(uniq)):
            a, b = uniq[i], uniq[j]
            sc = (a["surface_ctx"] == b["surface_ctx"])
            se = (a["surface_ent"] == b["surface_ent"])
            sr = (a["surface_rel"] == b["surface_rel"])
            if sc and se and sr:
                same_key.append((a["cache_idx"], b["cache_idx"], 1, 1, 1, 1, a["world_seed"], a["family"]))
            elif sc and not se:
                same_ctx.append((a["cache_idx"], b["cache_idx"], 1, 0, int(sr), 0, a["world_seed"], a["family"]))
            elif not sc and se:
                same_ent.append((a["cache_idx"], b["cache_idx"], 0, 1, int(sr), 0, a["world_seed"], a["family"]))
            elif not sc and not se:
                diff_all.append((a["cache_idx"], b["cache_idx"], 0, 0, int(sr), 0, a["world_seed"], a["family"]))
    for bucket in (same_key, same_ctx, same_ent, diff_all):
        rng.shuffle(bucket)
        all_pairs.extend(bucket[: n_pairs // 4])
    rng.shuffle(all_pairs)
    arr = np.asarray(all_pairs, dtype=object)
    return {
        "idx_a": arr[:, 0].astype(np.int64),
        "idx_b": arr[:, 1].astype(np.int64),
        "same_ctx": arr[:, 2].astype(np.int64),
        "same_ent": arr[:, 3].astype(np.int64),
        "same_rel": arr[:, 4].astype(np.int64),
        "same_key": arr[:, 5].astype(np.int64),
        "cluster_seed_fam": np.array([f"{r[6]}|{r[7]}" for r in all_pairs]),
    }


def main() -> None:
    env0 = fw.enforce_cpu_priority_and_ram()
    torch.set_num_threads(2)
    t0 = time.perf_counter()
    cpu0 = time.process_time()

    fc_manifest = json.loads((FPI_V02_ROOT / "FEATURE-CACHE-MANIFEST.json").read_text(encoding="utf-8"))
    npz_path = pathlib.Path(fc_manifest["npz_path"])
    # Verify exact SHA-256 before loading
    h = hashlib.sha256()
    with npz_path.open("rb") as f:
        while chunk := f.read(1 << 22):
            h.update(chunk)
    assert h.hexdigest() == fc_manifest["npz_sha256"], "Cache SHA-256 mismatch!"
    npz = np.load(npz_path)

    cache_dir = npz_path.parent
    main_rows = [json.loads(line) for line in (cache_dir / "main_event_rows_meta.jsonl").open("r", encoding="utf-8")]
    rs_rows = [json.loads(line) for line in (cache_dir / "roleswap_rows_meta.jsonl").open("r", encoding="utf-8")]

    by_split_g4 = {s: [r for r in main_rows if r["split"] == s and r["cohort"] == "G4"] for s in ("DEV_TRAIN", "DEV_TUNE", "DEV_SENSOR_TEST")}
    by_split_g0 = {s: [r for r in main_rows if r["split"] == s and r["cohort"] == "G0"] for s in ("DEV_TRAIN", "DEV_TUNE", "DEV_SENSOR_TEST")}
    rs_by_split = {s: [r for r in rs_rows if r["split"] == s] for s in ("DEV_TRAIN", "DEV_TUNE", "DEV_SENSOR_TEST")}

    def _split_arrays(rows):
        idx = np.array([r["cache_idx"] for r in rows], dtype=np.int64)
        qidx = np.array([r["query_only_cache_idx"] for r in rows], dtype=np.int64)
        vis_mask = np.array([r["has_observation"] for r in rows], dtype=bool)
        obs_3 = np.array([0 if r["observed_answer_index"] is None else r["observed_answer_index"] for r in rows], dtype=np.int64)
        obs_4 = np.array([r["observed_or_noobs"] for r in rows], dtype=np.int64)
        rel = np.array([r["relation_id"] for r in rows], dtype=np.int64)
        mrk = np.array([r["has_marker"] for r in rows], dtype=np.int64)
        tgt = np.array([r["target_index"] for r in rows], dtype=np.int64)
        slot_ctx = np.array([r["context_id"] for r in rows], dtype=np.int64)
        slot_ent = np.array([r["entity_id"] for r in rows], dtype=np.int64)
        cl_sf = np.array([f"{r['world_seed']}|{r['family']}" for r in rows])
        cl_seed = np.array([str(r["world_seed"]) for r in rows])
        return {
            "idx": idx, "qidx": qidx, "vis_mask": vis_mask,
            "obs_3": obs_3, "obs_4": obs_4, "rel": rel, "mrk": mrk, "tgt": tgt,
            "slot_ctx": slot_ctx, "slot_ent": slot_ent,
            "cl_sf": cl_sf, "cl_seed": cl_seed, "rows": rows,
        }

    data = {s: _split_arrays(by_split_g4[s]) for s in by_split_g4}
    g0_data = {s: _split_arrays(by_split_g0[s]) for s in by_split_g0}
    pairs = {s: build_within_split_pairs(by_split_g4[s], seed=7000 + i) for i, s in enumerate(("DEV_TRAIN", "DEV_TUNE", "DEV_SENSOR_TEST"))}

    # Check counterfactual byte-identity of query_only inputs across rotations 0,1,2
    q_groups = defaultdict(set)
    q_targets = defaultdict(list)
    for split in ("DEV_TRAIN", "DEV_TUNE", "DEV_SENSOR_TEST"):
        for r in by_split_g4[split]:
            gk = (r["split"], r["world_seed"], r["family"], r["step"])
            q_groups[gk].add(r["query_only_cache_idx"])
            q_targets[gk].append(r["target_index"])
    cf_identical_triples = sum(1 for gk, idset in q_groups.items() if len(idset) == 1 and sorted(q_targets[gk]) == [0, 1, 2])
    assert cf_identical_triples == len(q_groups), f"Counterfactual query-only identity check failed: {cf_identical_triples}/{len(q_groups)}"

    ledger_entries = []
    nc07_results = {}
    nc06_results = {}
    tune_scores = {}

    def _run_probe_task(surf_name, parts, X_tr, y_tr, X_tu, y_tu, n_cls, cl_tu, is_dup=False):
        mean_tr = X_tr.mean(axis=0)
        std_tr = np.maximum(X_tr.std(axis=0), 1e-5)
        best_c, best_ba, best_lin = None, -1.0, None
        for c_base in (0.1, 1.0, 10.0):
            c_eff = (c_base / 2.0) if is_dup else c_base
            pr = fit_lbfgs_linear(X_tr, y_tr, n_cls, c_eff, mean=mean_tr, std=std_tr)
            lg, pb = eval_linear(pr, X_tu)
            m = compute_tie_aware_metrics(y_tu, lg, pb, n_cls)
            if m["forced_choice_ba"] > best_ba:
                best_ba = m["forced_choice_ba"]
                best_c = c_base
                best_lin = (pr, lg, pb, m)
        lin_pr, lin_lg, lin_pb, lin_m = best_lin
        lin_ci = cluster_bootstrap_ba(y_tu, lin_lg.argmax(axis=1), cl_tu, n_cls)
        mlp_pr = fit_mlp_probe(X_tr, y_tr, n_cls, mean=mean_tr, std=std_tr)
        mlp_lg, mlp_pb = eval_mlp(mlp_pr, X_tu)
        mlp_m = compute_tie_aware_metrics(y_tu, mlp_lg, mlp_pb, n_cls)
        mlp_ci = cluster_bootstrap_ba(y_tu, mlp_lg.argmax(axis=1), cl_tu, n_cls)
        return {
            "c_selected": best_c,
            "lin_probe": lin_pr, "lin_metrics": lin_m, "lin_ci": lin_ci,
            "mlp_probe": mlp_pr, "mlp_metrics": mlp_m, "mlp_ci": mlp_ci,
        }

    # Precompute pair differences on normalized atomic matrices to save speed
    # For each candidate sensor & control: evaluate ALL tasks on TRAIN->TUNE
    all_surfaces = CANDIDATE_SPECS + DUP_CONTROL_SPECS

    # First run NC_07 exact parity test across ALL 6 single -> duplicate-width pairs at C=1.0
    for s_name, s_parts, _, _ in CANDIDATE_SPECS[:6]:
        dup_name = [d[0] for d in DUP_CONTROL_SPECS if d[1][0] == s_parts[0]][0]
        X_tr_1 = build_surface_matrix(npz, s_parts, data["DEV_TRAIN"]["idx"])
        X_tu_1 = build_surface_matrix(npz, s_parts, data["DEV_TUNE"]["idx"])
        X_tr_2 = build_surface_matrix(npz, (s_parts[0], s_parts[0]), data["DEV_TRAIN"]["idx"])
        X_tu_2 = build_surface_matrix(npz, (s_parts[0], s_parts[0]), data["DEV_TUNE"]["idx"])
        y_tr = data["DEV_TRAIN"]["obs_4"]
        y_tu = data["DEV_TUNE"]["obs_4"]
        pr1 = fit_lbfgs_linear(X_tr_1, y_tr, 4, 1.0)
        pr2_c2 = fit_lbfgs_linear(X_tr_2, y_tr, 4, 0.5)  # 2x L2 penalty
        _, pb1 = eval_linear(pr1, X_tu_1)
        _, pb2_c2 = eval_linear(pr2_c2, X_tu_2)
        diff_c2 = float(np.max(np.abs(pb1 - pb2_c2)))

        # Also test 1/sqrt(2) post-norm scaling equivalence
        X_tr_s = (X_tr_1 - pr1["mean"]) / pr1["std"]
        X_tu_s = (X_tu_1 - pr1["mean"]) / pr1["std"]
        X_tr_sq = np.concatenate([X_tr_s, X_tr_s], axis=1) / math.sqrt(2.0)
        X_tu_sq = np.concatenate([X_tu_s, X_tu_s], axis=1) / math.sqrt(2.0)
        pr2_sq = fit_lbfgs_linear(X_tr_sq, y_tr, 4, 1.0,
                                  mean=np.zeros(4096), std=np.ones(4096))
        _, pb2_sq = eval_linear(pr2_sq, X_tu_sq)
        diff_sq = float(np.max(np.abs(pb1 - pb2_sq)))

        assert diff_c2 <= 1e-4 and diff_sq <= 1e-4, f"NC_07 fail on {s_name}: c2={diff_c2}, sq={diff_sq}"
        nc07_results[f"{s_name}_vs_{dup_name}"] = {
            "passed": True,
            "max_prob_diff_2x_L2": round(diff_c2, 9),
            "max_prob_diff_inv_sqrt2": round(diff_sq, 9),
        }

    # Evaluate every candidate & matched-width control on NC_06 + Semantic Acquisition + Referential + RoleSwap + SlotCeiling
    for surf_name, parts, _, is_dup in all_surfaces:
        # 1. NC_06 query-only leakage check
        Xq_tr = build_surface_matrix(npz, parts, data["DEV_TRAIN"]["qidx"])
        Xq_tu = build_surface_matrix(npz, parts, data["DEV_TUNE"]["qidx"])
        res_nc06 = _run_probe_task(surf_name, parts, Xq_tr, data["DEV_TRAIN"]["tgt"], Xq_tu, data["DEV_TUNE"]["tgt"], 3, data["DEV_TUNE"]["cl_sf"], is_dup=is_dup)
        nc06_pass = (res_nc06["lin_metrics"]["forced_choice_ba"] <= 0.40 and res_nc06["lin_ci"]["ci95_hi"] <= 0.45
                     and res_nc06["mlp_metrics"]["forced_choice_ba"] <= 0.40 and res_nc06["mlp_ci"]["ci95_hi"] <= 0.45)
        nc06_results[surf_name] = {
            "linear": {**res_nc06["lin_metrics"], **res_nc06["lin_ci"]},
            "mlp": {**res_nc06["mlp_metrics"], **res_nc06["mlp_ci"]},
            "passed": nc06_pass,
        }
        assert nc06_pass, f"NC_06 failed on {surf_name}: {nc06_results[surf_name]}"

        # 2. Single-event targets (TRAIN -> TUNE)
        X_tr = build_surface_matrix(npz, parts, data["DEV_TRAIN"]["idx"])
        X_tu = build_surface_matrix(npz, parts, data["DEV_TUNE"]["idx"])
        tr_vis_m, tu_vis_m = data["DEV_TRAIN"]["vis_mask"], data["DEV_TUNE"]["vis_mask"]

        t_obs3 = _run_probe_task(surf_name, parts, X_tr[tr_vis_m], data["DEV_TRAIN"]["obs_3"][tr_vis_m], X_tu[tu_vis_m], data["DEV_TUNE"]["obs_3"][tu_vis_m], 3, data["DEV_TUNE"]["cl_sf"][tu_vis_m], is_dup=is_dup)
        t_obs4 = _run_probe_task(surf_name, parts, X_tr, data["DEV_TRAIN"]["obs_4"], X_tu, data["DEV_TUNE"]["obs_4"], 4, data["DEV_TUNE"]["cl_sf"], is_dup=is_dup)
        t_vis = _run_probe_task(surf_name, parts, X_tr, tr_vis_m.astype(np.int64), X_tu, tu_vis_m.astype(np.int64), 2, data["DEV_TUNE"]["cl_sf"], is_dup=is_dup)
        t_rel = _run_probe_task(surf_name, parts, X_tr, data["DEV_TRAIN"]["rel"], X_tu, data["DEV_TUNE"]["rel"], 2, data["DEV_TUNE"]["cl_sf"], is_dup=is_dup)
        t_mrk = _run_probe_task(surf_name, parts, X_tr, data["DEV_TRAIN"]["mrk"], X_tu, data["DEV_TUNE"]["mrk"], 2, data["DEV_TUNE"]["cl_sf"], is_dup=is_dup)
        t_latent = _run_probe_task(surf_name, parts, X_tr, data["DEV_TRAIN"]["tgt"], X_tu, data["DEV_TUNE"]["tgt"], 3, data["DEV_TUNE"]["cl_sf"], is_dup=is_dup)

        # 3. Referential correspondence (squared normalized difference (z_a - z_b)^2 on unseen vocabularies!)
        mean_ev = X_tr.mean(axis=0)
        std_ev = np.maximum(X_tr.std(axis=0), 1e-5)

        def _pair_feat(sp):
            Xa = (build_surface_matrix(npz, parts, pairs[sp]["idx_a"]) - mean_ev) / std_ev
            Xb = (build_surface_matrix(npz, parts, pairs[sp]["idx_b"]) - mean_ev) / std_ev
            return (Xa - Xb) ** 2

        Xp_tr, Xp_tu = _pair_feat("DEV_TRAIN"), _pair_feat("DEV_TUNE")
        t_same_ctx = _run_probe_task(surf_name, parts, Xp_tr, pairs["DEV_TRAIN"]["same_ctx"], Xp_tu, pairs["DEV_TUNE"]["same_ctx"], 2, pairs["DEV_TUNE"]["cluster_seed_fam"], is_dup=is_dup)
        t_same_ent = _run_probe_task(surf_name, parts, Xp_tr, pairs["DEV_TRAIN"]["same_ent"], Xp_tu, pairs["DEV_TUNE"]["same_ent"], 2, pairs["DEV_TUNE"]["cluster_seed_fam"], is_dup=is_dup)
        t_same_key = _run_probe_task(surf_name, parts, Xp_tr, pairs["DEV_TRAIN"]["same_key"], Xp_tu, pairs["DEV_TUNE"]["same_key"], 2, pairs["DEV_TUNE"]["cluster_seed_fam"], is_dup=is_dup)

        # 4. Role-swap binding diagnostic (TRAIN -> TUNE)
        rs_tr_idx = np.array([r["cache_idx"] for r in rs_by_split["DEV_TRAIN"]], dtype=np.int64)
        rs_tu_idx = np.array([r["cache_idx"] for r in rs_by_split["DEV_TUNE"]], dtype=np.int64)
        rs_tr_y = np.array([r["binding_label"] for r in rs_by_split["DEV_TRAIN"]], dtype=np.int64)
        rs_tu_y = np.array([r["binding_label"] for r in rs_by_split["DEV_TUNE"]], dtype=np.int64)
        rs_tu_cl = np.array([f"{r['pair_id']}" for r in rs_by_split["DEV_TUNE"]])
        X_rs_tr = build_surface_matrix(npz, parts, rs_tr_idx)
        X_rs_tu = build_surface_matrix(npz, parts, rs_tu_idx)
        t_roleswap = _run_probe_task(surf_name, parts, X_rs_tr, rs_tr_y, X_rs_tu, rs_tu_y, 3, rs_tu_cl, is_dup=is_dup)

        # 5. Unidentifiable slot-ID ceiling controls (raw context_id / entity_id cross-split)
        t_slot_ctx = _run_probe_task(surf_name, parts, X_tr, data["DEV_TRAIN"]["slot_ctx"], X_tu, data["DEV_TUNE"]["slot_ctx"], 2, data["DEV_TUNE"]["cl_sf"], is_dup=is_dup)
        t_slot_ent = _run_probe_task(surf_name, parts, X_tr, data["DEV_TRAIN"]["slot_ent"], X_tu, data["DEV_TUNE"]["slot_ent"], 2, data["DEV_TUNE"]["cl_sf"], is_dup=is_dup)

        tune_tasks = {
            "observed_presence": t_vis,
            "observed_value": t_obs3,
            "observed_value_or_noobs": t_obs4,
            "relation_role": t_rel,
            "marker_presence": t_mrk,
            "latent_truth": t_latent,
            "same_context": t_same_ctx,
            "same_entity": t_same_ent,
            "same_address_key": t_same_key,
            "roleswap_binding": t_roleswap,
            "raw_context_slot_ceiling": t_slot_ctx,
            "raw_entity_slot_ceiling": t_slot_ent,
        }
        tune_scores[surf_name] = {
            "is_dup": is_dup,
            "parts": parts,
            "tasks": tune_tasks,
            "mean_identifiable_lin_ba": round(float(np.mean([
                t_obs3["lin_metrics"]["forced_choice_ba"],
                t_obs4["lin_metrics"]["forced_choice_ba"],
                t_rel["lin_metrics"]["forced_choice_ba"],
                t_same_ctx["lin_metrics"]["forced_choice_ba"],
                t_same_ent["lin_metrics"]["forced_choice_ba"],
                t_same_key["lin_metrics"]["forced_choice_ba"],
                t_roleswap["lin_metrics"]["forced_choice_ba"],
            ])), 6),
        }
        for tname, tobj in tune_tasks.items():
            ledger_entries.append({
                "stage": "DEV_TUNE_SELECTION",
                "surface": surf_name,
                "task": tname,
                "c_selected": tobj["c_selected"],
                "linear_ba": tobj["lin_metrics"]["forced_choice_ba"],
                "linear_strict_ba": tobj["lin_metrics"]["strict_tie_aware_ba"],
                "linear_ci": tobj["lin_ci"],
                "mlp_ba": tobj["mlp_metrics"]["forced_choice_ba"],
                "mlp_ci": tobj["mlp_ci"],
            })

    # Enforce prospective selection rule on DEV_TUNE:
    # A candidate passes semantic readiness gates if obs_value >= 0.90, rel >= 0.90, same_ctx >= 0.60, same_ent >= 0.60, same_key >= 0.60, roleswap >= 0.60
    def _gate_ok(s_name):
        t = tune_scores[s_name]["tasks"]
        return (
            t["observed_value"]["lin_metrics"]["forced_choice_ba"] >= 0.90
            and t["relation_role"]["lin_metrics"]["forced_choice_ba"] >= 0.90
            and t["same_context"]["lin_metrics"]["forced_choice_ba"] >= 0.60
            and t["same_entity"]["lin_metrics"]["forced_choice_ba"] >= 0.60
            and t["same_address_key"]["lin_metrics"]["forced_choice_ba"] >= 0.60
            and t["roleswap_binding"]["lin_metrics"]["forced_choice_ba"] >= 0.60
        )

    passing_cands = [s for s, _, _, _ in CANDIDATE_SPECS if _gate_ok(s)]
    # Check composite dominance over BOTH constituent singles AND matched-width controls
    comp_map = {
        "Sensor_MF_final": ("Sensor_M_final", "Sensor_F_final", "Control_MM_final", "Control_FF_final"),
        "Sensor_L14F_L15Q": ("Sensor_L14F", "Sensor_L15Q", "Control_L14F_L14F", "Control_L15Q_L15Q"),
        "Sensor_L15F_L15Q": ("Sensor_L15F", "Sensor_L15Q", "Control_L15F_L15F", "Control_L15Q_L15Q"),
        "Sensor_L14Q_L15Q": ("Sensor_L14Q", "Sensor_L15Q", "Control_L14Q_L14Q", "Control_L15Q_L15Q"),
    }
    eligible_winners = []
    for s_name in passing_cands:
        score_s = tune_scores[s_name]["mean_identifiable_lin_ba"]
        if s_name in comp_map:
            baselines = comp_map[s_name]
            if all(score_s > tune_scores[b]["mean_identifiable_lin_ba"] for b in baselines):
                eligible_winners.append((score_s, s_name))
        else:
            eligible_winners.append((score_s, s_name))

    eligible_winners.sort(reverse=True)
    selected_sensor = eligible_winners[0][1] if eligible_winners else None
    # Fallback best diagnostic surface ONLY if none passed (must report UNRESOLVED if selected_sensor is None!)
    fallback_best = max([s for s, _, _, _ in CANDIDATE_SPECS], key=lambda k: tune_scores[k]["mean_identifiable_lin_ba"])
    confirm_surface = selected_sensor if selected_sensor is not None else fallback_best

    # ONCE-ONLY untouched confirmation on DEV_SENSOR_TEST for confirm_surface (+ single G0 reference check)
    parts_w = tune_scores[confirm_surface]["parts"]
    tasks_w = tune_scores[confirm_surface]["tasks"]

    def _eval_once(task_key, X_te, y_te, cl_te, n_cls):
        pr_l = tasks_w[task_key]["lin_probe"]
        pr_m = tasks_w[task_key]["mlp_probe"]
        l_lg, l_pb = eval_linear(pr_l, X_te)
        m_lg, m_pb = eval_mlp(pr_m, X_te)
        return {
            "linear": {**compute_tie_aware_metrics(y_te, l_lg, l_pb, n_cls), **cluster_bootstrap_ba(y_te, l_lg.argmax(axis=1), cl_te, n_cls)},
            "mlp": {**compute_tie_aware_metrics(y_te, m_lg, m_pb, n_cls), **cluster_bootstrap_ba(y_te, m_lg.argmax(axis=1), cl_te, n_cls)},
        }

    X_tr_w = build_surface_matrix(npz, parts_w, data["DEV_TRAIN"]["idx"])
    X_te_w = build_surface_matrix(npz, parts_w, data["DEV_SENSOR_TEST"]["idx"])
    te_vis_m = data["DEV_SENSOR_TEST"]["vis_mask"]
    mean_ev_w = X_tr_w.mean(axis=0)
    std_ev_w = np.maximum(X_tr_w.std(axis=0), 1e-5)
    Xa_te = (build_surface_matrix(npz, parts_w, pairs["DEV_SENSOR_TEST"]["idx_a"]) - mean_ev_w) / std_ev_w
    Xb_te = (build_surface_matrix(npz, parts_w, pairs["DEV_SENSOR_TEST"]["idx_b"]) - mean_ev_w) / std_ev_w
    Xp_te_w = (Xa_te - Xb_te) ** 2

    rs_te_idx = np.array([r["cache_idx"] for r in rs_by_split["DEV_SENSOR_TEST"]], dtype=np.int64)
    rs_te_y = np.array([r["binding_label"] for r in rs_by_split["DEV_SENSOR_TEST"]], dtype=np.int64)
    rs_te_cl = np.array([f"{r['pair_id']}" for r in rs_by_split["DEV_SENSOR_TEST"]])
    X_rs_te_w = build_surface_matrix(npz, parts_w, rs_te_idx)

    # Also test NC_06 query-only on DEV_SENSOR_TEST for confirm_surface!
    Xq_tr_w = build_surface_matrix(npz, parts_w, data["DEV_TRAIN"]["qidx"])
    Xq_te_w = build_surface_matrix(npz, parts_w, data["DEV_SENSOR_TEST"]["qidx"])
    q_tr_norm = Xq_tr_w
    pr_q_te = _run_probe_task(confirm_surface, parts_w, Xq_tr_w, data["DEV_TRAIN"]["tgt"], Xq_te_w, data["DEV_SENSOR_TEST"]["tgt"], 3, data["DEV_SENSOR_TEST"]["cl_sf"], is_dup=False)

    test_confirmation = {
        "surface": confirm_surface,
        "selected_cleanly": selected_sensor is not None,
        "retired_after_single_eval": True,
        "nc06_query_only_test": {
            "linear": {**pr_q_te["lin_metrics"], **pr_q_te["lin_ci"]},
            "mlp": {**pr_q_te["mlp_metrics"], **pr_q_te["mlp_ci"]},
        },
        "observed_presence": _eval_once("observed_presence", X_te_w, data["DEV_SENSOR_TEST"]["vis_mask"].astype(np.int64), data["DEV_SENSOR_TEST"]["cl_sf"], 2),
        "observed_value": _eval_once("observed_value", X_te_w[te_vis_m], data["DEV_SENSOR_TEST"]["obs_3"][te_vis_m], data["DEV_SENSOR_TEST"]["cl_sf"][te_vis_m], 3),
        "observed_value_or_noobs": _eval_once("observed_value_or_noobs", X_te_w, data["DEV_SENSOR_TEST"]["obs_4"], data["DEV_SENSOR_TEST"]["cl_sf"], 4),
        "relation_role": _eval_once("relation_role", X_te_w, data["DEV_SENSOR_TEST"]["rel"], data["DEV_SENSOR_TEST"]["cl_sf"], 2),
        "marker_presence": _eval_once("marker_presence", X_te_w, data["DEV_SENSOR_TEST"]["mrk"], data["DEV_SENSOR_TEST"]["cl_sf"], 2),
        "latent_truth": _eval_once("latent_truth", X_te_w, data["DEV_SENSOR_TEST"]["tgt"], data["DEV_SENSOR_TEST"]["cl_sf"], 3),
        "same_context": _eval_once("same_context", Xp_te_w, pairs["DEV_SENSOR_TEST"]["same_ctx"], pairs["DEV_SENSOR_TEST"]["cluster_seed_fam"], 2),
        "same_entity": _eval_once("same_entity", Xp_te_w, pairs["DEV_SENSOR_TEST"]["same_ent"], pairs["DEV_SENSOR_TEST"]["cluster_seed_fam"], 2),
        "same_address_key": _eval_once("same_address_key", Xp_te_w, pairs["DEV_SENSOR_TEST"]["same_key"], pairs["DEV_SENSOR_TEST"]["cluster_seed_fam"], 2),
        "roleswap_binding": _eval_once("roleswap_binding", X_rs_te_w, rs_te_y, rs_te_cl, 3),
        "raw_context_slot_ceiling": _eval_once("raw_context_slot_ceiling", X_te_w, data["DEV_SENSOR_TEST"]["slot_ctx"], data["DEV_SENSOR_TEST"]["cl_sf"], 2),
        "raw_entity_slot_ceiling": _eval_once("raw_entity_slot_ceiling", X_te_w, data["DEV_SENSOR_TEST"]["slot_ent"], data["DEV_SENSOR_TEST"]["cl_sf"], 2),
    }

    # Evaluate historical G0 slice on DEV_SENSOR_TEST G0 too (256 rows) for historical comparison
    X_g0_te = build_surface_matrix(npz, parts_w, g0_data["DEV_SENSOR_TEST"]["idx"])
    g0_vis_m = g0_data["DEV_SENSOR_TEST"]["vis_mask"]
    test_confirmation["g0_historical_reference"] = {
        "observed_value": _eval_once("observed_value", X_g0_te[g0_vis_m], g0_data["DEV_SENSOR_TEST"]["obs_3"][g0_vis_m], g0_data["DEV_SENSOR_TEST"]["cl_sf"][g0_vis_m], 3),
        "observed_value_or_noobs": _eval_once("observed_value_or_noobs", X_g0_te, g0_data["DEV_SENSOR_TEST"]["obs_4"], g0_data["DEV_SENSOR_TEST"]["cl_sf"], 4),
    }

    # Check if DEV_SENSOR_TEST meets confirmation gates
    confirm_gates_ok = (
        selected_sensor is not None
        and test_confirmation["nc06_query_only_test"]["linear"]["forced_choice_ba"] <= 0.40
        and test_confirmation["nc06_query_only_test"]["mlp"]["forced_choice_ba"] <= 0.40
        and test_confirmation["observed_value"]["linear"]["forced_choice_ba"] >= 0.90
        and test_confirmation["relation_role"]["linear"]["forced_choice_ba"] >= 0.90
        and test_confirmation["same_context"]["linear"]["forced_choice_ba"] >= 0.60
        and test_confirmation["same_entity"]["linear"]["forced_choice_ba"] >= 0.60
        and test_confirmation["same_address_key"]["linear"]["forced_choice_ba"] >= 0.60
        and test_confirmation["roleswap_binding"]["linear"]["forced_choice_ba"] >= 0.60
    )

    # Save ledger & JSON summaries for deliverable generation
    with (FPI_V02_ROOT / "SENSOR-TRAINING-AND-SELECTION-LEDGER.jsonl").open("w", encoding="utf-8") as f:
        for row in ledger_entries:
            f.write(json.dumps(row) + "\n")

    eval_summary = {
        "timestamp_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
        "cf_identical_triples_verified": f"{cf_identical_triples}/{len(q_groups)}",
        "nc07_parity_results": nc07_results,
        "nc06_tune_results": nc06_results,
        "tune_surface_summary": {
            s: {
                "mean_identifiable_lin_ba": tune_scores[s]["mean_identifiable_lin_ba"],
                "gate_ok": _gate_ok(s),
                "tasks": {
                    tk: {
                        "c_selected": tv["c_selected"],
                        "lin_ba": tv["lin_metrics"]["forced_choice_ba"],
                        "lin_strict_ba": tv["lin_metrics"]["strict_tie_aware_ba"],
                        "lin_ci": tv["lin_ci"],
                        "mlp_ba": tv["mlp_metrics"]["forced_choice_ba"],
                        "mlp_ci": tv["mlp_ci"],
                    }
                    for tk, tv in tune_scores[s]["tasks"].items()
                },
            }
            for s in tune_scores
        },
        "passing_tune_candidates": passing_cands,
        "selected_sensor": selected_sensor,
        "confirm_surface_evaluated": confirm_surface,
        "confirm_gates_ok": confirm_gates_ok,
        "sensor_test_confirmation": test_confirmation,
    }
    (FPI_RUN_ROOT / "stage0a2_eval_summary.json").write_text(json.dumps(eval_summary, indent=2) + "\n", encoding="utf-8")

    env1 = fw.enforce_cpu_priority_and_ram()
    inc_rss = round(max(0.0, env1["peak_rss_mib"] - env0["rss_mib"]), 2)
    res_rec = {
        "timestamp_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
        "stage": "Stage_0A_2_Probe_Eval",
        "task": "cpu_probes_nc06_nc07_selection_confirm",
        "wall_s": round(time.perf_counter() - t0, 3),
        "cpu_s": round(time.process_time() - cpu0, 3),
        "priority_hex": env1["priority_hex"],
        "threads": 2,
        "cuda_initialized": False,
        "start_rss_mib": env0["rss_mib"],
        "peak_rss_mib": env1["peak_rss_mib"],
        "incremental_peak_rss_mib": inc_rss,
        "host_avail_mib": env1["host_avail_ram_mib"],
    }
    for path in (FPI_RUN_ROOT / "RESOURCE-LEDGER.jsonl", FPI_V02_ROOT / "RESOURCE-LEDGER.jsonl"):
        with path.open("a", encoding="utf-8") as f:
            f.write(json.dumps(res_rec) + "\n")

    print(
        f"SENSOR_EVAL PASS | nc07_all_ok={all(v['passed'] for v in nc07_results.values())} | "
        f"passing_tune={passing_cands} | selected={selected_sensor} | confirm_ok={confirm_gates_ok} | "
        f"cpu_s={res_rec['cpu_s']} | inc_rss_mib={inc_rss}"
    )


if __name__ == "__main__":
    main()
