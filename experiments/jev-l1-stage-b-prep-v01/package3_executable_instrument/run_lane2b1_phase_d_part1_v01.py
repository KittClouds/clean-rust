"""LANE-2B-1 (FORGE-JEV-01) Phase D Part 1: Symmetric Fold A/B Calibration, BBT-3
Scale-Invariant Decision Fidelity & Ridge-Lambda Sensitivity on 64 Dev Histories.

Strictly uses the 64 already-revealed dev histories and public dev features (`640` items).
Zero held-out checkpoints (`128`) or R3 eval items are ever touched.
Soft-posterior fine-tuning comparators (FT-MLP0-LoRA8, FT-FullHead) require
`dev-panel-targets-v01.jsonl` (Part 2 once Admin/Custody grants ReadOnly access).
"""
from __future__ import annotations

import hashlib
import json
import pathlib
import sys
import time
from datetime import datetime, timezone
from typing import Any

import numpy as np
import torch

HERE = pathlib.Path(__file__).resolve().parent
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))

import run_stage_b_native_v01 as v1
import stage_b_instrument_v02 as inst
import stage_b_analyze_and_replay_v02 as ana

PKG1_PATH = pathlib.Path(
    r"C:\code land\clean-rust\experiments\jev-l1-stage-b-prep-v01\package1_checkpoint_identity\stage-b-checkpoint-and-backbone-binding-v01.json"
)
DEV_PUBLIC_DIR = pathlib.Path(r"D:\kammi-stageb-flight-v05-attempt03\public\dev")
OUT_DIR = pathlib.Path(r"D:\kammi-preservation\jev-l1-stage-b-v03\lane-2b-1-phase-d1-v01")

ARMS: tuple[str, ...] = (
    "Unmodified-HALF",
    "Oracle-ONE_X",
    "R1-weightSVD-k2",
    "R1-preU-k4",
    "R1-preU-k8",
    "R1-preU-k8-lam1e3",
    "R1-preU-k8-lam1e1",
    "R1-randSubspace-k8",
    "R2-TopDonor-k4",
    "R2-TopDonor-k8",
    "R2-TopDonor-k8-lam1e3",
    "R2-TopDonor-k8-lam1e1",
    "R2-randOrth-k8",
    "R2-negSign-k8",
    "R2-hh-ridge-k8",
    "R2-Cyclic-k4",
    "R2-Cyclic-k8",
    "R2-Cyclic-randOrth-k8",
)


def sha_file(path: pathlib.Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def feats_and_pre(head: inst.InstrumentedCompatibilityHead, s_t: torch.Tensor, c_t: torch.Tensor) -> tuple[torch.Tensor, torch.Tensor]:
    sp = head.state_projection(s_t).unsqueeze(1).expand(-1, 4, -1)
    cp = head.candidate_projection(c_t)
    feats = torch.cat((sp, cp, sp * cp, (sp - cp).abs()), dim=-1)
    pre = head.mlp[0](feats)
    return feats, pre


def fit_procrustes(src: np.ndarray, dst: np.ndarray) -> np.ndarray:
    m = dst.T @ src
    u, _, vt = np.linalg.svd(m, full_matrices=False)
    return u @ vt


def fit_ridge_map(src: np.ndarray, dst: np.ndarray, lam: float = 1e-1) -> np.ndarray:
    xtx = src.T @ src + lam * np.eye(128, dtype=np.float64)
    return np.linalg.solve(xtx, src.T @ dst).T


def compute_bbt3_metrics(logits_320: np.ndarray, o_idx: np.ndarray, n_idx: np.ndarray) -> dict[str, float]:
    """Scale-invariant and raw metrics from [320, 2, 4] logits."""
    l64 = logits_320.astype(np.float64)
    idx = np.arange(len(o_idx))
    d_anc = l64[idx, 0, n_idx] - l64[idx, 0, o_idx]  # lower at anchor -> old > new
    d_fact = l64[idx, 1, n_idx] - l64[idx, 1, o_idx]  # higher at fact -> new > old
    s_raw = float(np.mean(d_fact - d_anc))

    # Centered per-query RMS (temperature/gain scale of softmax) and raw RMS
    l_cent = l64 - l64.mean(axis=-1, keepdims=True)
    rms_cent = float(np.sqrt(np.mean(l_cent * l_cent)))
    rms_raw = float(np.sqrt(np.mean(l64 * l64)))
    s_norm = s_raw / max(rms_cent, 1e-12)

    # Pairwise contrast accuracy: d_fact > d_anc
    contrast_acc = float(np.mean(d_fact > d_anc))

    # Binary role winner accuracy across both views: (d_anc < 0) & (d_fact > 0) pooled
    binary_role_acc = 0.5 * (float(np.mean(d_anc < 0.0)) + float(np.mean(d_fact > 0.0)))

    # 4-way argmax accuracy (old at anchor, new at fact)
    argmax_4way_acc = 0.5 * (
        float(np.mean(np.argmax(l64[:, 0, :], axis=-1) == o_idx))
        + float(np.mean(np.argmax(l64[:, 1, :], axis=-1) == n_idx))
    )

    # Unpaired Mann-Whitney AUROC separating {d_fact} from {d_anc} via rank sum
    n_p = len(d_fact)
    combined = np.concatenate([d_fact, d_anc])
    # scipy-free exact tied rank computation
    order = np.argsort(combined, kind="mergesort")
    ranks = np.empty_like(combined, dtype=np.float64)
    sorted_vals = combined[order]
    i = 0
    while i < len(sorted_vals):
        j = i + 1
        while j < len(sorted_vals) and sorted_vals[j] == sorted_vals[i]:
            j += 1
        avg_rank = 0.5 * (i + j - 1) + 1.0
        ranks[order[i:j]] = avg_rank
        i = j
    r_fact = float(np.sum(ranks[:n_p]))
    u_stat = r_fact - n_p * (n_p + 1) / 2.0
    contrast_auroc = u_stat / float(n_p * n_p)

    return {
        "S_raw": s_raw,
        "rms_cent": rms_cent,
        "rms_raw": rms_raw,
        "S_norm": s_norm,
        "contrast_acc": contrast_acc,
        "contrast_auroc": contrast_auroc,
        "binary_role_acc": binary_role_acc,
        "argmax_4way_acc": argmax_4way_acc,
    }


def summarize(vals: list[float]) -> dict[str, Any]:
    arr = np.asarray(vals, dtype=np.float64)
    ci = ana.exact_order_statistic_interval(vals, confidence=0.95)
    return {
        "n": int(arr.size),
        "median": float(np.median(arr)),
        "mean": float(np.mean(arr)),
        "p10": float(np.quantile(arr, 0.10)),
        "p90": float(np.quantile(arr, 0.90)),
        "min": float(np.min(arr)),
        "max": float(np.max(arr)),
        "ci95_lower": ci["lower"],
        "ci95_upper": ci["upper"],
        "pos_frac": float(np.mean(arr > 0.0)),
    }


def run_fold(
    fold_name: str,
    src_idx: np.ndarray,
    te_idx: np.ndarray,
    state_np: np.ndarray,
    cand_np: np.ndarray,
    old_idx: np.ndarray,
    new_idx: np.ndarray,
    histories: list[dict[str, Any]],
    device: torch.device,
    rng: np.random.Generator,
) -> dict[str, Any]:
    s_src = torch.from_numpy(state_np[src_idx].reshape(640, 2048)).to(device=device, dtype=torch.float32)
    c_src = torch.from_numpy(np.repeat(cand_np[src_idx, None, :, :], 2, axis=1).reshape(640, 4, 2048)).to(device=device, dtype=torch.float32)
    s_te = torch.from_numpy(state_np[te_idx].reshape(640, 2048)).to(device=device, dtype=torch.float32)
    c_te = torch.from_numpy(np.repeat(cand_np[te_idx, None, :, :], 2, axis=1).reshape(640, 4, 2048)).to(device=device, dtype=torch.float32)
    o_src, n_src = old_idx[src_idx], new_idx[src_idx]
    o_te, n_te = old_idx[te_idx], new_idx[te_idx]

    head_1x = inst.InstrumentedCompatibilityHead().to(device).eval()
    head_hf = inst.InstrumentedCompatibilityHead().to(device).eval()
    head_edit = inst.InstrumentedCompatibilityHead().to(device).eval()

    # Load all 64 histories for this fold
    cache: list[dict[str, Any]] = []
    if device.type == "cuda":
        torch.cuda.reset_peak_memory_stats(device)

    with torch.no_grad():
        for hrow in histories:
            seed = int(hrow["seed"])
            m1, mh = hrow["checkpoints_step120"]["ONE_X"], hrow["checkpoints_step120"]["HALF"]
            sd1 = v1.load_verified_r3_step120_checkpoint(pathlib.Path(m1["absolute_path"]), m1["sha256"], seed, "ONE_X")
            sdh = v1.load_verified_r3_step120_checkpoint(pathlib.Path(mh["absolute_path"]), mh["sha256"], seed, "HALF")
            head_1x.load_state_dict(sd1, strict=True)
            head_hf.load_state_dict(sdh, strict=True)

            l1_src = head_1x(s_src, c_src).cpu().numpy().reshape(320, 2, 4)
            lh_src = head_hf(s_src, c_src).cpu().numpy().reshape(320, 2, 4)
            l1_te = head_1x(s_te, c_te).cpu().numpy().reshape(320, 2, 4)
            lh_te = head_hf(s_te, c_te).cpu().numpy().reshape(320, 2, 4)

            m1_src = compute_bbt3_metrics(l1_src, o_src, n_src)
            mh_src = compute_bbt3_metrics(lh_src, o_src, n_src)
            m1_te = compute_bbt3_metrics(l1_te, o_te, n_te)
            mh_te = compute_bbt3_metrics(lh_te, o_te, n_te)

            _, u1_src_t = feats_and_pre(head_1x, s_src, c_src)
            fh_src_t, uh_src_t = feats_and_pre(head_hf, s_src, c_src)
            u1_src = u1_src_t.reshape(-1, 128).cpu().numpy().astype(np.float64)
            uh_src = uh_src_t.reshape(-1, 128).cpu().numpy().astype(np.float64)
            du_src = u1_src - uh_src
            _, _, vt_u = np.linalg.svd(du_src, full_matrices=False)

            X_src = np.concatenate([fh_src_t.reshape(-1, 512).cpu().numpy().astype(np.float64), np.ones((2560, 1))], axis=1)
            xtx = X_src.T @ X_src
            solvers = {}
            for lval in (1e-3, 1e-2, 1e-1):
                reg = lval * np.eye(513, dtype=np.float64)
                reg[-1, -1] = 0.0
                solvers[lval] = np.linalg.solve(xtx + reg, X_src.T)

            w0_norm = float(np.linalg.norm(sdh["mlp.0.weight"].numpy().astype(np.float64)))
            cache.append({
                "seed": seed,
                "sd1": sd1,
                "sdh": sdh,
                "m1_src": m1_src,
                "mh_src": mh_src,
                "m1_te": m1_te,
                "mh_te": mh_te,
                "denom_src": m1_src["S_raw"] - mh_src["S_raw"],
                "denom_te": m1_te["S_raw"] - mh_te["S_raw"],
                "u1_src": u1_src,
                "uh_src": uh_src,
                "du_src": du_src,
                "vt_u": vt_u,
                "solvers": solvers,
                "w0_norm": w0_norm,
            })

    best_don_idx = int(np.argmax([c["denom_src"] for c in cache]))
    elig_src_sorted = sorted([i for i, c in enumerate(cache) if c["denom_src"] >= 0.040], key=lambda idx: cache[idx]["seed"])
    cyc_donor_for = {
        elig_src_sorted[p]: elig_src_sorted[(p + 1) % len(elig_src_sorted)]
        for p in range(len(elig_src_sorted))
    }

    def compile_and_eval(rec_idx: int, Y_delta: np.ndarray, lam: float) -> dict[str, Any]:
        rec = cache[rec_idx]
        t_c0 = time.perf_counter()
        theta = rec["solvers"][lam] @ Y_delta  # [513, 128]
        dW = torch.from_numpy(theta[:-1].T.astype(np.float32))
        db = torch.from_numpy(theta[-1].astype(np.float32))
        sd_new = {k: v.clone() for k, v in rec["sdh"].items()}
        sd_new["mlp.0.weight"] = sd_new["mlp.0.weight"] + dW
        sd_new["mlp.0.bias"] = sd_new["mlp.0.bias"] + db
        compile_ms = (time.perf_counter() - t_c0) * 1000.0
        w0_rel_delta = float(np.linalg.norm(dW.numpy().astype(np.float64)) / max(rec["w0_norm"], 1e-12))

        head_edit.load_state_dict(sd_new, strict=True)
        with torch.no_grad():
            l_te = head_edit(s_te, c_te).cpu().numpy().reshape(320, 2, 4)
            l_src = head_edit(s_src, c_src).cpu().numpy().reshape(320, 2, 4)
        return {
            "te": compute_bbt3_metrics(l_te, o_te, n_te),
            "src": compute_bbt3_metrics(l_src, o_src, n_src),
            "compile_ms": compile_ms,
            "w0_rel_delta": w0_rel_delta,
        }

    def delta_row(res_metrics: dict[str, Any], rec: dict[str, Any]) -> dict[str, float]:
        te = res_metrics["te"]
        src = res_metrics["src"]
        base_te = rec["mh_te"]
        base_src = rec["mh_src"]
        return {
            "te_gain_raw": te["S_raw"] - base_te["S_raw"],
            "te_gain_norm": te["S_norm"] - base_te["S_norm"],
            "te_contrast_acc_delta": te["contrast_acc"] - base_te["contrast_acc"],
            "te_auroc_delta": te["contrast_auroc"] - base_te["contrast_auroc"],
            "te_role_acc_delta": te["binary_role_acc"] - base_te["binary_role_acc"],
            "te_4way_acc_delta": te["argmax_4way_acc"] - base_te["argmax_4way_acc"],
            "logit_rms_ratio": te["rms_cent"] / max(base_te["rms_cent"], 1e-12),
            "fit_gain_raw": src["S_raw"] - base_src["S_raw"],
            "fit_gain_norm": src["S_norm"] - base_src["S_norm"],
            "fit_contrast_acc_delta": src["contrast_acc"] - base_src["contrast_acc"],
            "compile_ms": res_metrics["compile_ms"],
            "w0_rel_delta": res_metrics["w0_rel_delta"],
            "denom_te": rec["denom_te"],
            "denom_src": rec["denom_src"],
        }

    records: dict[str, list[dict[str, float]]] = {a: [] for a in ARMS}
    for j in range(64):
        rec = cache[j]
        q_rand_u, _ = np.linalg.qr(rng.standard_normal((128, 8)))
        Q_rand_o, _ = np.linalg.qr(rng.standard_normal((128, 128)))

        # Oracle-ONE_X
        records["Oracle-ONE_X"].append(
            delta_row({"te": rec["m1_te"], "src": rec["m1_src"], "compile_ms": 0.0, "w0_rel_delta": 0.0}, rec)
        )
        records["Unmodified-HALF"].append(
            delta_row({"te": rec["mh_te"], "src": rec["mh_src"], "compile_ms": 0.0, "w0_rel_delta": 0.0}, rec)
        )

        # R1-weightSVD-k2 oracle
        sd_w = {k: v.clone() for k, v in rec["sdh"].items()}
        for pname in ("state_projection.weight", "candidate_projection.weight", "mlp.0.weight"):
            dw = (rec["sd1"][pname] - rec["sdh"][pname]).numpy().astype(np.float64)
            U, S, Vt = np.linalg.svd(dw, full_matrices=False)
            sd_w[pname] = sd_w[pname] + torch.from_numpy(((U[:, :2] * S[:2]) @ Vt[:2, :]).astype(np.float32))
        sd_w["mlp.0.bias"] = rec["sd1"]["mlp.0.bias"].clone()
        head_edit.load_state_dict(sd_w, strict=True)
        with torch.no_grad():
            records["R1-weightSVD-k2"].append(
                delta_row({
                    "te": compute_bbt3_metrics(head_edit(s_te, c_te).cpu().numpy().reshape(320, 2, 4), o_te, n_te),
                    "src": compute_bbt3_metrics(head_edit(s_src, c_src).cpu().numpy().reshape(320, 2, 4), o_src, n_src),
                    "compile_ms": 1.0,
                    "w0_rel_delta": 0.0,
                }, rec)
            )

        # R1 preU variants
        du4 = (rec["du_src"] @ rec["vt_u"][:4].T) @ rec["vt_u"][:4]
        du8 = (rec["du_src"] @ rec["vt_u"][:8].T) @ rec["vt_u"][:8]
        du_r8 = (rec["du_src"] @ q_rand_u) @ q_rand_u.T
        records["R1-preU-k4"].append(delta_row(compile_and_eval(j, du4, 1e-2), rec))
        records["R1-preU-k8"].append(delta_row(compile_and_eval(j, du8, 1e-2), rec))
        records["R1-preU-k8-lam1e3"].append(delta_row(compile_and_eval(j, du8, 1e-3), rec))
        records["R1-preU-k8-lam1e1"].append(delta_row(compile_and_eval(j, du8, 1e-1), rec))
        records["R1-randSubspace-k8"].append(delta_row(compile_and_eval(j, du_r8, 1e-2), rec))

        # R2 TopDonor -> All other 63
        if j != best_don_idx:
            don = cache[best_don_idx]
            R_hh = fit_procrustes(don["uh_src"], rec["uh_src"])
            T_hh = fit_ridge_map(don["uh_src"], rec["uh_src"], lam=1e-1)
            d_du4 = (don["du_src"] @ don["vt_u"][:4].T) @ don["vt_u"][:4]
            d_du8 = (don["du_src"] @ don["vt_u"][:8].T) @ don["vt_u"][:8]

            records["R2-TopDonor-k4"].append(delta_row(compile_and_eval(j, d_du4 @ R_hh.T, 1e-2), rec))
            records["R2-TopDonor-k8"].append(delta_row(compile_and_eval(j, d_du8 @ R_hh.T, 1e-2), rec))
            records["R2-TopDonor-k8-lam1e3"].append(delta_row(compile_and_eval(j, d_du8 @ R_hh.T, 1e-3), rec))
            records["R2-TopDonor-k8-lam1e1"].append(delta_row(compile_and_eval(j, d_du8 @ R_hh.T, 1e-1), rec))
            records["R2-randOrth-k8"].append(delta_row(compile_and_eval(j, d_du8 @ Q_rand_o.T, 1e-2), rec))
            records["R2-negSign-k8"].append(delta_row(compile_and_eval(j, -(d_du8 @ R_hh.T), 1e-2), rec))
            records["R2-hh-ridge-k8"].append(delta_row(compile_and_eval(j, d_du8 @ T_hh.T, 1e-2), rec))

        # R2 Cyclic (ELIG_SRC -> ELIG_SRC)
        if j in cyc_donor_for:
            don = cache[cyc_donor_for[j]]
            R_hh = fit_procrustes(don["uh_src"], rec["uh_src"])
            d_du4 = (don["du_src"] @ don["vt_u"][:4].T) @ don["vt_u"][:4]
            d_du8 = (don["du_src"] @ don["vt_u"][:8].T) @ don["vt_u"][:8]
            records["R2-Cyclic-k4"].append(delta_row(compile_and_eval(j, d_du4 @ R_hh.T, 1e-2), rec))
            records["R2-Cyclic-k8"].append(delta_row(compile_and_eval(j, d_du8 @ R_hh.T, 1e-2), rec))
            records["R2-Cyclic-randOrth-k8"].append(delta_row(compile_and_eval(j, d_du8 @ Q_rand_o.T, 1e-2), rec))

    peak_mib = float(torch.cuda.max_memory_allocated(device) / (1024 ** 2)) if device.type == "cuda" else 0.0

    # Summaries
    arm_summaries = {}
    metrics_to_sum = [
        "te_gain_raw",
        "te_gain_norm",
        "te_contrast_acc_delta",
        "te_auroc_delta",
        "te_role_acc_delta",
        "te_4way_acc_delta",
        "logit_rms_ratio",
        "fit_gain_raw",
        "fit_gain_norm",
        "compile_ms",
        "w0_rel_delta",
    ]
    for arm, rlist in records.items():
        if not rlist:
            continue
        arm_summaries[arm] = {m: summarize([r[m] for r in rlist]) for m in metrics_to_sum}
        # Also include R1 share on ELIG_TE (denom_te >= 0.040)
        elig_rows = [r for r in rlist if r["denom_te"] >= 0.040]
        if elig_rows:
            arm_summaries[arm]["share_elig_te"] = summarize([r["te_gain_raw"] / r["denom_te"] for r in elig_rows])
        # Full-cohort TopDonor stratification
        if arm.startswith("R2-TopDonor-k8") and arm == "R2-TopDonor-k8":
            arm_summaries[arm]["strata"] = {
                s_name: {
                    m: summarize([r[m] for r in rlist if cond(r)])
                    for m in ("te_gain_raw", "te_gain_norm", "te_contrast_acc_delta", "te_auroc_delta", "logit_rms_ratio")
                    if any(cond(r) for r in rlist)
                }
                for s_name, cond in [
                    ("ELIG_TE", lambda r: r["denom_te"] >= 0.040),
                    ("WEAK_TE", lambda r: 0.0 <= r["denom_te"] < 0.040),
                    ("INVERTED_TE", lambda r: r["denom_te"] < 0.0),
                ]
            }

    return {
        "fold": fold_name,
        "best_source_donor_seed": cache[best_don_idx]["seed"],
        "best_source_denom_src": cache[best_don_idx]["denom_src"],
        "best_source_denom_te": cache[best_don_idx]["denom_te"],
        "elig_src_count": len(elig_src_sorted),
        "elig_te_count": sum(1 for c in cache if c["denom_te"] >= 0.040),
        "peak_gpu_mib": round(peak_mib, 2),
        "arms": arm_summaries,
        "raw_records": records,
    }


def main() -> None:
    t0 = time.perf_counter()
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False
    torch.use_deterministic_algorithms(True)
    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")

    binding = v1.read_strict_json(PKG1_PATH)
    inst.require(
        binding["development_checkpoints"]["history_count"] == 64
        and binding["split_rule"]["held_out_checkpoints_opened_or_bound"] is False
        and binding["split_rule"]["r3_evaluation_panel_opened"] is False,
        "Held-out invariant violated!",
    )

    state_np = np.load(DEV_PUBLIC_DIR / "dev-state-features-v01.npy")
    cand_np = np.load(DEV_PUBLIC_DIR / "dev-candidate-features-v01.npy")
    man = v1.read_strict_json(DEV_PUBLIC_DIR / "dev-inference-manifest-v01.json")
    N = 640
    cids = man["candidate_semantic_ids"]
    pairs = man["dev_fit_role_pairs"]
    old_idx = np.array([cids[i].index(pairs[i]["old_semantic_id"]) for i in range(N)], dtype=np.int64)
    new_idx = np.array([cids[i].index(pairs[i]["new_semantic_id"]) for i in range(N)], dtype=np.int64)

    rng = np.random.default_rng(2026112604)
    histories = binding["development_checkpoints"]["histories"]

    fold_a = run_fold(
        "FoldA_exp_resp_to_sal_vib",
        np.arange(0, 320),
        np.arange(320, 640),
        state_np,
        cand_np,
        old_idx,
        new_idx,
        histories,
        device,
        rng,
    )
    fold_b = run_fold(
        "FoldB_sal_vib_to_exp_resp",
        np.arange(320, 640),
        np.arange(0, 320),
        state_np,
        cand_np,
        old_idx,
        new_idx,
        histories,
        device,
        rng,
    )

    # Save compact audit output (summary without duplicating huge per-history records except FoldA/B)
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    out_doc = {
        "schema": "lane-2b-1-phase-d1-symmetry-and-bbt3-v01",
        "status": "PHASE_D1_COMPLETE_PENDING_SOFT_POSTERIOR_FT",
        "observed_utc": datetime.now(timezone.utc).isoformat(),
        "elapsed_seconds": round(time.perf_counter() - t0, 3),
        "held_out_checkpoints_opened_or_bound": False,
        "folds": {
            "FoldA": {k: v for k, v in fold_a.items() if k != "raw_records"},
            "FoldB": {k: v for k, v in fold_b.items() if k != "raw_records"},
        },
    }
    out_path = OUT_DIR / "phase-d1-symmetry-and-bbt3-v01.json"
    out_path.write_text(json.dumps(out_doc, indent=2) + "\n", encoding="utf-8")

    print(f"STATUS: {out_doc['status']} in {out_doc['elapsed_seconds']}s | sha256={sha_file(out_path)}")
    for fname, fobj in (("FoldA (exp+resp -> sal+vib)", fold_a), ("FoldB (sal+vib -> exp+resp)", fold_b)):
        print(
            f"\n=== {fname} | best_donor=seed-{fobj['best_source_donor_seed']} "
            f"(denom_src={fobj['best_source_denom_src']:+.4f}, denom_te={fobj['best_source_denom_te']:+.4f}) "
            f"| elig_src={fobj['elig_src_count']}/64 elig_te={fobj['elig_te_count']}/64 | peak_gpu={fobj['peak_gpu_mib']} MiB ==="
        )
        print("  Arm                    | te_raw [CI95]            | S_norm [CI95]            | c_acc_d  | auroc_d  | rms_rat | p10_raw  | fit_raw")
        for arm in ARMS:
            a = fobj["arms"][arm]
            r = a["te_gain_raw"]
            sn = a["te_gain_norm"]
            ca = a["te_contrast_acc_delta"]
            au = a["te_auroc_delta"]
            rm = a["logit_rms_ratio"]
            ft = a["fit_gain_raw"]
            print(
                f"  {arm:22s} | {r['median']:+.4f}[{r['ci95_lower']:+.4f},{r['ci95_upper']:+.4f}] | "
                f"{sn['median']:+.4f}[{sn['ci95_lower']:+.4f},{sn['ci95_upper']:+.4f}] | "
                f"{ca['median']:+.5f} | {au['median']:+.5f} | {rm['median']:6.4f}  | {r['p10']:+.4f} | {ft['median']:+.4f}"
            )
        print("  --- R1 share on ELIG_TE ---")
        for arm in ("R1-weightSVD-k2", "R1-preU-k4", "R1-preU-k8", "R1-preU-k8-lam1e3", "R1-preU-k8-lam1e1", "R1-randSubspace-k8"):
            sh = fobj["arms"][arm]["share_elig_te"]
            print(f"    {arm:20s} (n={sh['n']}): med={sh['median']:+.4f} CI95=[{sh['ci95_lower']:+.4f}, {sh['ci95_upper']:+.4f}]")
        print("  --- R2-TopDonor-k8 INVERTED & WEAK BBT-3 check ---")
        for sname, sdict in fobj["arms"]["R2-TopDonor-k8"]["strata"].items():
            print(
                f"    {sname:12s} (n={sdict['te_gain_raw']['n']:2d}): raw={sdict['te_gain_raw']['median']:+.4f} "
                f"S_norm={sdict['te_gain_norm']['median']:+.4f} c_acc_d={sdict['te_contrast_acc_delta']['median']:+.4f} "
                f"auroc_d={sdict['te_auroc_delta']['median']:+.4f} rms_rat={sdict['logit_rms_ratio']['median']:.4f}"
            )


if __name__ == "__main__":
    main()
