"""
FPI-SEAM-01 · Gates 04 & 05: Bounded Neural Fitting (Maximum 10 Fits):
  - F16, F0, J16, J0, Matched_Legacy_M11 x 2 seeds (20261204, 20261205) = 10 fits
  - 300 AdamW updates (lr=3e-3, wd=1e-4, clip=2.0) on identical locked DEV_TRAIN schedules
  - Identical outer training loss: mean exact uniform GF(3) public-support posterior CE at steps (2, 4, 6, 8)
  - Separate non-backprop true-label NLL & accuracy logged every 60 updates

Outputs:
  - SEAM_CACHE_DIR / checkpoints / {arm}_s{seed}_u300.pt
  - EXP_SEAM_DIR / TRAINING-PREFLIGHT-AND-FIT-LEDGER.json
"""
from __future__ import annotations

import hashlib
import json
import pickle
import sys
import time
from pathlib import Path
from typing import Any, Dict, List

SCRIPT_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(SCRIPT_DIR))

import seam01_core  # noqa: E402 - MUST precede numpy/torch!
import numpy as np  # noqa: E402
import torch  # noqa: E402

from seam01_core import (  # noqa: E402
    ALL_INPUTS,
    CM_CACHE_DIR,
    EXP_SEAM_DIR,
    SEAM_CACHE_DIR,
    CompositionalPlasticCTM,
    Seam01Watchdog,
    SeamSeparatedOrgan,
)
from run_seam01_gate02_06_pop_preflight import (  # noqa: E402
    SUPP_BOUNDARIES,
    compute_exact_uniform_posteriors_batch,
    forward_m11_multi_boundary,
)
from fpi_0a3t_env import configure_cpu_process, process_cpu_seconds, sample_process_tree_rss_mib  # noqa: E402
from fpi_0b2a_models import model_state_sha256  # noqa: E402


CKPT_DIR = SEAM_CACHE_DIR / "checkpoints"
CKPT_DIR.mkdir(parents=True, exist_ok=True)
MILESTONES = (60, 120, 240, 300)


def main() -> None:
    configure_cpu_process(threads=2)
    base_rss = sample_process_tree_rss_mib()["total_rss_mib"]
    wd = Seam01Watchdog(stage_name="Gates04_05_10_Bounded_Neural_Fits", base_rss_mib=base_rss)
    wd.start()
    try:
        pop_lock = json.loads((EXP_SEAM_DIR / "ACQUISITION-POPULATION-LOCK.json").read_text(encoding="utf-8"))
        with open(CM_CACHE_DIR / "cm_world_bundle.pkl", "rb") as fh:
            cm_b = pickle.load(fh)

        tp = cm_b["train_pool"]
        y_tbl = cm_b["y_tbl"]
        all_inputs_np = np.asarray(ALL_INPUTS, dtype=np.int64)

        fit_specs = [
            ("F16", "F", 16),
            ("F0", "F", 0),
            ("J16", "J", 16),
            ("J0", "J", 0),
            ("Matched_M11", "M11", None),
        ]
        fit_records: List[Dict[str, Any]] = []

        for label, fam, dd in fit_specs:
            for sd in (20261204, 20261205):
                fit_id = f"{label}_s{sd}"
                sch = cm_b["schedules"][f"s{sd}"]
                r_arr, g_arr = sch["rules"], sch["geoms"]

                if fam in ("F", "J"):
                    m = SeamSeparatedOrgan(fam, dd, seed=sd)
                else:
                    m = CompositionalPlasticCTM("M11", seed=sd)
                init_sha = model_state_sha256(m)
                opt = torch.optim.AdamW(m.parameters(), lr=3e-3, weight_decay=1e-4)

                fc0 = process_cpu_seconds()
                ft0 = time.perf_counter()
                milestones: List[Dict[str, Any]] = []

                for upd in range(1, 301):
                    bi = upd - 1
                    r_b = r_arr[bi]
                    g_b = g_arr[bi]
                    sx_idx = tp["sK_idx81"][g_b]     # [36, 8]
                    sx_int = all_inputs_np[sx_idx]    # [36, 8, 4]
                    qx_int = tp["q_x_int"][g_b]       # [36, 16, 4]
                    qx_idx = tp["q_idx81"][g_b]       # [36, 16]
                    sy_b = y_tbl[r_b[:, None], sx_idx]
                    qy_b = y_tbl[r_b[:, None], qx_idx]

                    post_b, _ = compute_exact_uniform_posteriors_batch(sx_idx, sy_b, qx_idx, boundaries=SUPP_BOUNDARIES)
                    post_t = torch.from_numpy(post_b)

                    m.train()
                    opt.zero_grad()
                    if fam in ("F", "J"):
                        e, d = m.init_state(36)
                        sx_t = torch.from_numpy(sx_int)
                        sy_t = torch.from_numpy(sy_b)
                        qx_t = torch.from_numpy(qx_int)
                        loss_sum = torch.tensor(0.0)
                        qp_final = None
                        b_i = 0
                        for step in range(8):
                            e, d, _ = m.update_step(e, d, sx_t[:, step, :], sy_t[:, step])
                            if (step + 1) in SUPP_BOUNDARIES:
                                qp, _ = m.query_pure(e, qx_t)
                                loss_sum = loss_sum - torch.sum(post_t[b_i] * torch.log(torch.clamp(qp, 1e-12, 1.0)), dim=-1).mean()
                                b_i += 1
                                qp_final = qp
                        loss = loss_sum / len(SUPP_BOUNDARIES)
                    else:
                        preds_l = forward_m11_multi_boundary(m, torch.from_numpy(sx_int), torch.from_numpy(sy_b), torch.from_numpy(qx_int), boundaries=SUPP_BOUNDARIES)
                        loss_sum = torch.tensor(0.0)
                        for b_i, qp in enumerate(preds_l):
                            loss_sum = loss_sum - torch.sum(post_t[b_i] * torch.log(torch.clamp(qp, 1e-12, 1.0)), dim=-1).mean()
                        loss = loss_sum / len(SUPP_BOUNDARIES)
                        qp_final = preds_l[-1]

                    loss.backward()
                    torch.nn.utils.clip_grad_norm_(m.parameters(), 2.0)
                    opt.step()

                    if upd in MILESTONES:
                        with torch.no_grad():
                            qy_t = torch.from_numpy(qy_b)
                            p_np = qp_final.numpy()
                            tr_acc8 = float(np.mean(np.argmax(p_np, axis=-1) == qy_b))
                            pt = np.take_along_axis(p_np, qy_b[:, :, None], axis=-1).squeeze(-1)
                            tr_true_nll8 = float(-np.mean(np.log(np.clip(pt, 1e-12, 1.0))))
                        milestones.append({
                            "update": upd,
                            "outer_post_ce": round(float(loss.item()), 6),
                            "train_step8_acc": round(tr_acc8, 6),
                            "train_step8_true_nll": round(tr_true_nll8, 6),
                        })

                fit_cpu = round(max(0.0, process_cpu_seconds() - fc0), 4)
                fit_wall = round(time.perf_counter() - ft0, 4)
                ckpt_path = CKPT_DIR / f"{fit_id}_u300.pt"
                torch.save(m.state_dict(), ckpt_path)
                final_sha = model_state_sha256(m)
                fit_records.append({
                    "fit_id": fit_id,
                    "arm": label,
                    "seed": sd,
                    "updates": 300,
                    "batch_size": 36,
                    "trainable_params": sum(p.numel() for p in m.parameters() if p.requires_grad),
                    "init_state_sha256": init_sha,
                    "final_state_sha256": final_sha,
                    "ckpt_path": str(ckpt_path),
                    "ckpt_file_sha256": hashlib.sha256(ckpt_path.read_bytes()).hexdigest(),
                    "fit_cpu_s": fit_cpu,
                    "fit_wall_s": fit_wall,
                    "milestones": milestones,
                })
                print(f"FINISHED {fit_id}: cpu={fit_cpu}s, final_post_ce={milestones[-1]['outer_post_ce']}, step8_acc={milestones[-1]['train_step8_acc']}", flush=True)

        led = wd.finish(status="succeeded")
        total_fit_cpu = round(sum(r["fit_cpu_s"] for r in fit_records), 4)

        ledger_out = {
            "run_id": "FPI-SEAM-01-ACQ-V01",
            "total_fits_executed": len(fit_records),
            "max_fits_authorized": 10,
            "preflight_projected_cpu_s": pop_lock["projected_10fits_total_cpu_s"],
            "actual_10fits_cpu_s": total_fit_cpu,
            "optimizer": {"type": "AdamW", "lr": 3e-3, "weight_decay": 1e-4, "grad_clip": 2.0, "outer_target": "uniform_public_posterior_steps_2_4_6_8"},
            "fits": fit_records,
            "ledger_entry": led,
        }
        (EXP_SEAM_DIR / "TRAINING-PREFLIGHT-AND-FIT-LEDGER.json").write_text(json.dumps(ledger_out, indent=2), encoding="utf-8")
        print("FPI-SEAM-01 10 FITS COMPLETE:", json.dumps({
            "actual_10fits_cpu_s": total_fit_cpu,
            "cum_cpu_s": led["cum_cpu_s"],
            "u300_summary": {r["fit_id"]: r["milestones"][-1] for r in fit_records},
        }, indent=2))
    except Exception as exc:
        wd.finish(status="failed", error_msg=str(exc))
        raise


if __name__ == "__main__":
    main()
