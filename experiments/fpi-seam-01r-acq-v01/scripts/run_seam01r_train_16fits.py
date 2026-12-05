"""
FPI-SEAM-01R · Gates 06, 07, & 08 (TRAIN-Only Milestones):
  - 8 arm families (F-S, F-D, F-P, J-S, J-D, J-P, F-KD, F-KP) x 2 seeds (20261204, 20261205) = 16 fits
  - 600 AdamW updates (lr=3e-3, wd=1e-4, grad_clip=2.0, batch=36), ZERO DEV_TUNE usage during training
  - Saves frozen checkpoints at u0 (init ref), u60, u120, u300, u600
  - Logs TRAIN-only milestone diagnostics (gradient norm, param delta norm, TRAIN geometry-check accuracy/CLL/KL regret, e/d norms & clip hits)
"""
from __future__ import annotations

import json
import pickle
import sys
import time
from pathlib import Path
from typing import Any, Dict, List

SCRIPT_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(SCRIPT_DIR))

import seam01r_core  # noqa: E402 - MUST precede numpy/torch!
import numpy as np  # noqa: E402
import torch  # noqa: E402

from seam01r_core import (  # noqa: E402
    ALL_INPUTS,
    BOUNDARIES_DENSE,
    BOUNDARIES_SPARSE,
    CM_CACHE_DIR,
    EXP_SEAM01R_DIR,
    SEAM01R_CACHE_DIR,
    Seam01RWatchdog,
    SeamSeparatedOrgan,
    compute_exact_public_targets_batch,
    forward_seam_objective_batch,
    sha256_file,
)
from fpi_0a3t_env import configure_cpu_process, process_cpu_seconds, sample_process_tree_rss_mib  # noqa: E402
from fpi_0b2a_models import model_state_sha256  # noqa: E402

CKPT_DIR = SEAM01R_CACHE_DIR / "checkpoints"
CKPT_DIR.mkdir(parents=True, exist_ok=True)
MILESTONES = (60, 120, 300, 600)


@torch.no_grad()
def _eval_train_fixture(
    m: SeamSeparatedOrgan,
    arr: Dict[str, Any],
    tg_full: Dict[str, Any],
) -> Dict[str, Any]:
    m.eval()
    N = arr["sx_int"].shape[0]
    sx_t = torch.from_numpy(arr["sx_int"])
    sy_t = torch.from_numpy(arr["sy"])
    qx_t = torch.from_numpy(arr["qx_int"])
    qy = arr["qy"]
    e, d = m.init_state(N)
    probs_4 = None
    e_clips = 0
    d_clips = 0
    for step in range(8):
        e, d, tel = m.update_step(e, d, sx_t[:, step, :], sy_t[:, step])
        e_clips += int(tel.get("e_clip_hits", 0))
        d_clips += int(tel.get("d_clip_hits", 0))
        if step == 3:
            probs_4 = m.query_pure(e, qx_t)[0].numpy()
    probs_8 = m.query_pure(e, qx_t)[0].numpy()

    def _met(p, po):
        p_c = np.clip(p.astype(np.float64), 1e-12, 1.0)
        po_c = np.clip(po.astype(np.float64), 1e-12, 1.0)
        acc = float(np.mean(np.argmax(p_c, axis=-1) == qy))
        pt = np.take_along_axis(p_c, qy[:, :, None], axis=-1).squeeze(-1)
        cll = float(-np.mean(np.log(pt)))
        kl = float(np.mean(np.sum(po_c * (np.log(po_c) - np.log(p_c)), axis=-1)))
        return round(acc, 6), round(cll, 6), round(kl, 6)

    acc4, cll4, kl4 = _met(probs_4, tg_full["post_qry"][3])
    acc8, cll8, kl8 = _met(probs_8, tg_full["post_qry"][7])
    return {
        "train_step4_acc": acc4,
        "train_step4_cll": cll4,
        "train_step4_kl": kl4,
        "train_step8_acc": acc8,
        "train_step8_cll": cll8,
        "train_step8_kl": kl8,
        "e_norm_step8": round(float(torch.linalg.norm(e, dim=-1).mean().item()), 4),
        "d_norm_step8": round(float(torch.linalg.norm(d, dim=-1).mean().item()), 4),
        "e_clip_hits_total": e_clips,
        "d_clip_hits_total": d_clips,
    }


def main() -> None:
    configure_cpu_process(threads=2)
    base_rss = sample_process_tree_rss_mib()["total_rss_mib"]
    wd = Seam01RWatchdog(stage_name="Gates06_07_16_Bounded_Fits_u600", base_rss_mib=base_rss)
    wd.start()

    try:
        with open(SEAM01R_CACHE_DIR / "prep_01r_cache.pkl", "rb") as fh:
            prep = pickle.load(fh)
        if not prep["feasible"]:
            raise RuntimeError(f"Aborted BEFORE fitting: preflight {prep['proj_total_16fits']:.2f}s > 1250s cap!")

        with open(CM_CACHE_DIR / "cm_world_bundle.pkl", "rb") as fh:
            cm_b = pickle.load(fh)
        tp = cm_b["train_pool"]
        y_tbl = cm_b["y_tbl"]
        canon_tp = prep["canon_train_pool"]
        schedules = prep["schedules_600"]
        all_inputs_np = np.asarray(ALL_INPUTS, dtype=np.int64)

        tr_arb = prep["train_eval_arb"]
        tr_gk = prep["train_eval_gk"]
        tg_arb = compute_exact_public_targets_batch(tr_arb["sx_idx"], tr_arb["sy"], tr_arb["qx_idx"], BOUNDARIES_DENSE)
        tg_gk = compute_exact_public_targets_batch(tr_gk["sx_idx"], tr_gk["sy"], tr_gk["qx_idx"], BOUNDARIES_DENSE)

        arm_specs = [
            ("F-S", "F", 16, BOUNDARIES_SPARSE, False, "G-A"),
            ("F-D", "F", 16, BOUNDARIES_DENSE, False, "G-A"),
            ("F-P", "F", 16, BOUNDARIES_DENSE, True, "G-A"),
            ("J-S", "J", 16, BOUNDARIES_SPARSE, False, "G-A"),
            ("J-D", "J", 16, BOUNDARIES_DENSE, False, "G-A"),
            ("J-P", "J", 16, BOUNDARIES_DENSE, True, "G-A"),
            ("F-KD", "F", 16, BOUNDARIES_DENSE, False, "G-K"),
            ("F-KP", "F", 16, BOUNDARIES_DENSE, True, "G-K"),
        ]

        fit_records: List[Dict[str, Any]] = []
        for arm_name, fam, dd, bounds, use_st, geom in arm_specs:
            tr_fix = tr_arb if geom == "G-A" else tr_gk
            tg_fix = tg_arb if geom == "G-A" else tg_gk
            for sd in (20261204, 20261205):
                fit_id = f"{arm_name}_s{sd}"
                sch = schedules[f"s{sd}"]
                r_arr, g_arr = sch["rules"], sch["geoms"]

                mod = SeamSeparatedOrgan(fam, dd, seed=sd)
                init_sha = model_state_sha256(mod)
                opt = torch.optim.AdamW(mod.parameters(), lr=3e-3, weight_decay=1e-4)

                # Milestone u0 (exact init diagnostics before any step)
                m0_diag = _eval_train_fixture(mod, tr_fix, tg_fix)
                milestones: List[Dict[str, Any]] = [{"update": 0, **m0_diag}]
                ckpt_files: Dict[str, Any] = {}

                fc0 = process_cpu_seconds()
                ft0 = time.perf_counter()

                for upd in range(1, 601):
                    bi = upd - 1
                    r_b, g_b = r_arr[bi], g_arr[bi]
                    if geom == "G-A":
                        sx_idx = tp["sK_idx81"][g_b]
                        qx_idx, qx_int = tp["q_idx81"][g_b], tp["q_x_int"][g_b]
                    else:
                        sx_idx = canon_tp["sK_canon_idx81"][g_b]
                        qx_idx, qx_int = canon_tp["q_idx81"][g_b], canon_tp["q_x_int"][g_b]

                    sx_int = all_inputs_np[sx_idx]
                    sy_b = y_tbl[r_b[:, None], sx_idx]
                    tg_b = compute_exact_public_targets_batch(sx_idx, sy_b, qx_idx, bounds)

                    mod.train()
                    opt.zero_grad()
                    out = forward_seam_objective_batch(
                        mod,
                        torch.from_numpy(sx_int),
                        torch.from_numpy(sy_b),
                        torch.from_numpy(qx_int),
                        tg_b,
                        bounds,
                        use_state_sup=use_st,
                    )
                    out["loss_total"].backward()
                    grad_norm = float(torch.nn.utils.clip_grad_norm_(mod.parameters(), 2.0).item())
                    prev_vec = torch.cat([p.detach().reshape(-1) for p in mod.parameters()])
                    opt.step()
                    curr_vec = torch.cat([p.detach().reshape(-1) for p in mod.parameters()])
                    upd_norm = float(torch.linalg.norm(curr_vec - prev_vec).item())

                    if upd in MILESTONES:
                        ck_p = CKPT_DIR / f"{fit_id}_u{upd}.pt"
                        torch.save(mod.state_dict(), ck_p)
                        ckpt_files[f"u{upd}"] = {
                            "path": str(ck_p),
                            "sha256": sha256_file(ck_p),
                            "state_sha256": model_state_sha256(mod),
                        }
                        md_tr = _eval_train_fixture(mod, tr_fix, tg_fix)
                        milestones.append({
                            "update": upd,
                            "batch_loss_total": round(float(out["loss_total"].detach().item()), 6),
                            "batch_loss_qry": round(out["loss_qry"], 6),
                            "batch_loss_state": round(out["loss_state"], 6),
                            "grad_norm_preclip": round(grad_norm, 6),
                            "param_delta_norm": round(upd_norm, 6),
                            **md_tr,
                        })

                fit_cpu = round(max(0.0, process_cpu_seconds() - fc0), 4)
                fit_wall = round(time.perf_counter() - ft0, 4)
                fit_records.append({
                    "fit_id": fit_id,
                    "arm": arm_name,
                    "family": fam,
                    "geometry": geom,
                    "objective": "P" if use_st else ("D" if len(bounds) == 8 else "S"),
                    "seed": sd,
                    "updates": 600,
                    "batch_size": 36,
                    "trainable_params": sum(p.numel() for p in mod.parameters() if p.requires_grad),
                    "init_state_sha256": init_sha,
                    "final_state_sha256": ckpt_files["u600"]["state_sha256"],
                    "checkpoints": ckpt_files,
                    "fit_cpu_s": fit_cpu,
                    "fit_wall_s": fit_wall,
                    "milestones": milestones,
                })
                m300 = next(x for x in milestones if x["update"] == 300)
                m600 = next(x for x in milestones if x["update"] == 600)
                print(
                    f"FINISHED {fit_id}: cpu={fit_cpu}s | "
                    f"u300 tr_acc8={m300['train_step8_acc']} cll8={m300['train_step8_cll']} | "
                    f"u600 tr_acc8={m600['train_step8_acc']} cll8={m600['train_step8_cll']}",
                    flush=True,
                )

        led = wd.finish(status="succeeded")
        total_fit_cpu = round(sum(r["fit_cpu_s"] for r in fit_records), 4)
        ledger_out = {
            "run_id": "FPI-SEAM-01R-ACQ-V01",
            "total_fits_executed": len(fit_records),
            "max_fits_authorized": 16,
            "preflight_projected_cpu_s": round(prep["proj_total_16fits"], 2),
            "actual_16fits_cpu_s": total_fit_cpu,
            "optimizer": {"type": "AdamW", "lr": 0.003, "weight_decay": 0.0001, "grad_clip": 2.0, "alpha_public_state": 0.2},
            "fits": fit_records,
            "ledger_entry": led,
        }
        (EXP_SEAM01R_DIR / "TRAINING-PREFLIGHT-AND-FIT-LEDGER.json").write_text(
            json.dumps(ledger_out, indent=2), encoding="utf-8"
        )
        print("FPI-SEAM-01R 16 FITS COMPLETE:", json.dumps({
            "actual_16fits_cpu_s": total_fit_cpu,
            "cum_cpu_s": led["cum_cpu_s"],
        }, indent=2))
    except Exception as exc:
        wd.finish(status="failed", error_msg=str(exc))
        raise


if __name__ == "__main__":
    main()
