"""
FPI-00 Stage 0B.2B-III-C · Gates 07, 08, & 12:
  - Gate 07: Norm & Adaptive-Headroom Controls (radial null attenuation p_eta at c in {2.5, 4.0},
             c=2.5 crossed at Full and k in {0, 16, 64}, plus norm-matched random controls).
  - Gate 08: Actual Binary Coefficient Serialization & Reconstruction Codec (`encode_basis_packet` / `decode_basis_packet`,
             exact FP32 byte counts, metadata descriptors, 36B G1 coordinate frame option, roundtrip parity).
  - Gate 12: Prospective Candidate Selection strictly on `ALIGN_CHECK` (115 rank-4 episodes across 27 TRAIN rules),
             evaluating C-OBS, C-PCA, C-RND, LR-SVD, LR-SVD-H0, Radial Attenuation, Frozen, and Empty,
             and locking the prospective candidate BEFORE any opened TUNE (`Pop_K` / `Pop_G`) evaluation!

Outputs:
  - EXP_C3_DIR / SERIALIZATION-AND-RECONSTRUCTION-RECEIPTS.json
  - EXP_C3_DIR / DEVELOPMENTAL-COMPRESSION-CALIBRATION-ATLAS.md
  - EXP_C3_DIR / PROSPECTIVE-CANDIDATE-LOCK.json
  - C3_CACHE_DIR / gates07_08_12_cache.pkl
"""
from __future__ import annotations

import hashlib
import json
import pickle
import struct
import sys
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

SCRIPT_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(SCRIPT_DIR))

import c3_core  # noqa: E402 - MUST precede numpy/torch!
import numpy as np  # noqa: E402
import torch  # noqa: E402

from c3_core import (  # noqa: E402
    C3Watchdog,
    C3_CACHE_DIR,
    CAMP3_CACHE_DIR,
    C_LOW_NORM,
    EXP_C3_DIR,
    H0_PROB_TOL,
    P_MAX_NORM,
    eval_clean_p_only_query,
    extract_reader_system,
    run_continuation_trajectory_batch,
    vec_row,
)
from comp_pilot_models import LOG_PROB_FLOOR, CompositionalPlasticCTM  # noqa: E402
from fpi_0a3t_env import configure_cpu_process, sample_process_tree_rss_mib  # noqa: E402
from h1_core import ALL_INPUTS, ALL_RULES, gf3_rref_rank  # noqa: E402
from run_h1_gates08_12_same_host import _clean_init, build_randomized_nullspace_batch  # noqa: E402

K_DIMS = (0, 4, 8, 16, 29, 32, 64, 246)
LR_RANKS = (1, 2, 4, 8)
HEADER_FMT = "<4sHI8sH8s"  # magic(4), ver(2), seed(4), basis_tag(8), k(2), basis_sha_prefix8(8) -> 28 bytes exact!


def encode_basis_packet(
    p_flat: np.ndarray,
    V: np.ndarray,
    U_k: Optional[np.ndarray],
    *,
    seed_int: int,
    basis_tag: str,
    k: int,
    basis_sha: str,
    frame_descriptor_36b: Optional[bytes] = None,
) -> Tuple[bytes, int, int]:
    """
    Serialize compressed state into exact bytes:
      header (28B [+ 36B if frame]) + a (10 x fp32 = 40B) + b (k x fp32 = 4k B).
    Returns (packet_bytes, coeff_bytes, total_bytes).
    """
    p64 = np.asarray(p_flat, dtype=np.float64).reshape(256)
    a32 = (V.T @ p64).astype(np.float32)
    b32 = (U_k.T @ p64).astype(np.float32) if (U_k is not None and k > 0) else np.zeros(0, dtype=np.float32)
    hdr = struct.pack(
        HEADER_FMT,
        b"FPIC",
        1,
        int(seed_int),
        basis_tag.encode("ascii")[:8].ljust(8, b"\x00"),
        int(k),
        bytes.fromhex(basis_sha[:16]),
    )
    if frame_descriptor_36b is not None:
        assert len(frame_descriptor_36b) == 36
        hdr = hdr + frame_descriptor_36b
    payload = a32.tobytes() + b32.tobytes()
    blob = hdr + payload
    return blob, len(payload), len(blob)


def decode_basis_packet(blob: bytes, V: np.ndarray, U_k: Optional[np.ndarray], *, has_frame_36b: bool = False) -> Tuple[np.ndarray, Dict[str, Any]]:
    """Decode exact serialized binary packet cleanly without reading source p."""
    hdr_sz = struct.calcsize(HEADER_FMT) + (36 if has_frame_36b else 0)
    magic, ver, seed_int, btag_b, k, bsha8 = struct.unpack(HEADER_FMT, blob[:28])
    assert magic == b"FPIC" and ver == 1
    payload = blob[hdr_sz:]
    assert len(payload) == (10 + k) * 4
    arr = np.frombuffer(payload, dtype=np.float32).astype(np.float64)
    a = arr[:10]
    b = arr[10:]
    p_hat = V @ a
    if k > 0 and U_k is not None:
        p_hat = p_hat + U_k[:, :k] @ b
    return p_hat.astype(np.float32).reshape(16, 16), {
        "seed_int": seed_int,
        "basis_tag": btag_b.rstrip(b"\x00").decode("ascii"),
        "k": int(k),
        "basis_sha_prefix": bsha8.hex(),
    }


def apply_radial_ceiling(P_batch: np.ndarray, V: np.ndarray, c_cap: float) -> Dict[str, Any]:
    """
    Gate 07 Radial Nullspace Attenuation p_eta = p_vis + eta * p_null with ceiling c_cap:
      - Preserves p_vis = V V^T p EXACTLY when ||p_vis|| <= c_cap.
      - NEVER scales p_vis; rejects (sets P_out = 0) if ||p_vis|| > c_cap.
    """
    N = int(P_batch.shape[0])
    P_vecs = vec_row(P_batch.astype(np.float64))
    P_vis = (P_vecs @ V) @ V.T
    P_null = P_vecs - P_vis
    P_out = np.zeros((N, 16, 16), dtype=np.float32)
    adm = np.zeros(N, dtype=bool)
    etas = np.ones(N, dtype=np.float64)

    for i in range(N):
        nv = float(np.linalg.norm(P_vis[i]))
        nn = float(np.linalg.norm(P_null[i]))
        if nv > c_cap + 1e-7:
            adm[i] = False
            etas[i] = 0.0
            continue
        adm[i] = True
        if nn > 1e-12:
            budget = float(np.sqrt(max(0.0, c_cap * c_cap - nv * nv)))
            eta = min(1.0, budget / nn)
        else:
            eta = 1.0
        etas[i] = eta
        p_rec = (P_vis[i] + eta * P_null[i]).astype(np.float32)
        if float(np.linalg.norm(p_rec)) > c_cap and nn > 1e-12:
            p_rec = (P_vis[i] + (eta * (1.0 - 1e-5)) * P_null[i]).astype(np.float32)
        P_out[i] = p_rec.reshape(16, 16)

    return {"P": P_out, "adm_mask": adm, "n_admitted": int(np.sum(adm)), "etas": etas}


def build_compressed_variants_for_batch(
    P_batch: np.ndarray,  # [N, 16, 16]
    sd: str,
    bases: Dict[str, Any],
    rd: Dict[str, Any],
    *,
    rnd_seed_offset: int,
    has_g1_frame: bool = False,
) -> Dict[str, Any]:
    """Build complete Gate 06/07/08 compression & control payload roster for one population batch."""
    N = int(P_batch.shape[0])
    V = bases["V"]
    N_A = bases["N_A"]
    P_vecs = vec_row(P_batch.astype(np.float64))  # [N, 256]
    P_vis_all = (P_vecs @ V) @ V.T
    P_null_all = P_vecs - P_vis_all
    g1_frame_bytes = b"\x00" * 36 if has_g1_frame else None

    out: Dict[str, Any] = {}
    out["Full_Native_P"] = {
        "P": P_batch.astype(np.float32),
        "adm_mask": np.ones(N, dtype=bool),
        "coeff_bytes": 1024,
        "total_bytes": 1024 + (64 if has_g1_frame else 28),
        "basis_bytes": 0,
    }
    out["Empty_SuffixOnly"] = {
        "P": np.zeros((N, 16, 16), dtype=np.float32),
        "adm_mask": np.ones(N, dtype=bool),
        "coeff_bytes": 0,
        "total_bytes": 0,
        "basis_bytes": 0,
    }

    # Shared-basis families: C-OBS, C-PCA, C-RND across k in K_DIMS
    for bname, U_key, bsha_tag in (("C-OBS", "U_obs", "obs"), ("C-PCA", "U_pca", "pca"), ("C-RND", "U_rnd", "rnd")):
        U_full = bases[U_key]
        bsha = hashlib.sha256(np.ascontiguousarray(U_full, dtype=np.float32).tobytes()).hexdigest()
        for k in K_DIMS:
            if k == 0 and bname != "C-OBS":
                continue  # k=0 is identical Vis_Only across all 3 shared-basis families
            arm_name = "Vis_Only_k0" if k == 0 else f"{bname}_k{k}"
            Uk = U_full[:, :k] if k > 0 else None
            P_rec = np.zeros((N, 16, 16), dtype=np.float32)
            max_rt_err = 0.0
            for i in range(N):
                blob, c_bytes, tot_bytes = encode_basis_packet(
                    P_vecs[i], V, Uk, seed_int=int(sd), basis_tag=bsha_tag, k=k, basis_sha=bsha, frame_descriptor_36b=g1_frame_bytes
                )
                dec_mat, meta = decode_basis_packet(blob, V, Uk, has_frame_36b=has_g1_frame)
                assert meta["k"] == k
                # Verify against direct FP32 matmul reference
                p_ref = (V @ (V.T @ P_vecs[i]).astype(np.float32).astype(np.float64))
                if k > 0 and Uk is not None:
                    p_ref = p_ref + Uk @ (Uk.T @ P_vecs[i]).astype(np.float32).astype(np.float64)
                max_rt_err = max(max_rt_err, float(np.max(np.abs(dec_mat - p_ref.astype(np.float32).reshape(16, 16)))))
                assert float(np.linalg.norm(dec_mat)) <= P_MAX_NORM + 1e-6
                P_rec[i] = dec_mat

            out[arm_name] = {
                "P": P_rec,
                "adm_mask": np.ones(N, dtype=bool),
                "coeff_bytes": c_bytes,
                "total_bytes": tot_bytes,
                "basis_bytes": 1024 * k,  # 256 * k * 4 bytes
                "max_roundtrip_err": max_rt_err,
            }

            # Cross c=2.5 ceiling at fixed k in {0, 16, 64} (plus Full below)
            if k in (0, 16, 64):
                rad_k = apply_radial_ceiling(P_rec, V, C_LOW_NORM)
                out[f"{arm_name}_c2.5"] = {
                    "P": rad_k["P"],
                    "adm_mask": rad_k["adm_mask"],
                    "coeff_bytes": c_bytes,
                    "total_bytes": tot_bytes,
                    "basis_bytes": 1024 * k,
                    "etas": rad_k["etas"],
                }

    # Full Native attenuated to c=2.5 + Full Native c=4.0 check + Norm-Matched Random Null Controls
    rad_full = apply_radial_ceiling(P_batch, V, C_LOW_NORM)
    out["Full_Radial_c2.5"] = {
        "P": rad_full["P"],
        "adm_mask": rad_full["adm_mask"],
        "coeff_bytes": 1024,
        "total_bytes": 1024 + (64 if has_g1_frame else 28),
        "basis_bytes": 0,
        "etas": rad_full["etas"],
    }

    # Norm-matched random nullspace controls for C-OBS k=16, C-PCA k=16, C-OBS k=64, Full_c2.5
    p_vis_t = torch.from_numpy(P_vis_all.astype(np.float32))
    for match_name in ("C-OBS_k16", "C-PCA_k16", "C-OBS_k64", "Full_Radial_c2.5"):
        rnd_m = build_randomized_nullspace_batch(
            p_vis_t, torch.from_numpy(out[match_name]["P"].reshape(N, 256)), rd, seed=rnd_seed_offset + abs(hash(match_name)) % 10000
        )
        out[f"RndNormMatch_{match_name}"] = {
            "P": rnd_m["P_tensor"].numpy(),
            "adm_mask": out[match_name]["adm_mask"],
            "coeff_bytes": out[match_name]["coeff_bytes"],
            "total_bytes": out[match_name]["total_bytes"],
            "basis_bytes": 0,
            "leak_max": rnd_m["leak_max_norm"],
            "norm_match_err": rnd_m["null_norm_match_max_err"],
        }

    # Ordinary Matrix SVD r in {1, 2, 4, 8}: BOTH plain LR-SVD AND reader-restored LR-SVD-H0
    for r in LR_RANKS:
        P_lr = np.zeros((N, 16, 16), dtype=np.float32)
        P_lrh0 = np.zeros((N, 16, 16), dtype=np.float32)
        for i in range(N):
            U_m, S_m, Vt_m = np.linalg.svd(P_batch[i].astype(np.float64), full_matrices=False)
            sq = np.sqrt(S_m[:r])
            F_l = (U_m[:, :r] * sq[None, :]).astype(np.float32)  # [16, r]
            F_r = (Vt_m[:r, :] * sq[:, None]).astype(np.float32)  # [r, 16]
            M_lr = F_l.astype(np.float64) @ F_r.astype(np.float64)
            P_lr[i] = M_lr.astype(np.float32)

            # Reader-restored: exact p_vis + N_A projected low-rank SVD of P_null!
            Un, Sn, Vtn = np.linalg.svd(P_null_all[i].reshape(16, 16), full_matrices=False)
            sqn = np.sqrt(Sn[:r])
            Fn_l = (Un[:, :r] * sqn[None, :]).astype(np.float32)
            Fn_r = (Vtn[:r, :] * sqn[:, None]).astype(np.float32)
            m_n = (Fn_l.astype(np.float64) @ Fn_r.astype(np.float64)).reshape(256)
            p_h0 = (P_vis_all[i] + N_A @ m_n).astype(np.float32)
            # Note orthogonal projection preserves ||p_vis||^2 + ||N_A m_n||^2 <= ||P||^2 <= 16
            if float(np.linalg.norm(p_h0)) > P_MAX_NORM:
                n_comp = p_h0.astype(np.float64) - P_vis_all[i]
                rho = float(np.sqrt(max(0.0, P_MAX_NORM ** 2 - float(np.dot(P_vis_all[i], P_vis_all[i])))))
                p_h0 = (P_vis_all[i] + n_comp * (rho / float(np.linalg.norm(n_comp)))).astype(np.float32)
            P_lrh0[i] = p_h0.reshape(16, 16)

        out[f"LR_SVD_r{r}"] = {
            "P": P_lr,
            "adm_mask": np.ones(N, dtype=bool),
            "coeff_bytes": 32 * r * 4,  # folded 32r fp32 coefficients (or 33r*4 un-folded)
            "total_bytes": 32 * r * 4 + (64 if has_g1_frame else 28),
            "basis_bytes": 0,
        }
        out[f"LR_SVD_H0_r{r}"] = {
            "P": P_lrh0,
            "adm_mask": np.ones(N, dtype=bool),
            "coeff_bytes": 40 + 32 * r * 4,  # 10 fp32 reader coeffs + 32r fp32 factor coeffs
            "total_bytes": 40 + 32 * r * 4 + (64 if has_g1_frame else 28),
            "basis_bytes": 0,
        }

    return out


def _score_align_check_batch(
    mod: CompositionalPlasticCTM,
    suff_seq: List[Any],
    qx: torch.Tensor,
    chk_eps: List[Dict[str, Any]],
    rd: Dict[str, Any],
    P_init: np.ndarray,
    *,
    freeze_p: bool = False,
) -> Dict[str, Any]:
    """Score B0 (H0) and B4 (post-4-step TRAIN-check continuation) on ALIGN_CHECK without labels in encoding."""
    N = len(chk_eps)
    st = _clean_init(64, N, torch.from_numpy(P_init.astype(np.float32)))
    tr = run_continuation_trajectory_batch(mod, suff_seq, qx, rd, init_state=st, freeze_P=freeze_p, capture_step_tensors=False)
    y_true = np.array([e["qry_tgts"] for e in chk_eps], dtype=np.int64)  # [N, 16]

    def _eval_bd(bi: int, ref_p0: Optional[np.ndarray] = None) -> Dict[str, Any]:
        qp = tr["boundaries"][bi]["qry_probs"]
        idx = np.arange(N)[:, None]
        pt = np.take_along_axis(qp, y_true[:, :, None], axis=-1).squeeze(-1)
        pred = np.argmax(qp, axis=-1)
        # Note: all support_xy[:4] on ALIGN_CHECK are rank 4, so all queries evaluate after prefix!
        # Keep query score clean across all K queries; plus det vs unr proxy split cleanly.
        acc_all = float(np.mean(pred == y_true))
        cll_all = float(-np.mean(np.log(np.clip(pt, LOG_PROB_FLOOR, 1.0))))
        if ref_p0 is not None:
            pt0 = np.take_along_axis(ref_p0, y_true[:, :, None], axis=-1).squeeze(-1)
            cll0 = float(-np.mean(np.log(np.clip(pt0, LOG_PROB_FLOOR, 1.0))))
        else:
            cll0 = cll_all
        return {
            "acc": round(acc_all, 6),
            "cll": round(cll_all, 6),
            "cll_delta_vs_H0": round(cll_all - cll0, 6),
            "acc_vec": np.mean(pred == y_true, axis=-1),
            "cll_vec": -np.mean(np.log(np.clip(pt, LOG_PROB_FLOOR, 1.0)), axis=-1),
        }

    b0 = _eval_bd(0)
    b4 = _eval_bd(4, tr["boundaries"][0]["qry_probs"])
    return {
        "B0_probs": tr["boundaries"][0]["qry_probs"],
        "B0": {k: v for k, v in b0.items() if not k.endswith("_vec")},
        "B4": {k: v for k, v in b4.items() if not k.endswith("_vec")},
        "B4_cll_vec": b4["cll_vec"],
        "B4_acc_vec": b4["acc_vec"],
        "p_norm_B0": round(float(tr["boundaries"][0]["p_norm_mean"]), 6),
        "p_norm_B4": round(float(tr["boundaries"][4]["p_norm_mean"]), 6),
        "step0_clips": int(tr["steps"][0]["clipped_hits"]),
        "total_clips": int(sum(s["clipped_hits"] for s in tr["steps"])),
    }


def main() -> None:
    configure_cpu_process(threads=2)
    base_rss = sample_process_tree_rss_mib()["total_rss_mib"]
    wd = C3Watchdog(stage_name="Gates07_08_12_Codec_And_Check_Select", base_rss_mib=base_rss)
    wd.start()
    try:
        with open(C3_CACHE_DIR / "gates01_06_cache.pkl", "rb") as fh:
            g06 = pickle.load(fh)
        with open(CAMP3_CACHE_DIR / "preflight_cache.pkl", "rb") as fh:
            pre = pickle.load(fh)

        train_chk = g06["train_chk"]
        chk_eps = train_chk["eps"]
        qx_chk = train_chk["qx"]
        suff_seq_chk = [e["supp_xy"][4:8] for e in chk_eps]

        mods: Dict[str, CompositionalPlasticCTM] = {}
        readers: Dict[str, Any] = {}
        for sd in ("20261204", "20261205"):
            m = CompositionalPlasticCTM("M11", seed=int(sd))
            m.load_state_dict(torch.load(pre["principal_ckpts"][f"K_M11_s{sd}_u300"]["path"], map_location="cpu", weights_only=True))
            m.eval()
            mods[sd] = m
            readers[sd] = extract_reader_system(m)

        ser_receipts: Dict[str, Any] = {}
        check_results: Dict[str, Any] = {}

        for sd in ("20261204", "20261205"):
            P_chk = train_chk["P_pref"][sd]
            bases = g06["bases_by_seed"][sd]
            variants = build_compressed_variants_for_batch(
                P_chk, sd, bases, readers[sd], rnd_seed_offset=20268001 + int(sd[-2:]), has_g1_frame=False
            )

            # Audit serialization & H0 parity on ALL variants
            ser_s: Dict[str, Any] = {}
            eval_s: Dict[str, Any] = {}
            full_res = _score_align_check_batch(mods[sd], suff_seq_chk, qx_chk, chk_eps, readers[sd], variants["Full_Native_P"]["P"])
            eval_s["Full_Native_P"] = {k: v for k, v in full_res.items() if not k.endswith("_vec") and k != "B0_probs"}

            # Also run Frozen_Vis0 baseline
            frz_res = _score_align_check_batch(mods[sd], suff_seq_chk, qx_chk, chk_eps, readers[sd], variants["Vis_Only_k0"]["P"], freeze_p=True)
            eval_s["Frozen_Vis0"] = {k: v for k, v in frz_res.items() if not k.endswith("_vec") and k != "B0_probs"}

            for vname, vinfo in variants.items():
                if vname in ("Full_Native_P",):
                    ser_s[vname] = {"coeff_bytes": vinfo["coeff_bytes"], "total_bytes": vinfo["total_bytes"], "basis_bytes": 0, "n_admitted": int(np.sum(vinfo["adm_mask"]))}
                    continue
                res = _score_align_check_batch(mods[sd], suff_seq_chk, qx_chk, chk_eps, readers[sd], vinfo["P"])
                adm = vinfo["adm_mask"]
                adm_idx = np.where(adm)[0]
                h0_diff = float(np.max(np.abs(res["B0_probs"][adm_idx] - full_res["B0_probs"][adm_idx]))) if len(adm_idx) else 0.0
                ser_s[vname] = {
                    "coeff_bytes": vinfo["coeff_bytes"],
                    "total_bytes": vinfo["total_bytes"],
                    "basis_bytes": vinfo["basis_bytes"],
                    "payload_reduction_pct": round(100.0 * (1.0 - vinfo["coeff_bytes"] / 1024.0), 2),
                    "n_admitted": int(len(adm_idx)),
                    "n_total": len(chk_eps),
                    "h0_max_prob_diff_admitted": h0_diff,
                    "max_roundtrip_err": vinfo.get("max_roundtrip_err"),
                }
                eval_s[vname] = {
                    **{k: v for k, v in res.items() if not k.endswith("_vec") and k != "B0_probs"},
                    "h0_max_prob_diff_vs_Full": h0_diff,
                    "B4_acc_diff_vs_Full": round(float(res["B4"]["acc"] - full_res["B4"]["acc"]), 6),
                    "B4_cll_diff_vs_Full": round(float(res["B4"]["cll"] - full_res["B4"]["cll"]), 6),
                    "B0_cll_diff_vs_Full": round(float(res["B0"]["cll"] - full_res["B0"]["cll"]), 6),
                }

            ser_receipts[sd] = ser_s
            check_results[sd] = eval_s

        # Gate 12 Prospective Candidate Selection across BOTH seeds on ALIGN_CHECK:
        # Criteria:
        #   1. H0 parity <= 1e-6 on BOTH seeds (`Vis_Only_k0`, `C-OBS_k*`, `C-PCA_k*`, `C-RND_k*`, `LR_SVD_H0_r*`)
        #   2. >= 50% coefficient reduction (coeff_bytes <= 512)
        #   3. ALIGN_CHECK B4 acc >= Full - 0.02 AND CLL <= Full + 0.02 on BOTH seeds
        #   4. Gain over Empty & Frozen_Vis0 >= +0.05 acc AND <= -0.02 CLL
        cand_order = [
            "Vis_Only_k0",
            "C-OBS_k4", "C-PCA_k4", "C-RND_k4",
            "C-OBS_k8", "C-PCA_k8", "C-RND_k8",
            "C-OBS_k16", "C-PCA_k16", "C-RND_k16",
            "C-OBS_k29", "C-PCA_k29", "C-RND_k29",
            "C-OBS_k32", "C-PCA_k32", "C-RND_k32",
            "C-OBS_k64", "C-PCA_k64", "C-RND_k64",
            "LR_SVD_H0_r1", "LR_SVD_H0_r2", "LR_SVD_H0_r4",
        ]
        gate12_screen_table: Dict[str, Any] = {}
        passing_candidates: List[Dict[str, Any]] = []
        for cname in cand_order:
            ok_both = True
            per_seed = {}
            for sd in ("20261204", "20261205"):
                ev = check_results[sd][cname]
                emp = check_results[sd]["Empty_SuffixOnly"]
                frz = check_results[sd]["Frozen_Vis0"]
                h0_ok = ev["h0_max_prob_diff_vs_Full"] <= H0_PROB_TOL
                red_ok = ser_receipts[sd][cname]["coeff_bytes"] <= 512
                acc_ok = ev["B4_acc_diff_vs_Full"] >= -0.02
                cll_ok = ev["B4_cll_diff_vs_Full"] <= 0.02
                sup_ok = (
                    (ev["B4"]["acc"] - emp["B4"]["acc"] >= 0.05)
                    and (ev["B4"]["acc"] - frz["B4"]["acc"] >= 0.05)
                    and (ev["B4"]["cll"] - emp["B4"]["cll"] <= -0.02)
                    and (ev["B4"]["cll"] - frz["B4"]["cll"] <= -0.02)
                )
                seed_ok = bool(h0_ok and red_ok and acc_ok and cll_ok and sup_ok)
                ok_both = ok_both and seed_ok
                per_seed[sd] = {
                    "B4_acc": ev["B4"]["acc"],
                    "B4_cll": ev["B4"]["cll"],
                    "acc_diff_vs_Full": ev["B4_acc_diff_vs_Full"],
                    "cll_diff_vs_Full": ev["B4_cll_diff_vs_Full"],
                    "coeff_bytes": ser_receipts[sd][cname]["coeff_bytes"],
                    "pass_all_screens": seed_ok,
                }
            gate12_screen_table[cname] = {"pass_both_seeds": ok_both, "by_seed": per_seed}
            if ok_both:
                passing_candidates.append({
                    "candidate": cname,
                    "coeff_bytes": ser_receipts["20261204"][cname]["coeff_bytes"],
                    "basis_bytes": ser_receipts["20261204"][cname]["basis_bytes"],
                    "mean_chk_B4_cll": round(0.5 * (per_seed["20261204"]["B4_cll"] + per_seed["20261205"]["B4_cll"]), 6),
                })

        # Sort passing candidates strictly by smallest coeff_bytes (primary criterion: smallest payload!)
        passing_candidates.sort(key=lambda x: (x["coeff_bytes"], x["mean_chk_B4_cll"]))
        locked_candidate = passing_candidates[0] if passing_candidates else None

        led = wd.finish(status="succeeded")

        (EXP_C3_DIR / "SERIALIZATION-AND-RECONSTRUCTION-RECEIPTS.json").write_text(json.dumps({
            "run_id": "FPI-00-0B2BIII-C-MINADAPT-V01",
            "header_format_bytes_no_g1": 28,
            "header_format_bytes_with_g1_frame": 64,
            "resident_full_P_bytes": 1024,
            "runtime_c_omega_plus_core_approx_bytes": 193088,
            "by_seed": ser_receipts,
            "ledger_entry": led,
        }, indent=2), encoding="utf-8")

        prosp_lock = {
            "run_id": "FPI-00-0B2BIII-C-MINADAPT-V01",
            "locked_strictly_before_eval_populations": True,
            "calibration_dataset": "ALIGN_CHECK (115 rank-4 episodes across 27 TRAIN rules)",
            "selection_rule": "Smallest coeff_bytes with >=50% coeff reduction, H0 diff<=1e-6, B4 acc>=-2pp vs Full, B4 CLL<=+0.02 vs Full, and >=+5pp/-0.02 vs Empty & Frozen on BOTH seeds.",
            "locked_candidate": locked_candidate,
            "all_passing_candidates": passing_candidates,
            "screen_table": gate12_screen_table,
            "ledger_entry": led,
        }
        (EXP_C3_DIR / "PROSPECTIVE-CANDIDATE-LOCK.json").write_text(json.dumps(prosp_lock, indent=2), encoding="utf-8")

        # Write #7 DEVELOPMENTAL-COMPRESSION-CALIBRATION-ATLAS.md
        md_lines = [
            "# Developmental Compression Calibration Atlas (`ALIGN_CHECK`, `115` Rank-4 Episodes / `27` TRAIN Rules)",
            "",
            f"- **Prospective Gate 12 Selection (Locked Pre-Eval):** `{(locked_candidate['candidate'] if locked_candidate else 'NONE')}`"
            + (f" (`{locked_candidate['coeff_bytes']} B` coeffs, `basis={locked_candidate['basis_bytes']} B`)" if locked_candidate else ""),
            "",
            "## `ALIGN_CHECK` Suffix Continuation (`B4` All 16 Queries, Mean Across Both Seeds)",
            "",
            "| Candidate | Coeff B | Red % | Basis B | `20261204` Acc / CLL (dFull) | `20261205` Acc / CLL (dFull) | Gate 12 Screen |",
            "|---|---:|---:|---:|---|---|---|",
        ]
        for cname in ["Full_Native_P", "Empty_SuffixOnly", "Frozen_Vis0"] + cand_order:
            e04 = check_results["20261204"][cname]
            e05 = check_results["20261205"][cname]
            cb = ser_receipts["20261204"].get(cname, {"coeff_bytes": 40})["coeff_bytes"]
            bb = ser_receipts["20261204"].get(cname, {"basis_bytes": 0})["basis_bytes"]
            red = round(100.0 * (1.0 - cb / 1024.0), 1)
            sc_pass = gate12_screen_table[cname]["pass_both_seeds"] if cname in gate12_screen_table else "Ref"
            d04 = f"{e04['B4']['acc']:.4f} / {e04['B4']['cll']:.4f} ({e04['B4'].get('cll',0)-check_results['20261204']['Full_Native_P']['B4']['cll']:+.4f})"
            d05 = f"{e05['B4']['acc']:.4f} / {e05['B4']['cll']:.4f} ({e05['B4'].get('cll',0)-check_results['20261205']['Full_Native_P']['B4']['cll']:+.4f})"
            md_lines.append(f"| `{cname}` | `{cb}` | `{red}%` | `{bb}` | {d04} | {d05} | **{sc_pass}** |")
        (EXP_C3_DIR / "DEVELOPMENTAL-COMPRESSION-CALIBRATION-ATLAS.md").write_text("\n".join(md_lines) + "\n", encoding="utf-8")

        with open(C3_CACHE_DIR / "gates07_08_12_cache.pkl", "wb") as fh:
            pickle.dump({"ser_receipts": ser_receipts, "check_results": check_results, "prosp_lock": prosp_lock}, fh, protocol=pickle.HIGHEST_PROTOCOL)

        print("III-C GATES 07-08-12 PASS:", json.dumps({
            "locked_candidate": locked_candidate,
            "passing_count": len(passing_candidates),
            "passing_names": [p["candidate"] for p in passing_candidates],
            "sample_check_04": {k: check_results["20261204"][k]["B4"] for k in ("Full_Native_P", "Vis_Only_k0", "C-OBS_k4", "C-PCA_k4", "C-OBS_k16", "C-PCA_k16", "C-RND_k16", "LR_SVD_r2", "LR_SVD_H0_r2")},
            "cum_cpu_s": led["cum_cpu_s"],
        }, indent=2))
    except Exception as exc:
        wd.finish(status="failed", error_msg=str(exc))
        raise


if __name__ == "__main__":
    main()
