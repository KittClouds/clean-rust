"""JEV-L1 Stage B Dev-Only Cross-Family Subspace Transfer Check (v01).

Tests whether each history's target-free `diff-SVD` subspace (fit solely on 3 dev
families, or 2 dev families) causally transfers selectivity when intervened on the
disjoint unseen dev family/families via exact FP32 `replace_subspace` and
`InstrumentedCompatibilityHead.score()`.

Zero held-out histories or R3 evaluation items are ever touched.
Follows lightweight V3-compatible commit-then-reveal:
  Phase A: Fit per-history target-free bases strictly inside each fit fold, execute
           out-of-family interventions on held-out dev families, verify parity with
           sealed `raw-logits-v01.npy`, and seal `cross-family-logits-v01.npy`.
  Phase B: Open target-free dev role pairs (`dev-inference-manifest-v01.json`),
           verify parity with `dev-analysis-v01.json`, and summarize LOFO (3->1)
           and 2->2 transfer across `ELIG38` and `ALL64`.
"""
from __future__ import annotations

import hashlib
import json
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
OUT_DIR = Path(r"D:\kammi-preservation\jev-l1-stage-b-v03\cross-family-transfer-dev-v01")

FAMILIES: tuple[str, ...] = (
    "exposure_control",
    "respiratory_monitoring",
    "salinity_control",
    "vibration_monitoring",
)
KS: tuple[int, ...] = (1, 2, 4, 8, 16)

# Reconstructed out-of-family [H, 640, 2, C, 4] condition slots
CONDITIONS: tuple[str, ...] = (
    "intact_1x",
    "intact_half",
    "half_from_1x_full",
    "1x_from_half_full",
    # LOFO 3->1 uncentered diff-SVD (A = half_from_1x, B = 1x_from_half)
    "lofo_diffsvd_k1_A", "lofo_diffsvd_k1_B",
    "lofo_diffsvd_k2_A", "lofo_diffsvd_k2_B",
    "lofo_diffsvd_k4_A", "lofo_diffsvd_k4_B",
    "lofo_diffsvd_k8_A", "lofo_diffsvd_k8_B",
    "lofo_diffsvd_k16_A", "lofo_diffsvd_k16_B",
    # LOFO 3->1 centered diff-SVD
    "lofo_cdiffsvd_k2_A", "lofo_cdiffsvd_k2_B",
    "lofo_cdiffsvd_k4_A", "lofo_cdiffsvd_k4_B",
    "lofo_cdiffsvd_k8_A", "lofo_cdiffsvd_k8_B",
    "lofo_cdiffsvd_k16_A", "lofo_cdiffsvd_k16_B",
    # LOFO 3->1 per-history native-RMS top-16
    "lofo_natrms_k16_A", "lofo_natrms_k16_B",
    # LOFO 3->1 random orthonormal controls
    "lofo_rand_k2_A", "lofo_rand_k2_B",
    "lofo_rand_k4_A", "lofo_rand_k4_B",
    "lofo_rand_k8_A", "lofo_rand_k8_B",
    "lofo_rand_k16_A", "lofo_rand_k16_B",
    # 2->2 balanced split (split 0: {exp,resp} <-> {sal,vib})
    "two2_diffsvd_k2_A", "two2_diffsvd_k2_B",
    "two2_diffsvd_k4_A", "two2_diffsvd_k4_B",
    "two2_diffsvd_k8_A", "two2_diffsvd_k8_B",
    "two2_diffsvd_k16_A", "two2_diffsvd_k16_B",
    "two2_rand_k4_A", "two2_rand_k4_B",
    "two2_rand_k8_A", "two2_rand_k8_B",
)
COND_IDX = {c: i for i, c in enumerate(CONDITIONS)}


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
        "p10": float(np.quantile(arr, 0.10)),
        "p25": float(np.quantile(arr, 0.25)),
        "p75": float(np.quantile(arr, 0.75)),
        "p90": float(np.quantile(arr, 0.90)),
        "min": float(np.min(arr)),
        "max": float(np.max(arr)),
        "ci95_lower": ci["lower"],
        "ci95_upper": ci["upper"],
    }


def _svd_basis(mat: np.ndarray) -> np.ndarray:
    _, _, vt = np.linalg.svd(mat, full_matrices=False)
    return vt.T.copy()  # [128, 128]


def _subspace_cos_mean_sq(q_a: np.ndarray, q_b: np.ndarray) -> float:
    """Mean squared principal cosine = ||Q_a^T Q_b||_F^2 / k in [0, 1]."""
    k = q_a.shape[1]
    m = q_a.T @ q_b
    return float(np.sum(m * m) / k)


def main() -> None:
    t0 = time.perf_counter()
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False
    torch.use_deterministic_algorithms(True)
    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")

    pkg1_sha = sha_file(PKG1_PATH)
    inst.require(pkg1_sha == v1.EXPECTED_PKG1_BINDING_SHA256, "Package 1 SHA drift")
    binding = v1.read_strict_json(PKG1_PATH)
    inst.require(
        binding["development_checkpoints"]["history_count"] == 64
        and binding["split_rule"]["held_out_count"] == 128
        and binding["split_rule"]["held_out_checkpoints_opened_or_bound"] is False
        and binding["split_rule"]["r3_evaluation_panel_opened"] is False,
        "Held-out boundary invariant violated!",
    )

    # Read family tags (target-free!) from candidate_semantic_ids in manifest
    man = v1.read_strict_json(DEV_PUBLIC_DIR / "dev-inference-manifest-v01.json")
    N = 640
    H = 64
    fam_labels = np.array([row[0].split("::")[0] for row in man["candidate_semantic_ids"]])
    inst.require(len(fam_labels) == N and set(fam_labels) == set(FAMILIES), "Unexpected family labels")
    fam_masks = {f: (fam_labels == f) for f in FAMILIES}
    for f, m in fam_masks.items():
        inst.require(int(np.sum(m)) == 160, f"Expected 160 items for {f}")

    # Load target-free dev features
    state_np = np.load(DEV_PUBLIC_DIR / "dev-state-features-v01.npy")
    cand_np = np.load(DEV_PUBLIC_DIR / "dev-candidate-features-v01.npy")
    state_t = torch.from_numpy(state_np.reshape(N * 2, 2048)).to(device=device, dtype=torch.float32)
    cand_t = torch.from_numpy(np.repeat(cand_np[:, None, :, :], 2, axis=1).reshape(N * 2, 4, 2048)).to(
        device=device, dtype=torch.float32
    )

    head_1x = inst.InstrumentedCompatibilityHead().to(device=device, dtype=torch.float32).eval()
    head_half = inst.InstrumentedCompatibilityHead().to(device=device, dtype=torch.float32).eval()

    sealed_raw = np.load(SEALED_RAW_LOGITS_PATH, mmap_mode="r")
    logits_out = np.empty((H, N, 2, len(CONDITIONS), 4), dtype=np.float32)
    max_parity_err = {"intact_1x": 0.0, "intact_half": 0.0, "half_from_1x_full": 0.0, "1x_from_half_full": 0.0}

    rng = np.random.default_rng(2026112602)
    native_eye = torch.eye(128, dtype=torch.float64, device=device)
    two2_pairs = (
        (("exposure_control", "respiratory_monitoring"), ("salinity_control", "vibration_monitoring")),
        (("salinity_control", "vibration_monitoring"), ("exposure_control", "respiratory_monitoring")),
    )

    align_rows: list[dict[str, float]] = []
    history_ids: list[str] = []

    def run_pair(
        z1_sub: torch.Tensor,
        zh_sub: torch.Tensor,
        basis_np: np.ndarray,
        indices: tuple[int, ...],
    ) -> tuple[np.ndarray, np.ndarray]:
        q_t = torch.from_numpy(basis_np).to(device=device, dtype=torch.float64)
        z_a = inst.replace_subspace(zh_sub, z1_sub, q_t, indices)
        z_b = inst.replace_subspace(z1_sub, zh_sub, q_t, indices)
        la = head_half.score(z_a).cpu().numpy()
        lb = head_1x.score(z_b).cpu().numpy()
        return la, lb

    with torch.no_grad():
        for h_idx, hrow in enumerate(binding["development_checkpoints"]["histories"]):
            seed = int(hrow["seed"])
            history_ids.append(f"seed-{seed}")
            m1 = hrow["checkpoints_step120"]["ONE_X"]
            mh = hrow["checkpoints_step120"]["HALF"]
            head_1x.load_state_dict(
                v1.load_verified_r3_step120_checkpoint(Path(m1["absolute_path"]), m1["sha256"], seed, "ONE_X"),
                strict=True,
            )
            head_half.load_state_dict(
                v1.load_verified_r3_step120_checkpoint(Path(mh["absolute_path"]), mh["sha256"], seed, "HALF"),
                strict=True,
            )

            z1_flat = head_1x.activate(state_t, cand_t)  # [N*2, 4, 128]
            zh_flat = head_half.activate(state_t, cand_t)
            z1_nv = z1_flat.reshape(N, 2, 4, 128)
            zh_nv = zh_flat.reshape(N, 2, 4, 128)

            # Baseline intact & full conditions
            l_i1 = head_1x.score(z1_flat).cpu().numpy().reshape(N, 2, 4)
            l_ih = head_half.score(zh_flat).cpu().numpy().reshape(N, 2, 4)
            l_af = head_half.score(z1_flat).cpu().numpy().reshape(N, 2, 4)
            l_bf = head_1x.score(zh_flat).cpu().numpy().reshape(N, 2, 4)

            for name, arr, s_idx in (
                ("intact_1x", l_i1, 0),
                ("intact_half", l_ih, 1),
                ("half_from_1x_full", l_af, 10),
                ("1x_from_half_full", l_bf, 11),
            ):
                logits_out[h_idx, :, :, COND_IDX[name], :] = arr
                max_parity_err[name] = max(
                    max_parity_err[name], float(np.max(np.abs(arr - sealed_raw[h_idx, :, :, s_idx, :])))
                )

            diff_nv = (z1_nv - zh_nv).cpu().numpy().astype(np.float64)  # [N, 2, 4, 128]

            # Draw one per-history random orthonormal basis for fair within-history controls
            q_rand, _ = np.linalg.qr(rng.standard_normal((128, 16)))

            # 1. LOFO (fit on 3 families, evaluate on 1 unseen family)
            for test_fam in FAMILIES:
                test_mask = fam_masks[test_fam]
                fit_mask = ~test_mask
                fit_diff = diff_nv[fit_mask].reshape(-1, 128)
                fit_cdiff = fit_diff - fit_diff.mean(axis=0, keepdims=True)

                q_diff = _svd_basis(fit_diff)
                q_cdiff = _svd_basis(fit_cdiff)

                unit_rms = np.sqrt(np.mean(fit_diff * fit_diff, axis=0))
                top16_nat = tuple(int(i) for i in np.argsort(-unit_rms)[:16])

                test_idx_t = torch.from_numpy(np.where(test_mask)[0]).to(device=device)
                z1_te = z1_nv[test_idx_t].reshape(-1, 4, 128)
                zh_te = zh_nv[test_idx_t].reshape(-1, 4, 128)
                te_idx = np.where(test_mask)[0]

                for k in (1, 2, 4, 8, 16):
                    la, lb = run_pair(z1_te, zh_te, q_diff, tuple(range(k)))
                    logits_out[h_idx, te_idx, :, COND_IDX[f"lofo_diffsvd_k{k}_A"], :] = la.reshape(-1, 2, 4)
                    logits_out[h_idx, te_idx, :, COND_IDX[f"lofo_diffsvd_k{k}_B"], :] = lb.reshape(-1, 2, 4)

                for k in (2, 4, 8, 16):
                    la, lb = run_pair(z1_te, zh_te, q_cdiff, tuple(range(k)))
                    logits_out[h_idx, te_idx, :, COND_IDX[f"lofo_cdiffsvd_k{k}_A"], :] = la.reshape(-1, 2, 4)
                    logits_out[h_idx, te_idx, :, COND_IDX[f"lofo_cdiffsvd_k{k}_B"], :] = lb.reshape(-1, 2, 4)

                    la, lb = run_pair(z1_te, zh_te, q_rand, tuple(range(k)))
                    logits_out[h_idx, te_idx, :, COND_IDX[f"lofo_rand_k{k}_A"], :] = la.reshape(-1, 2, 4)
                    logits_out[h_idx, te_idx, :, COND_IDX[f"lofo_rand_k{k}_B"], :] = lb.reshape(-1, 2, 4)

                z_a = inst.replace_subspace(zh_te, z1_te, native_eye, top16_nat)
                z_b = inst.replace_subspace(z1_te, zh_te, native_eye, top16_nat)
                logits_out[h_idx, te_idx, :, COND_IDX["lofo_natrms_k16_A"], :] = (
                    head_half.score(z_a).cpu().numpy().reshape(-1, 2, 4)
                )
                logits_out[h_idx, te_idx, :, COND_IDX["lofo_natrms_k16_B"], :] = (
                    head_1x.score(z_b).cpu().numpy().reshape(-1, 2, 4)
                )

            # 2. Disjoint 2-vs-2 cross-family transfer + cross-family subspace alignment
            q_half_bases: list[np.ndarray] = []
            for fit_fams, te_fams in two2_pairs:
                fit_mask = fam_masks[fit_fams[0]] | fam_masks[fit_fams[1]]
                te_mask = fam_masks[te_fams[0]] | fam_masks[te_fams[1]]
                q_fit = _svd_basis(diff_nv[fit_mask].reshape(-1, 128))
                q_half_bases.append(q_fit)

                te_idx = np.where(te_mask)[0]
                te_idx_t = torch.from_numpy(te_idx).to(device=device)
                z1_te = z1_nv[te_idx_t].reshape(-1, 4, 128)
                zh_te = zh_nv[te_idx_t].reshape(-1, 4, 128)

                for k in (2, 4, 8, 16):
                    la, lb = run_pair(z1_te, zh_te, q_fit, tuple(range(k)))
                    logits_out[h_idx, te_idx, :, COND_IDX[f"two2_diffsvd_k{k}_A"], :] = la.reshape(-1, 2, 4)
                    logits_out[h_idx, te_idx, :, COND_IDX[f"two2_diffsvd_k{k}_B"], :] = lb.reshape(-1, 2, 4)
                for k in (4, 8):
                    la, lb = run_pair(z1_te, zh_te, q_rand, tuple(range(k)))
                    logits_out[h_idx, te_idx, :, COND_IDX[f"two2_rand_k{k}_A"], :] = la.reshape(-1, 2, 4)
                    logits_out[h_idx, te_idx, :, COND_IDX[f"two2_rand_k{k}_B"], :] = lb.reshape(-1, 2, 4)

            qa, qb = q_half_bases[0], q_half_bases[1]
            align_rows.append(
                {
                    "cos2_k1": _subspace_cos_mean_sq(qa[:, :1], qb[:, :1]),
                    "cos2_k2": _subspace_cos_mean_sq(qa[:, :2], qb[:, :2]),
                    "cos2_k4": _subspace_cos_mean_sq(qa[:, :4], qb[:, :4]),
                    "cos2_k8": _subspace_cos_mean_sq(qa[:, :8], qb[:, :8]),
                }
            )

    for name, err in max_parity_err.items():
        inst.require(err <= 1e-5, f"Parity error on {name}: {err}")

    # Phase A Commit
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    logits_path = OUT_DIR / "cross-family-logits-v01.npy"
    np.save(logits_path, logits_out)
    logits_sha = sha_file(logits_path)
    commit_doc = {
        "schema": "jev-l1-stage-b-dev-cross-family-commitment-v01",
        "status": "TARGET_FREE_CROSS_FAMILY_PREDICTIONS_COMMITTED",
        "observed_utc": datetime.now(timezone.utc).isoformat(),
        "device": str(device),
        "held_out_checkpoints_opened_or_bound": False,
        "r3_evaluation_panel_opened": False,
        "condition_names": list(CONDITIONS),
        "logits_shape": list(logits_out.shape),
        "logits_sha256": logits_sha,
        "sealed_raw_logits_parity_max_abs_err": max_parity_err,
    }
    commit_path = OUT_DIR / "cross-family-commitment-v01.json"
    commit_path.write_text(json.dumps(commit_doc, indent=2) + "\n", encoding="utf-8")
    commit_sha = sha_file(commit_path)

    # Phase B Reveal & Scoring
    inst.require(sha_file(logits_path) == logits_sha, "Post-commit logits hash mismatch!")
    pairs = man["dev_fit_role_pairs"]
    cids = man["candidate_semantic_ids"]
    old_idx = np.array([cids[i].index(pairs[i]["old_semantic_id"]) for i in range(N)], dtype=np.int64)
    new_idx = np.array([cids[i].index(pairs[i]["new_semantic_id"]) for i in range(N)], dtype=np.int64)

    l64 = np.load(logits_path).astype(np.float64)
    l_new = np.take_along_axis(l64, new_idx.reshape(1, N, 1, 1, 1), axis=4)[..., 0]
    l_old = np.take_along_axis(l64, old_idx.reshape(1, N, 1, 1, 1), axis=4)[..., 0]
    s_cell = (l_new[:, :, 1, :] - l_old[:, :, 1, :]) - (l_new[:, :, 0, :] - l_old[:, :, 0, :])
    s_hist = s_cell.mean(axis=1)  # [64, C]

    sealed_ana = v1.read_strict_json(SEALED_DEV_ANALYSIS_PATH)
    sealed_ph = sealed_ana["metrics"]["per_history"]
    ana_parity = {"S_1X": 0.0, "S_HALF": 0.0, "A_full": 0.0, "B_full": 0.0}

    probe_keys = [
        "lofo_diffsvd_k1",
        "lofo_diffsvd_k2",
        "lofo_diffsvd_k4",
        "lofo_diffsvd_k8",
        "lofo_diffsvd_k16",
        "lofo_cdiffsvd_k2",
        "lofo_cdiffsvd_k4",
        "lofo_cdiffsvd_k8",
        "lofo_cdiffsvd_k16",
        "lofo_natrms_k16",
        "lofo_rand_k2",
        "lofo_rand_k4",
        "lofo_rand_k8",
        "lofo_rand_k16",
        "two2_diffsvd_k2",
        "two2_diffsvd_k4",
        "two2_diffsvd_k8",
        "two2_diffsvd_k16",
        "two2_rand_k4",
        "two2_rand_k8",
    ]

    per_hist: list[dict[str, Any]] = []
    for h in range(H):
        sh = s_hist[h]
        s_1x = float(sh[COND_IDX["intact_1x"]])
        s_hf = float(sh[COND_IDX["intact_half"]])
        denom = s_1x - s_hf
        a_full = float(sh[COND_IDX["half_from_1x_full"]]) - s_hf
        b_full = float(sh[COND_IDX["1x_from_half_full"]]) - s_1x

        ana_parity["S_1X"] = max(ana_parity["S_1X"], abs(s_1x - float(sealed_ph[h]["S_1X"])))
        ana_parity["S_HALF"] = max(ana_parity["S_HALF"], abs(s_hf - float(sealed_ph[h]["S_HALF"])))
        ana_parity["A_full"] = max(ana_parity["A_full"], abs(a_full - float(sealed_ph[h]["A_full"])))
        ana_parity["B_full"] = max(ana_parity["B_full"], abs(b_full - float(sealed_ph[h]["B_full"])))

        row: dict[str, Any] = {
            "history_id": history_ids[h],
            "denom": denom,
            "eligible_0040": denom >= ana.DENOM_FLOOR,
            "A_full": a_full,
            "B_full": b_full,
            "align": align_rows[h],
            "raw": {},
            "shares": {},
        }
        for pk in probe_keys:
            av = float(sh[COND_IDX[f"{pk}_A"]]) - s_hf
            bv = float(sh[COND_IDX[f"{pk}_B"]]) - s_1x
            row["raw"][f"{pk}_A"] = av
            row["raw"][f"{pk}_negB"] = -bv
            if denom >= ana.DENOM_FLOOR:
                row["shares"][f"{pk}_A"] = av / denom
                row["shares"][f"{pk}_negB"] = -bv / denom
        per_hist.append(row)

    for k, err in ana_parity.items():
        inst.require(err <= 1e-6, f"Analysis parity error on {k}: {err}")

    elig = [r for r in per_hist if r["eligible_0040"]]

    # Per-family held-out LOFO breakdown on k=4 & k=8 vs random
    per_family_lofo: dict[str, Any] = {}
    for f in FAMILIES:
        fm = fam_masks[f]
        sf = s_cell[:, fm, :].mean(axis=1)  # [64, C]
        f_elig = []
        for h in range(H):
            d_f = float(sf[h, COND_IDX["intact_1x"]] - sf[h, COND_IDX["intact_half"]])
            if d_f >= ana.DENOM_FLOOR:
                f_elig.append(
                    {
                        "A_full": float(sf[h, COND_IDX["half_from_1x_full"]] - sf[h, COND_IDX["intact_half"]]) / d_f,
                        "k4_A": float(sf[h, COND_IDX["lofo_diffsvd_k4_A"]] - sf[h, COND_IDX["intact_half"]]) / d_f,
                        "k8_A": float(sf[h, COND_IDX["lofo_diffsvd_k8_A"]] - sf[h, COND_IDX["intact_half"]]) / d_f,
                        "rnd8_A": float(sf[h, COND_IDX["lofo_rand_k8_A"]] - sf[h, COND_IDX["intact_half"]]) / d_f,
                    }
                )
        per_family_lofo[f] = {
            "elig_count": len(f_elig),
            "A_full_share": summarize([x["A_full"] for x in f_elig]) if f_elig else None,
            "k4_A_share": summarize([x["k4_A"] for x in f_elig]) if f_elig else None,
            "k8_A_share": summarize([x["k8_A"] for x in f_elig]) if f_elig else None,
            "rnd8_A_share": summarize([x["rnd8_A"] for x in f_elig]) if f_elig else None,
        }

    summary = {
        "schema": "jev-l1-stage-b-dev-cross-family-analysis-v01",
        "status": "DEV_CROSS_FAMILY_TRANSFER_COMPLETE",
        "observed_utc": datetime.now(timezone.utc).isoformat(),
        "elapsed_seconds": round(time.perf_counter() - t0, 3),
        "held_out_checkpoints_opened_or_bound": False,
        "r3_evaluation_panel_opened": False,
        "commitment_sha256": commit_sha,
        "logits_sha256": logits_sha,
        "sealed_dev_analysis_parity_max_abs_err": ana_parity,
        "elig_shares": {
            sk: summarize([r["shares"][sk] for r in elig])
            for pk in probe_keys
            for sk in (f"{pk}_A", f"{pk}_negB")
        },
        "all64_raw": {
            sk: summarize([r["raw"][sk] for r in per_hist])
            for pk in probe_keys
            for sk in (f"{pk}_A", f"{pk}_negB")
        },
        "subspace_alignment_elig38": {
            k: summarize([r["align"][k] for r in elig]) for k in ("cos2_k1", "cos2_k2", "cos2_k4", "cos2_k8")
        },
        "per_family_lofo": per_family_lofo,
    }
    ana_path = OUT_DIR / "cross-family-analysis-v01.json"
    ana_path.write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")

    print(f"STATUS: {summary['status']} in {summary['elapsed_seconds']}s on {device}")
    print(f"PARITY_RAW: {max_parity_err}")
    print(f"PARITY_ANA: {ana_parity}")

    print("\n=== CROSS-FAMILY SUBSPACE ALIGNMENT between disjoint 2-family halves (ELIG38) ===")
    for k, s in summary["subspace_alignment_elig38"].items():
        rnd = int(k.split("_k")[1]) / 128.0
        print(f"  {k}: med={s['median']:.4f} mean={s['mean']:.4f} [p10={s['p10']:.4f}, p90={s['p90']:.4f}] (random={rnd:.4f})")

    print("\n=== OUT-OF-FAMILY TRANSFER ON ELIG38 (n=38, share of |D|) ===")
    for pk in probe_keys:
        sa = summary["elig_shares"][f"{pk}_A"]
        sb = summary["elig_shares"][f"{pk}_negB"]
        print(
            f"  {pk:20s} | A: med={sa['median']:+.4f} CI95=[{sa['ci95_lower']:+.4f},{sa['ci95_upper']:+.4f}] "
            f"|| -B: med={sb['median']:+.4f} CI95=[{sb['ci95_lower']:+.4f},{sb['ci95_upper']:+.4f}]"
        )

    print("\n=== ALL64 RAW OUT-OF-FAMILY TRANSFER (A_full med=+0.05876, -B_full med=+0.05883) ===")
    for pk in ["lofo_diffsvd_k2", "lofo_diffsvd_k4", "lofo_diffsvd_k8", "lofo_diffsvd_k16", "lofo_rand_k8", "lofo_rand_k16", "two2_diffsvd_k4", "two2_diffsvd_k8", "two2_rand_k8"]:
        sa = summary["all64_raw"][f"{pk}_A"]
        sb = summary["all64_raw"][f"{pk}_negB"]
        print(
            f"  {pk:20s} | A: med={sa['median']:+.5f} CI95=[{sa['ci95_lower']:+.5f},{sa['ci95_upper']:+.5f}] "
            f"|| -B: med={sb['median']:+.5f}"
        )

    print("\n=== PER-UNSEEN-FAMILY LOFO BREAKDOWN ===")
    for f, info in per_family_lofo.items():
        print(
            f"  {f:24s} (elig={info['elig_count']:2d}/64) | "
            f"k4_A={info['k4_A_share']['median']:+.4f} k8_A={info['k8_A_share']['median']:+.4f} "
            f"vs rnd8={info['rnd8_A_share']['median']:+.4f} (A_full={info['A_full_share']['median']:+.4f})"
        )


if __name__ == "__main__":
    main()
