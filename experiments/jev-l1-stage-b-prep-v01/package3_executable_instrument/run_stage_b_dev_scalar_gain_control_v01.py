"""JEV-L1 Stage B Dev-Only Scalar-Gain vs. Directional Rotation Control (v01).

Strictly operates on the 64 already-revealed development histories and cached
sealed dev features (`dev-state-features-v01.npy`, `dev-candidate-features-v01.npy`).
Never touches the 128 held-out histories or R3 evaluation panel.

Workflow (lightweight commit-then-reveal for dev flights):
  Phase A (Target-free commit):
    - Verify frozen Package 1 binding SHA-256 and `held_out_checkpoints_opened_or_bound == False`.
    - Load and SHA-256 verify all 64 dev history step-120 checkpoint pairs (ONE_X, HALF).
    - Run deterministic FP32 (TF32 disabled) post-GELU activations & 16 scalar/norm/direction
      intervention conditions across all 64 x 640 x 2 x 4 cells.
    - Verify exact parity of `intact_1x`, `intact_half`, `half_from_1x_full`, `1x_from_half_full`
      against the sealed Stage B v05 `raw-logits-v01.npy`.
    - Write `scalar-gain-logits-v01.npy` and `scalar-gain-commitment-v01.json` (SHA-256 sealed).
  Phase B (Post-commit reveal & analysis):
    - Re-verify `scalar-gain-logits-v01.npy` SHA-256 unchanged.
    - Compute exact selectivity decomposition and order-statistic 95% CIs across ALL64 (n=64)
      and ELIG38 (n=38, denom >= 0.040), plus normalized shares `effect / denom`.
    - Verify exact parity (`<= 1e-6`) of S_1X, S_HALF, A_full, B_full against sealed
      `dev-analysis-v01.json`.
    - Write `scalar-gain-analysis-v01.json`.
"""
from __future__ import annotations

import hashlib
import json
import math
import sys
import time
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

import numpy as np
import torch

HERE = Path(__file__).resolve().parent
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))

import run_stage_b_native_v01 as v1
import stage_b_instrument_v02 as inst
import stage_b_analyze_and_replay_v02 as ana

PKG1_PATH = Path(
    r"C:\code land\clean-rust\experiments\jev-l1-stage-b-prep-v01\package1_checkpoint_identity\stage-b-checkpoint-and-backbone-binding-v01.json"
)
DEV_PUBLIC_DIR = Path(r"D:\kammi-stageb-flight-v05-attempt03\public\dev")
SEALED_RAW_LOGITS_PATH = Path(
    r"D:\kammi-preservation\jev-l1-stage-b-v03\flight-v05-direct-predict\predictions-v01\raw-logits-v01.npy"
)
SEALED_DEV_ANALYSIS_PATH = Path(
    r"D:\kammi-preservation\jev-l1-stage-b-v03\flight-v05-final-closeout-v02\dev-analysis-v01.json"
)
OUT_DIR = Path(r"D:\kammi-preservation\jev-l1-stage-b-v03\scalar-gain-dev-v01")

CONDITIONS: tuple[str, ...] = (
    "intact_1x",
    "intact_half",
    "half_from_1x_full",
    "1x_from_half_full",
    "half_global_rms_scale",
    "1x_global_rms_scale",
    "half_global_ols_scale",
    "1x_global_ols_scale",
    "half_per_unit_rms_scale",
    "1x_per_unit_rms_scale",
    "half_per_vec_norm_only",
    "1x_per_vec_norm_only",
    "half_per_vec_dir_only",
    "1x_per_vec_dir_only",
    "half_per_vec_ols_parallel",
    "1x_per_vec_ols_parallel",
)
COND_IDX = {name: i for i, name in enumerate(CONDITIONS)}
EPS = 1e-12


def sha_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def summarize(vals: list[float]) -> dict[str, Any]:
    arr = np.asarray(vals, dtype=np.float64)
    ci = ana.exact_order_statistic_interval(vals, confidence=0.95)
    return {
        "n": int(arr.size),
        "median": float(np.median(arr)),
        "mean": float(np.mean(arr)),
        "std": float(np.std(arr, ddof=1)) if arr.size > 1 else 0.0,
        "p10": float(np.quantile(arr, 0.10)),
        "p25": float(np.quantile(arr, 0.25)),
        "p75": float(np.quantile(arr, 0.75)),
        "p90": float(np.quantile(arr, 0.90)),
        "min": float(np.min(arr)),
        "max": float(np.max(arr)),
        "ci95_lower": ci["lower"],
        "ci95_upper": ci["upper"],
        "ci95_coverage": ci["actual_coverage"],
    }


def participation_ratio(mat: np.ndarray) -> dict[str, float]:
    """Singular-value spectrum summary of a [M, 128] FP64 matrix."""
    s = np.linalg.svd(mat, full_matrices=False, compute_uv=False)
    e = s * s
    tot = float(np.sum(e))
    if tot <= EPS:
        return {"pr": 0.0, "top1_var": 0.0, "top4_var": 0.0, "top16_var": 0.0, "k_50": 0, "k_80": 0, "k_90": 0}
    p = e / tot
    pr = float(1.0 / np.sum(p * p))
    cs = np.cumsum(p)
    return {
        "pr": pr,
        "top1_var": float(cs[0]),
        "top4_var": float(cs[min(3, len(cs) - 1)]),
        "top16_var": float(cs[min(15, len(cs) - 1)]),
        "k_50": int(np.searchsorted(cs, 0.50) + 1),
        "k_80": int(np.searchsorted(cs, 0.80) + 1),
        "k_90": int(np.searchsorted(cs, 0.90) + 1),
    }


def main() -> None:
    t0 = time.perf_counter()
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False
    torch.use_deterministic_algorithms(True)
    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")

    # 1. Verify frozen Package 1 binding and held-out boundary
    pkg1_sha = sha_file(PKG1_PATH)
    inst.require(
        pkg1_sha == v1.EXPECTED_PKG1_BINDING_SHA256,
        f"Package 1 binding SHA drift: {pkg1_sha}",
    )
    binding = v1.read_strict_json(PKG1_PATH)
    inst.require(
        binding["development_checkpoints"]["history_count"] == 64
        and binding["split_rule"]["held_out_count"] == 128
        and binding["split_rule"]["held_out_checkpoints_opened_or_bound"] is False
        and binding["split_rule"]["r3_evaluation_panel_opened"] is False,
        "Held-out boundary invariant violated!",
    )

    # 2. Load sealed dev features (target-free)
    state_np = np.load(DEV_PUBLIC_DIR / "dev-state-features-v01.npy")  # [640, 2, 2048]
    cand_np = np.load(DEV_PUBLIC_DIR / "dev-candidate-features-v01.npy")  # [640, 4, 2048]
    inst.require(state_np.shape == (640, 2, 2048) and cand_np.shape == (640, 4, 2048), "Bad dev feature shapes")

    N = 640
    H = 64
    state_t = torch.from_numpy(state_np.reshape(N * 2, 2048)).to(device=device, dtype=torch.float32)
    cand_t = torch.from_numpy(np.repeat(cand_np[:, None, :, :], 2, axis=1).reshape(N * 2, 4, 2048)).to(
        device=device, dtype=torch.float32
    )

    # 3. Phase A: Target-free forward pass & intervention matrix on all 64 dev histories
    logits_out = np.empty((H, N, 2, len(CONDITIONS), 4), dtype=np.float32)
    geom_rows: list[dict[str, Any]] = []
    history_ids: list[str] = []

    head_1x = inst.InstrumentedCompatibilityHead().to(device=device, dtype=torch.float32).eval()
    head_half = inst.InstrumentedCompatibilityHead().to(device=device, dtype=torch.float32).eval()

    # Load sealed raw logits ONLY for exact parity check of intact/full conditions
    sealed_raw = np.load(SEALED_RAW_LOGITS_PATH, mmap_mode="r")
    max_parity_err = {k: 0.0 for k in ("intact_1x", "intact_half", "half_from_1x_full", "1x_from_half_full")}
    sealed_map = {"intact_1x": 0, "intact_half": 1, "half_from_1x_full": 10, "1x_from_half_full": 11}

    # Also keep post-GELU activations on CPU? Only per-history for contrast geometry in Phase B.
    # To keep Phase A strictly target-free, we compute ONLY target-free geometry in Phase A,
    # and store compact per-history z_1x/z_half? Better: store [64, 640, 2, 4, 128] is 160 MB;
    # we can compute target-free geometry in Phase A and contrast-vector geometry in Phase B cleanly
    # by saving nothing extra or recomputing contrast stats in Phase B! Even simpler: keep a small
    # list of [640, 2, 4, 128] float32 in memory? 64 * 640 * 2 * 4 * 128 * 4 bytes = 167 MB — tiny!
    # Wait: to preserve strict target-free commit-then-reveal, we commit logits to disk BEFORE reading
    # dev_fit_role_pairs or computing any target-indexed contrast!
    z1x_store = np.empty((H, N, 2, 4, 128), dtype=np.float32)
    zhf_store = np.empty((H, N, 2, 4, 128), dtype=np.float32)
    w1x_store = np.empty((H, 128), dtype=np.float64)
    whf_store = np.empty((H, 128), dtype=np.float64)

    with torch.no_grad():
        for h_idx, hrow in enumerate(binding["development_checkpoints"]["histories"]):
            seed = int(hrow["seed"])
            hid = f"seed-{seed}"
            history_ids.append(hid)

            m1 = hrow["checkpoints_step120"]["ONE_X"]
            mh = hrow["checkpoints_step120"]["HALF"]
            sd1 = v1.load_verified_r3_step120_checkpoint(Path(m1["absolute_path"]), m1["sha256"], seed, "ONE_X")
            sdh = v1.load_verified_r3_step120_checkpoint(Path(mh["absolute_path"]), mh["sha256"], seed, "HALF")
            head_1x.load_state_dict(sd1, strict=True)
            head_half.load_state_dict(sdh, strict=True)

            z1 = head_1x.activate(state_t, cand_t)  # [1280, 4, 128] FP32
            zh = head_half.activate(state_t, cand_t)  # [1280, 4, 128] FP32

            z1_64 = z1.to(torch.float64)
            zh_64 = zh.to(torch.float64)

            # Global scalar ratios (FP64)
            n1_frob = torch.linalg.norm(z1_64).item()
            nh_frob = torch.linalg.norm(zh_64).item()
            dot_all = torch.sum(z1_64 * zh_64).item()
            alpha_rms = n1_frob / max(nh_frob, EPS)
            alpha_ols = dot_all / max(nh_frob * nh_frob, EPS)
            beta_ols = dot_all / max(n1_frob * n1_frob, EPS)
            cos_global = dot_all / max(n1_frob * nh_frob, EPS)

            # Centered global cosine
            z1_c = z1_64 - z1_64.mean(dim=(0, 1), keepdim=True)
            zh_c = zh_64 - zh_64.mean(dim=(0, 1), keepdim=True)
            cos_centered = (
                torch.sum(z1_c * zh_c).item()
                / max(torch.linalg.norm(z1_c).item() * torch.linalg.norm(zh_c).item(), EPS)
            )

            # Per-unit RMS ratios [128]
            rms_1 = torch.sqrt(torch.mean(z1_64 * z1_64, dim=(0, 1)))
            rms_h = torch.sqrt(torch.mean(zh_64 * zh_64, dim=(0, 1)))
            unit_ratio_h21 = torch.where(rms_h > EPS, rms_1 / torch.clamp(rms_h, min=EPS), torch.ones_like(rms_1))
            unit_ratio_12h = torch.where(rms_1 > EPS, rms_h / torch.clamp(rms_1, min=EPS), torch.ones_like(rms_h))

            # Per-vector L2 norms [1280, 4, 1]
            vnorm_1 = torch.linalg.norm(z1_64, dim=-1, keepdim=True)
            vnorm_h = torch.linalg.norm(zh_64, dim=-1, keepdim=True)
            vdot = torch.sum(z1_64 * zh_64, dim=-1, keepdim=True)

            vratio_h21 = torch.where(vnorm_h > EPS, vnorm_1 / torch.clamp(vnorm_h, min=EPS), torch.ones_like(vnorm_1))
            vratio_12h = torch.where(vnorm_1 > EPS, vnorm_h / torch.clamp(vnorm_1, min=EPS), torch.ones_like(vnorm_h))
            valpha_h21 = torch.where(vnorm_h > EPS, vdot / torch.clamp(vnorm_h * vnorm_h, min=EPS), torch.zeros_like(vdot))
            vbeta_12h = torch.where(vnorm_1 > EPS, vdot / torch.clamp(vnorm_1 * vnorm_1, min=EPS), torch.zeros_like(vdot))
            vcos = (vdot / torch.clamp(vnorm_1 * vnorm_h, min=EPS)).squeeze(-1).cpu().numpy()
            vrat_np = vratio_h21.squeeze(-1).cpu().numpy()

            # Build all 16 activation/readout pairs and score in FP32
            cond_logits: dict[str, torch.Tensor] = {
                "intact_1x": head_1x.score(z1),
                "intact_half": head_half.score(zh),
                "half_from_1x_full": head_half.score(z1),
                "1x_from_half_full": head_1x.score(zh),
                "half_global_rms_scale": head_half.score((zh_64 * alpha_rms).to(torch.float32)),
                "1x_global_rms_scale": head_1x.score((z1_64 / alpha_rms).to(torch.float32)),
                "half_global_ols_scale": head_half.score((zh_64 * alpha_ols).to(torch.float32)),
                "1x_global_ols_scale": head_1x.score((z1_64 * beta_ols).to(torch.float32)),
                "half_per_unit_rms_scale": head_half.score((zh_64 * unit_ratio_h21.view(1, 1, 128)).to(torch.float32)),
                "1x_per_unit_rms_scale": head_1x.score((z1_64 * unit_ratio_12h.view(1, 1, 128)).to(torch.float32)),
                "half_per_vec_norm_only": head_half.score((zh_64 * vratio_h21).to(torch.float32)),
                "1x_per_vec_norm_only": head_1x.score((z1_64 * vratio_12h).to(torch.float32)),
                "half_per_vec_dir_only": head_half.score((z1_64 * vratio_12h).to(torch.float32)),
                "1x_per_vec_dir_only": head_1x.score((zh_64 * vratio_h21).to(torch.float32)),
                "half_per_vec_ols_parallel": head_half.score((zh_64 * valpha_h21).to(torch.float32)),
                "1x_per_vec_ols_parallel": head_1x.score((z1_64 * vbeta_12h).to(torch.float32)),
            }

            for cname, cidx in COND_IDX.items():
                arr = cond_logits[cname].cpu().numpy().reshape(N, 2, 4)
                logits_out[h_idx, :, :, cidx, :] = arr

            for cname, s_idx in sealed_map.items():
                err = float(np.max(np.abs(logits_out[h_idx, :, :, COND_IDX[cname], :] - sealed_raw[h_idx, :, :, s_idx, :])))
                max_parity_err[cname] = max(max_parity_err[cname], err)

            # Readout vector geometry
            w1 = head_1x.mlp[2].weight.detach().cpu().numpy().reshape(128).astype(np.float64)
            wh = head_half.mlp[2].weight.detach().cpu().numpy().reshape(128).astype(np.float64)
            w1_norm = float(np.linalg.norm(w1))
            wh_norm = float(np.linalg.norm(wh))
            w_cos = float(np.dot(w1, wh) / max(w1_norm * wh_norm, EPS))

            # Activation difference effective rank (target-free)
            z1_np = z1.cpu().numpy()
            zh_np = zh.cpu().numpy()
            zdiff_spec = participation_ratio((z1_np - zh_np).reshape(-1, 128).astype(np.float64))

            z1x_store[h_idx] = z1_np.reshape(N, 2, 4, 128)
            zhf_store[h_idx] = zh_np.reshape(N, 2, 4, 128)
            w1x_store[h_idx] = w1
            whf_store[h_idx] = wh

            geom_rows.append(
                {
                    "history_id": hid,
                    "alpha_rms": float(alpha_rms),
                    "alpha_ols": float(alpha_ols),
                    "beta_ols": float(beta_ols),
                    "cos_z_global": float(cos_global),
                    "cos_z_centered": float(cos_centered),
                    "cos_z_per_vec_median": float(np.median(vcos)),
                    "cos_z_per_vec_p10": float(np.quantile(vcos, 0.10)),
                    "norm_ratio_per_vec_median": float(np.median(vrat_np)),
                    "norm_ratio_per_vec_iqr": float(np.quantile(vrat_np, 0.75) - np.quantile(vrat_np, 0.25)),
                    "w_norm_1x": w1_norm,
                    "w_norm_half": wh_norm,
                    "w_norm_ratio": w1_norm / max(wh_norm, EPS),
                    "cos_w_1x_half": w_cos,
                    "zdiff_spectrum": zdiff_spec,
                }
            )

    for cname, err in max_parity_err.items():
        inst.require(err <= 1e-5, f"Parity failure on {cname}: max_abs_err={err}")

    # 4. Write Phase A target-free commitment BEFORE opening dev_fit_role_pairs / analysis
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    logits_path = OUT_DIR / "scalar-gain-logits-v01.npy"
    np.save(logits_path, logits_out)
    logits_sha = sha_file(logits_path)

    commit_doc = {
        "schema": "jev-l1-stage-b-dev-scalar-gain-commitment-v01",
        "status": "TARGET_FREE_DEV_PREDICTIONS_COMMITTED",
        "observed_utc": datetime.now(timezone.utc).isoformat(),
        "device": str(device),
        "held_out_checkpoints_opened_or_bound": False,
        "r3_evaluation_panel_opened": False,
        "package1_binding_sha256": pkg1_sha,
        "dev_state_features_sha256": sha_file(DEV_PUBLIC_DIR / "dev-state-features-v01.npy"),
        "dev_candidate_features_sha256": sha_file(DEV_PUBLIC_DIR / "dev-candidate-features-v01.npy"),
        "condition_names": list(CONDITIONS),
        "logits_shape": list(logits_out.shape),
        "logits_dtype": str(logits_out.dtype),
        "logits_path": str(logits_path),
        "logits_sha256": logits_sha,
        "sealed_raw_logits_parity_max_abs_err": max_parity_err,
    }
    commit_path = OUT_DIR / "scalar-gain-commitment-v01.json"
    commit_path.write_text(json.dumps(commit_doc, indent=2) + "\n", encoding="utf-8")
    commit_sha = sha_file(commit_path)

    # 5. Phase B: Post-commit reveal & analysis (re-verify commitment hash first)
    inst.require(sha_file(logits_path) == logits_sha, "Post-commit logits hash mismatch!")
    man = v1.read_strict_json(DEV_PUBLIC_DIR / "dev-inference-manifest-v01.json")
    cids = man["candidate_semantic_ids"]
    pairs = man["dev_fit_role_pairs"]
    old_idx = np.array([cids[i].index(pairs[i]["old_semantic_id"]) for i in range(N)], dtype=np.int64)
    new_idx = np.array([cids[i].index(pairs[i]["new_semantic_id"]) for i in range(N)], dtype=np.int64)

    l64 = np.load(logits_path).astype(np.float64)
    l_new = np.take_along_axis(l64, new_idx.reshape(1, N, 1, 1, 1), axis=4)[..., 0]
    l_old = np.take_along_axis(l64, old_idx.reshape(1, N, 1, 1, 1), axis=4)[..., 0]
    s_cell = (l_new[:, :, 1, :] - l_old[:, :, 1, :]) - (l_new[:, :, 0, :] - l_old[:, :, 0, :])
    s_hist = s_cell.mean(axis=1)  # [64, 16]

    # Verify exact parity with sealed dev-analysis-v01.json
    sealed_ana = v1.read_strict_json(SEALED_DEV_ANALYSIS_PATH)
    sealed_ph = sealed_ana["metrics"]["per_history"]
    ana_parity = {"S_1X": 0.0, "S_HALF": 0.0, "A_full": 0.0, "B_full": 0.0}

    per_history: list[dict[str, Any]] = []
    n_arange = np.arange(N)

    for h in range(H):
        sh = s_hist[h]
        s_1x = float(sh[COND_IDX["intact_1x"]])
        s_hf = float(sh[COND_IDX["intact_half"]])
        d = s_hf - s_1x
        denom = s_1x - s_hf
        elig = denom >= ana.DENOM_FLOOR

        a_full = float(sh[COND_IDX["half_from_1x_full"]]) - s_hf
        b_full = float(sh[COND_IDX["1x_from_half_full"]]) - s_1x

        ana_parity["S_1X"] = max(ana_parity["S_1X"], abs(s_1x - float(sealed_ph[h]["S_1X"])))
        ana_parity["S_HALF"] = max(ana_parity["S_HALF"], abs(s_hf - float(sealed_ph[h]["S_HALF"])))
        ana_parity["A_full"] = max(ana_parity["A_full"], abs(a_full - float(sealed_ph[h]["A_full"])))
        ana_parity["B_full"] = max(ana_parity["B_full"], abs(b_full - float(sealed_ph[h]["B_full"])))

        # Effects (A: recipient=HALF, positive recovers 1X; B: recipient=1X, negative degrades to HALF)
        a_g_rms = float(sh[COND_IDX["half_global_rms_scale"]]) - s_hf
        b_g_rms = float(sh[COND_IDX["1x_global_rms_scale"]]) - s_1x
        a_g_ols = float(sh[COND_IDX["half_global_ols_scale"]]) - s_hf
        b_g_ols = float(sh[COND_IDX["1x_global_ols_scale"]]) - s_1x
        a_g_orth = a_full - a_g_ols
        b_g_orth = b_full - b_g_ols

        a_unit_rms = float(sh[COND_IDX["half_per_unit_rms_scale"]]) - s_hf
        b_unit_rms = float(sh[COND_IDX["1x_per_unit_rms_scale"]]) - s_1x

        a_v_norm = float(sh[COND_IDX["half_per_vec_norm_only"]]) - s_hf
        b_v_norm = float(sh[COND_IDX["1x_per_vec_norm_only"]]) - s_1x
        a_v_dir = float(sh[COND_IDX["half_per_vec_dir_only"]]) - s_hf
        b_v_dir = float(sh[COND_IDX["1x_per_vec_dir_only"]]) - s_1x
        a_v_par = float(sh[COND_IDX["half_per_vec_ols_parallel"]]) - s_hf
        b_v_par = float(sh[COND_IDX["1x_per_vec_ols_parallel"]]) - s_1x
        a_v_perp = a_full - a_v_par
        b_v_perp = b_full - b_v_par

        # Contrast-vector geometry in 128-d post-GELU space:
        # dz[n] = (z[n, fact, new] - z[n, fact, old]) - (z[n, anc, new] - z[n, anc, old])
        z1h = z1x_store[h].astype(np.float64)
        zhh = zhf_store[h].astype(np.float64)
        dz1 = (z1h[n_arange, 1, new_idx, :] - z1h[n_arange, 1, old_idx, :]) - (
            z1h[n_arange, 0, new_idx, :] - z1h[n_arange, 0, old_idx, :]
        )  # [640, 128]
        dzh = (zhh[n_arange, 1, new_idx, :] - zhh[n_arange, 1, old_idx, :]) - (
            zhh[n_arange, 0, new_idx, :] - zhh[n_arange, 0, old_idx, :]
        )
        mdz1 = dz1.mean(axis=0)
        mdzh = dzh.mean(axis=0)
        n_mdz1 = float(np.linalg.norm(mdz1))
        n_mdzh = float(np.linalg.norm(mdzh))
        cos_mdz = float(np.dot(mdz1, mdzh) / max(n_mdz1 * n_mdzh, EPS))
        w1 = w1x_store[h]
        wh = whf_store[h]
        cos_w1_mdz1 = float(np.dot(w1, mdz1) / max(np.linalg.norm(w1) * n_mdz1, EPS))
        cos_wh_mdzh = float(np.dot(wh, mdzh) / max(np.linalg.norm(wh) * n_mdzh, EPS))
        cos_wh_mdz1 = float(np.dot(wh, mdz1) / max(np.linalg.norm(wh) * n_mdz1, EPS))
        dzdiff_spec = participation_ratio(dz1 - dzh)

        row = {
            "history_id": history_ids[h],
            "S_1X": s_1x,
            "S_HALF": s_hf,
            "D": d,
            "denom": denom,
            "eligible_0040": elig,
            "A_full": a_full,
            "B_full": b_full,
            "A_global_rms": a_g_rms,
            "B_global_rms": b_g_rms,
            "A_global_ols": a_g_ols,
            "B_global_ols": b_g_ols,
            "A_global_orth": a_g_orth,
            "B_global_orth": b_g_orth,
            "A_per_unit_rms": a_unit_rms,
            "B_per_unit_rms": b_unit_rms,
            "A_per_vec_norm": a_v_norm,
            "B_per_vec_norm": b_v_norm,
            "A_per_vec_dir": a_v_dir,
            "B_per_vec_dir": b_v_dir,
            "A_per_vec_par": a_v_par,
            "B_per_vec_par": b_v_par,
            "A_per_vec_perp": a_v_perp,
            "B_per_vec_perp": b_v_perp,
            "geometry": {
                **geom_rows[h],
                "mean_dz_norm_1x": n_mdz1,
                "mean_dz_norm_half": n_mdzh,
                "mean_dz_norm_ratio": n_mdz1 / max(n_mdzh, EPS),
                "cos_mean_dz_1x_half": cos_mdz,
                "cos_w1_mean_dz1": cos_w1_mdz1,
                "cos_wh_mean_dzh": cos_wh_mdzh,
                "cos_wh_mean_dz1": cos_wh_mdz1,
                "dzdiff_spectrum": dzdiff_spec,
            },
        }
        if elig:
            # Fractions of |D| = denom (for A, +1.0 = full recovery; for -B, +1.0 = full degradation)
            row["norm_shares"] = {
                "A_full_over_denom": a_full / denom,
                "negB_full_over_denom": -b_full / denom,
                "A_global_rms_over_denom": a_g_rms / denom,
                "negB_global_rms_over_denom": -b_g_rms / denom,
                "A_global_ols_over_denom": a_g_ols / denom,
                "negB_global_ols_over_denom": -b_g_ols / denom,
                "A_global_orth_over_denom": a_g_orth / denom,
                "negB_global_orth_over_denom": -b_g_orth / denom,
                "A_per_unit_rms_over_denom": a_unit_rms / denom,
                "negB_per_unit_rms_over_denom": -b_unit_rms / denom,
                "A_per_vec_norm_over_denom": a_v_norm / denom,
                "negB_per_vec_norm_over_denom": -b_v_norm / denom,
                "A_per_vec_dir_over_denom": a_v_dir / denom,
                "negB_per_vec_dir_over_denom": -b_v_dir / denom,
                "A_per_vec_par_over_denom": a_v_par / denom,
                "negB_per_vec_par_over_denom": -b_v_par / denom,
                "A_per_vec_perp_over_denom": a_v_perp / denom,
                "negB_per_vec_perp_over_denom": -b_v_perp / denom,
            }
        per_history.append(row)

    for k, err in ana_parity.items():
        inst.require(err <= 1e-6, f"Sealed dev-analysis-v01 parity mismatch on {k}: {err}")

    elig_rows = [r for r in per_history if r["eligible_0040"]]
    effect_keys = [
        "D",
        "A_full",
        "B_full",
        "A_global_rms",
        "B_global_rms",
        "A_global_ols",
        "B_global_ols",
        "A_global_orth",
        "B_global_orth",
        "A_per_unit_rms",
        "B_per_unit_rms",
        "A_per_vec_norm",
        "B_per_vec_norm",
        "A_per_vec_dir",
        "B_per_vec_dir",
        "A_per_vec_par",
        "B_per_vec_par",
        "A_per_vec_perp",
        "B_per_vec_perp",
    ]
    geom_keys = [
        "alpha_rms",
        "alpha_ols",
        "beta_ols",
        "cos_z_global",
        "cos_z_centered",
        "cos_z_per_vec_median",
        "norm_ratio_per_vec_median",
        "w_norm_ratio",
        "cos_w_1x_half",
        "mean_dz_norm_ratio",
        "cos_mean_dz_1x_half",
        "cos_w1_mean_dz1",
        "cos_wh_mean_dzh",
        "cos_wh_mean_dz1",
    ]
    share_keys = list(elig_rows[0]["norm_shares"].keys())

    summary_doc = {
        "schema": "jev-l1-stage-b-dev-scalar-gain-analysis-v01",
        "status": "DEV_SCALAR_GAIN_CONTROL_COMPLETE",
        "observed_utc": datetime.now(timezone.utc).isoformat(),
        "elapsed_seconds": round(time.perf_counter() - t0, 3),
        "held_out_checkpoints_opened_or_bound": False,
        "r3_evaluation_panel_opened": False,
        "commitment_path": str(commit_path),
        "commitment_sha256": commit_sha,
        "logits_sha256": logits_sha,
        "sealed_dev_analysis_parity_max_abs_err": ana_parity,
        "counts": {"all64": len(per_history), "elig38": len(elig_rows), "inelig26": len(per_history) - len(elig_rows)},
        "effects_all64": {k: summarize([r[k] for r in per_history]) for k in effect_keys},
        "effects_elig38": {k: summarize([r[k] for r in elig_rows]) for k in effect_keys},
        "normalized_shares_elig38": {k: summarize([r["norm_shares"][k] for r in elig_rows]) for k in share_keys},
        "geometry_all64": {k: summarize([r["geometry"][k] for r in per_history]) for k in geom_keys},
        "geometry_elig38": {k: summarize([r["geometry"][k] for r in elig_rows]) for k in geom_keys},
        "spectrum_zdiff_elig38": {
            "pr": summarize([r["geometry"]["zdiff_spectrum"]["pr"] for r in elig_rows]),
            "top1_var": summarize([r["geometry"]["zdiff_spectrum"]["top1_var"] for r in elig_rows]),
            "top16_var": summarize([r["geometry"]["zdiff_spectrum"]["top16_var"] for r in elig_rows]),
            "k_80": summarize([float(r["geometry"]["zdiff_spectrum"]["k_80"]) for r in elig_rows]),
            "k_90": summarize([float(r["geometry"]["zdiff_spectrum"]["k_90"]) for r in elig_rows]),
        },
        "spectrum_dzdiff_elig38": {
            "pr": summarize([r["geometry"]["dzdiff_spectrum"]["pr"] for r in elig_rows]),
            "top1_var": summarize([r["geometry"]["dzdiff_spectrum"]["top1_var"] for r in elig_rows]),
            "top16_var": summarize([r["geometry"]["dzdiff_spectrum"]["top16_var"] for r in elig_rows]),
            "k_80": summarize([float(r["geometry"]["dzdiff_spectrum"]["k_80"]) for r in elig_rows]),
            "k_90": summarize([float(r["geometry"]["dzdiff_spectrum"]["k_90"]) for r in elig_rows]),
        },
        "per_history": per_history,
    }
    ana_path = OUT_DIR / "scalar-gain-analysis-v01.json"
    ana_path.write_text(json.dumps(summary_doc, indent=2) + "\n", encoding="utf-8")
    ana_sha = sha_file(ana_path)

    print(f"STATUS: {summary_doc['status']} in {summary_doc['elapsed_seconds']}s on {device}")
    print(f"COMMIT_SHA256: {commit_sha}")
    print(f"LOGITS_SHA256: {logits_sha}")
    print(f"ANALYSIS_SHA256: {ana_sha}")
    print("PARITY vs sealed raw-logits-v01.npy:", max_parity_err)
    print("PARITY vs sealed dev-analysis-v01.json:", ana_parity)

    print("\n=== NORMALIZED SHARES OF DENOM = |D| ON ELIG38 (n=38) ===")
    for k in share_keys:
        s = summary_doc["normalized_shares_elig38"][k]
        print(
            f"  {k:32s} | med={s['median']:+.4f} mean={s['mean']:+.4f} "
            f"CI95=[{s['ci95_lower']:+.4f}, {s['ci95_upper']:+.4f}] p10={s['p10']:+.4f} p90={s['p90']:+.4f}"
        )

    print("\n=== RAW EFFECTS ON ALL64 (n=64) ===")
    for k in effect_keys:
        s = summary_doc["effects_all64"][k]
        print(
            f"  {k:20s} | med={s['median']:+.5f} mean={s['mean']:+.5f} "
            f"CI95=[{s['ci95_lower']:+.5f}, {s['ci95_upper']:+.5f}]"
        )

    print("\n=== GEOMETRY ON ELIG38 (n=38) ===")
    for k in geom_keys:
        s = summary_doc["geometry_elig38"][k]
        print(
            f"  {k:26s} | med={s['median']:+.5f} mean={s['mean']:+.5f} "
            f"p10={s['p10']:+.5f} p90={s['p90']:+.5f}"
        )

    print("\n=== EFFECTIVE RANK / SPECTRUM ON ELIG38 (n=38) ===")
    for blk in ("spectrum_zdiff_elig38", "spectrum_dzdiff_elig38"):
        print(f"  {blk}:")
        for k, s in summary_doc[blk].items():
            print(f"    {k:10s}: med={s['median']:.3f} mean={s['mean']:.3f} [p10={s['p10']:.3f}, p90={s['p90']:.3f}]")


if __name__ == "__main__":
    main()
