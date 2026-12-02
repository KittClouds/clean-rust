"""JEV-L1 Stage B Dev-Only Rung 2 Cross-Seed Procrustes & Ridge Transfer Check (v01).

Tests standalone cross-seed capability transplantation (`seed_i ONE_X -> seed_j HALF`, i != j)
using purely target-free cross-seed alignments fit on 2 source dev families and evaluated
on the 2 unseen dev families (with zero donor inference at test time).
"""
from __future__ import annotations

import json
import pathlib
import sys
import time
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
OUT_DIR = pathlib.Path(r"D:\kammi-preservation\jev-l1-stage-b-v03\rung2-procrustes-dev-v01")


def eval_selectivity(head: inst.InstrumentedCompatibilityHead, s_t: torch.Tensor, c_t: torch.Tensor, o_i: np.ndarray, n_i: np.ndarray) -> float:
    logits = head(s_t, c_t).detach().cpu().numpy().reshape(len(o_i), 2, 4).astype(np.float64)
    idx = np.arange(len(o_i))
    sc = (logits[idx, 1, n_i] - logits[idx, 1, o_i]) - (logits[idx, 0, n_i] - logits[idx, 0, o_i])
    return float(sc.mean())


def feats_and_pre(head: inst.InstrumentedCompatibilityHead, s_t: torch.Tensor, c_t: torch.Tensor) -> tuple[torch.Tensor, torch.Tensor, torch.Tensor]:
    sp = head.state_projection(s_t).unsqueeze(1).expand(-1, 4, -1)
    cp = head.candidate_projection(c_t)
    feats = torch.cat((sp, cp, sp * cp, (sp - cp).abs()), dim=-1)
    pre = head.mlp[0](feats)
    post = head.mlp[1](pre)
    return feats, pre, post


def fit_procrustes(src: np.ndarray, dst: np.ndarray) -> np.ndarray:
    """Orthogonal matrix R maximizing <R src^T, dst^T> (src, dst shape [M, 128])."""
    m = dst.T @ src  # [128, 128]
    u, _, vt = np.linalg.svd(m, full_matrices=False)
    return u @ vt  # dst_pred = src @ R.T


def fit_ridge_map(src: np.ndarray, dst: np.ndarray, lam: float = 1e-1) -> np.ndarray:
    """Linear map T (dst_pred = src @ T.T) via ridge regression."""
    xtx = src.T @ src + lam * np.eye(128, dtype=np.float64)
    return np.linalg.solve(xtx, src.T @ dst).T  # [128, 128]


def main() -> None:
    t0 = time.perf_counter()
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False
    torch.use_deterministic_algorithms(True)
    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")

    binding = v1.read_strict_json(PKG1_PATH)
    inst.require(
        binding["split_rule"]["held_out_checkpoints_opened_or_bound"] is False
        and binding["split_rule"]["r3_evaluation_panel_opened"] is False,
        "Held-out invariant violated!",
    )

    state_np = np.load(DEV_PUBLIC_DIR / "dev-state-features-v01.npy")
    cand_np = np.load(DEV_PUBLIC_DIR / "dev-candidate-features-v01.npy")
    man = v1.read_strict_json(DEV_PUBLIC_DIR / "dev-inference-manifest-v01.json")
    N = 640
    H = 64
    cids = man["candidate_semantic_ids"]
    pairs = man["dev_fit_role_pairs"]
    old_idx = np.array([cids[i].index(pairs[i]["old_semantic_id"]) for i in range(N)], dtype=np.int64)
    new_idx = np.array([cids[i].index(pairs[i]["new_semantic_id"]) for i in range(N)], dtype=np.int64)

    fit_n = np.arange(0, 320)
    te_n = np.arange(320, 640)
    o_fit, n_fit = old_idx[fit_n], new_idx[fit_n]
    o_te, n_te = old_idx[te_n], new_idx[te_n]

    state_fit = torch.from_numpy(state_np[fit_n].reshape(640, 2048)).to(device=device, dtype=torch.float32)
    cand_fit = torch.from_numpy(np.repeat(cand_np[fit_n, None, :, :], 2, axis=1).reshape(640, 4, 2048)).to(device=device, dtype=torch.float32)
    state_te = torch.from_numpy(state_np[te_n].reshape(640, 2048)).to(device=device, dtype=torch.float32)
    cand_te = torch.from_numpy(np.repeat(cand_np[te_n, None, :, :], 2, axis=1).reshape(640, 4, 2048)).to(device=device, dtype=torch.float32)

    head_1x = inst.InstrumentedCompatibilityHead().to(device).eval()
    head_hf = inst.InstrumentedCompatibilityHead().to(device).eval()
    head_edit = inst.InstrumentedCompatibilityHead().to(device).eval()

    # Load all 64 pairs & cache fit/test baselines + fit pre-GELU activations
    cache: list[dict[str, Any]] = []
    with torch.no_grad():
        for hrow in binding["development_checkpoints"]["histories"]:
            seed = int(hrow["seed"])
            m1, mh = hrow["checkpoints_step120"]["ONE_X"], hrow["checkpoints_step120"]["HALF"]
            sd1 = v1.load_verified_r3_step120_checkpoint(pathlib.Path(m1["absolute_path"]), m1["sha256"], seed, "ONE_X")
            sdh = v1.load_verified_r3_step120_checkpoint(pathlib.Path(mh["absolute_path"]), mh["sha256"], seed, "HALF")
            head_1x.load_state_dict(sd1, strict=True)
            head_hf.load_state_dict(sdh, strict=True)

            s1_fit = eval_selectivity(head_1x, state_fit, cand_fit, o_fit, n_fit)
            sh_fit = eval_selectivity(head_hf, state_fit, cand_fit, o_fit, n_fit)
            s1_te = eval_selectivity(head_1x, state_te, cand_te, o_te, n_te)
            sh_te = eval_selectivity(head_hf, state_te, cand_te, o_te, n_te)

            _, u1_fit, _ = feats_and_pre(head_1x, state_fit, cand_fit)
            fh_fit, uh_fit, _ = feats_and_pre(head_hf, state_fit, cand_fit)

            u1_np = u1_fit.reshape(-1, 128).cpu().numpy().astype(np.float64)
            uh_np = uh_fit.reshape(-1, 128).cpu().numpy().astype(np.float64)
            du_np = u1_np - uh_np
            _, _, vt_u = np.linalg.svd(du_np, full_matrices=False)

            w2_hf = sdh["mlp.2.weight"].numpy().reshape(128).astype(np.float64)
            w2_1x = sd1["mlp.2.weight"].numpy().reshape(128).astype(np.float64)
            X_fit = np.concatenate([fh_fit.reshape(-1, 512).cpu().numpy().astype(np.float64), np.ones((2560, 1))], axis=1)
            lam = 1e-2
            XtX = X_fit.T @ X_fit + lam * np.eye(513, dtype=np.float64)
            XtX[-1, -1] -= lam
            # Precompute solver operator P = solve(XtX, X_fit.T) -> [513, 2560]
            P_fit = np.linalg.solve(XtX, X_fit.T)

            cache.append({
                "seed": seed,
                "sdh": sdh,
                "s1_fit": s1_fit,
                "sh_fit": sh_fit,
                "denom_fit": s1_fit - sh_fit,
                "s1_te": s1_te,
                "sh_te": sh_te,
                "denom_te": s1_te - sh_te,
                "u1_fit": u1_np,
                "uh_fit": uh_np,
                "du_fit": du_np,
                "vt_u": vt_u,
                "w2_hf": w2_hf,
                "w2_1x": w2_1x,
                "P_fit": P_fit,
                "du_norm": float(np.linalg.norm(du_np)),
                "uh_norm": float(np.linalg.norm(uh_np)),
            })

    rng = np.random.default_rng(2026112603)

    # Identify best ELIG donor on source families (strictly zero test-family leakage!)
    best_donor_idx = int(np.argmax([c["denom_fit"] for c in cache]))
    # Also construct cyclic pairing among ALL64 and among ELIG_FIT (denom_fit >= 0.04)
    elig_fit_indices = [i for i, c in enumerate(cache) if c["denom_fit"] >= 0.040]

    def run_pair(i_don: int, j_rec: int, rng_ctrl: np.random.Generator) -> dict[str, Any]:
        don = cache[i_don]
        rec = cache[j_rec]

        # Fit purely target-free cross-seed maps on fit split
        R_hh = fit_procrustes(don["uh_fit"], rec["uh_fit"])
        T_hh = fit_ridge_map(don["uh_fit"], rec["uh_fit"], lam=1e-1)
        R_1x = fit_procrustes(don["u1_fit"], rec["uh_fit"])
        Q_rand, _ = np.linalg.qr(rng_ctrl.standard_normal((128, 128)))

        # Alignment diagnostics
        cos_raw_uh = float(np.sum(don["uh_fit"] * rec["uh_fit"]) / (np.linalg.norm(don["uh_fit"]) * np.linalg.norm(rec["uh_fit"])))
        u_rot = don["uh_fit"] @ R_hh.T
        cos_proc_uh = float(np.sum(u_rot * rec["uh_fit"]) / (np.linalg.norm(u_rot) * np.linalg.norm(rec["uh_fit"])))
        du_rot = don["du_fit"] @ R_hh.T
        cos_proc_du = float(np.sum(du_rot * rec["du_fit"]) / max(np.linalg.norm(du_rot) * np.linalg.norm(rec["du_fit"]), 1e-12))

        # Check readout alignment under R_hh
        cos_w2_raw = float(np.dot(don["w2_hf"], rec["w2_hf"]) / (np.linalg.norm(don["w2_hf"]) * np.linalg.norm(rec["w2_hf"])))
        w2_rot = R_hh @ don["w2_hf"]
        cos_w2_proc = float(np.dot(w2_rot, rec["w2_hf"]) / (np.linalg.norm(w2_rot) * np.linalg.norm(rec["w2_hf"])))

        # Build compiled targets Y in R^{2560 x 128} on fit split
        # Note: scale ratio ||w2_rec||/||w2_don|| is ~1, but does delta magnitude transfer cleanly?
        du4 = (don["du_fit"] @ don["vt_u"][:4].T) @ don["vt_u"][:4]
        du8 = (don["du_fit"] @ don["vt_u"][:8].T) @ don["vt_u"][:8]

        variants = {
            "hh_proc_k4": du4 @ R_hh.T,
            "hh_proc_k8": du8 @ R_hh.T,
            "hh_proc_full": don["du_fit"] @ R_hh.T,
            "hh_ridge_k8": du8 @ T_hh.T,
            "1x_proc_full": (don["u1_fit"] @ R_1x.T) - rec["uh_fit"],
            "rand_orth_k8": du8 @ Q_rand.T,
        }

        out: dict[str, Any] = {
            "don_seed": don["seed"],
            "rec_seed": rec["seed"],
            "don_denom_fit": don["denom_fit"],
            "don_denom_te": don["denom_te"],
            "rec_denom_fit": rec["denom_fit"],
            "rec_denom_te": rec["denom_te"],
            "cos_raw_uh": cos_raw_uh,
            "cos_proc_uh": cos_proc_uh,
            "cos_proc_du": cos_proc_du,
            "cos_w2_raw": cos_w2_raw,
            "cos_w2_proc": cos_w2_proc,
        }

        with torch.no_grad():
            for vname, Y in variants.items():
                theta = rec["P_fit"] @ Y  # [513, 128]
                dW = torch.from_numpy(theta[:-1].T.astype(np.float32))
                db = torch.from_numpy(theta[-1].astype(np.float32))
                sd_new = {k: v.clone() for k, v in rec["sdh"].items()}
                sd_new["mlp.0.weight"] = sd_new["mlp.0.weight"] + dW
                sd_new["mlp.0.bias"] = sd_new["mlp.0.bias"] + db
                head_edit.load_state_dict(sd_new, strict=True)
                s_te_new = eval_selectivity(head_edit, state_te, cand_te, o_te, n_te)
                s_fit_new = eval_selectivity(head_edit, state_fit, cand_fit, o_fit, n_fit)
                out[f"{vname}_te_gain"] = s_te_new - rec["sh_te"]
                out[f"{vname}_fit_gain"] = s_fit_new - rec["sh_fit"]
        return out

    # Run Experiment A: Cyclic cross-seed pairing within ALL64 (i = (j + 1) % 64) and within ELIG_FIT
    cyc_all64 = [run_pair((j + 1) % 64, j, rng) for j in range(64)]
    elig_map = {elig_fit_indices[idx]: elig_fit_indices[(idx + 1) % len(elig_fit_indices)] for idx in range(len(elig_fit_indices))}
    cyc_elig = [run_pair(elig_map[j], j, rng) for j in elig_fit_indices]

    # Run Experiment B: Best source-family donor -> ALL 64 recipients (including inverted/weak recipients!)
    best_to_all64 = [run_pair(best_donor_idx, j, rng) for j in range(64) if j != best_donor_idx]

    def report_block(title: str, rows: list[dict[str, Any]], share_field: str | None = None) -> None:
        print(f"\n=== {title} (n={len(rows)}) ===")
        if "cos_proc_uh" in rows[0]:
            print(
                f"  Procrustes alignment: cos_raw_uh={np.median([r['cos_raw_uh'] for r in rows]):.4f} -> "
                f"cos_proc_uh={np.median([r['cos_proc_uh'] for r in rows]):.4f} | "
                f"cos_proc_du={np.median([r['cos_proc_du'] for r in rows]):+.4f} | "
                f"cos_w2_proc={np.median([r['cos_w2_proc'] for r in rows]):+.4f} (raw={np.median([r['cos_w2_raw'] for r in rows]):+.4f})"
            )
        for v in ["hh_proc_k4", "hh_proc_k8", "hh_proc_full", "hh_ridge_k8", "1x_proc_full", "rand_orth_k8"]:
            te = [r[f"{v}_te_gain"] for r in rows]
            fit = [r[f"{v}_fit_gain"] for r in rows]
            ci = ana.exact_order_statistic_interval(te, 0.95)
            pos_frac = sum(1 for x in te if x > 0) / len(te)
            worst10 = float(np.quantile(te, 0.10))
            line = (
                f"  {v:14s} | te_gain med={np.median(te):+.5f} CI95=[{ci['lower']:+.5f},{ci['upper']:+.5f}] "
                f"mean={np.mean(te):+.5f} p10={worst10:+.5f} pos={pos_frac*100:4.1f}% | fit med={np.median(fit):+.5f}"
            )
            if share_field:
                sh = [r[f"{v}_te_gain"] / r[share_field] for r in rows if r[share_field] >= 0.040]
                if len(sh) >= 8:
                    ci_s = ana.exact_order_statistic_interval(sh, 0.95)
                    line += f" | share(denom>=0.04,n={len(sh)})={np.median(sh):+.3f} [{ci_s['lower']:+.3f},{ci_s['upper']:+.3f}]"
            print(line)

    print(f"Elapsed: {time.perf_counter()-t0:.2f}s | ELIG_FIT={len(elig_fit_indices)}/64 | Best source donor=seed-{cache[best_donor_idx]['seed']} (denom_fit={cache[best_donor_idx]['denom_fit']:+.4f}, denom_te={cache[best_donor_idx]['denom_te']:+.4f})")

    report_block("RUNG 2 CYCLIC CROSS-SEED (ELIG_FIT -> ELIG_FIT, denom>=0.04)", cyc_elig, "rec_denom_te")
    report_block("RUNG 2 CYCLIC CROSS-SEED (ALL 64, i=(j+1)%64)", cyc_all64, "rec_denom_te")
    report_block("RUNG 2 TOP-DONOR -> ALL OTHER 63 RECIPIENTS (te_gain vs rec_denom_te)", best_to_all64, "rec_denom_te")

    # Non-regression stratification on best_to_all64
    print("\n=== FULL-COHORT STRATIFICATION & SOURCE DIAGNOSTIC (Top-Donor -> Recipients) ===")
    strata = [
        ("rec_denom_te >= 0.04 (ELIG_TE)", [r for r in best_to_all64 if r["rec_denom_te"] >= 0.040]),
        ("0 <= rec_denom_te < 0.04 (WEAK)", [r for r in best_to_all64 if 0.0 <= r["rec_denom_te"] < 0.040]),
        ("rec_denom_te < 0 (INVERTED)", [r for r in best_to_all64 if r["rec_denom_te"] < 0.0]),
        ("rec_denom_fit >= 0.04 (SRC_ELIG)", [r for r in best_to_all64 if r["rec_denom_fit"] >= 0.040]),
        ("rec_denom_fit < 0 (SRC_INV)", [r for r in best_to_all64 if r["rec_denom_fit"] < 0.0]),
    ]
    for sname, srows in strata:
        if not srows:
            continue
        k8_te = [r["hh_proc_k8_te_gain"] for r in srows]
        k8_fit = [r["hh_proc_k8_fit_gain"] for r in srows]
        r_te = [r["rand_orth_k8_te_gain"] for r in srows]
        print(
            f"  {sname:32s} (n={len(srows):2d}) | k8_te med={np.median(k8_te):+.5f} p10={np.quantile(k8_te,0.1):+.5f} "
            f"| fit med={np.median(k8_fit):+.5f} | rand med={np.median(r_te):+.5f}"
        )

    # Check source-family correlation with unseen-family denom_te and harm
    dfit = np.array([c["denom_fit"] for c in cache])
    dte = np.array([c["denom_te"] for c in cache])
    print(
        f"\n  Source denom_fit vs unseen denom_te: corr={np.corrcoef(dfit, dte)[0,1]:+.4f} | "
        f"sign agreement={(np.sum((dfit>0)==(dte>0)))}/64 | "
        f"P(denom_te>=0 | denom_fit>=0.04)={sum(1 for i in range(64) if dfit[i]>=0.04 and dte[i]>=0)}/{sum(1 for i in range(64) if dfit[i]>=0.04)}"
    )

    OUT_DIR.mkdir(parents=True, exist_ok=True)
    out_doc = {
        "schema": "jev-l1-stage-b-dev-rung2-procrustes-v01",
        "elapsed_seconds": round(time.perf_counter() - t0, 3),
        "held_out_checkpoints_opened_or_bound": False,
        "best_source_donor_seed": cache[best_donor_idx]["seed"],
        "cyc_elig": cyc_elig,
        "cyc_all64": cyc_all64,
        "best_to_all64": best_to_all64,
    }
    (OUT_DIR / "rung2-procrustes-analysis-v01.json").write_text(json.dumps(out_doc, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
