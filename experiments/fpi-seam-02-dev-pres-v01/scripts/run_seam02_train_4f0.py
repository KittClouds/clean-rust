"""
FPI-SEAM-02 · Gate 04: Bounded Matched Execution-Only F0 Training (Maximum 4 Fits):
  - F0-KP (ordered G-K) & F0-P (shuffled-canonical sK_idx81) x seeds (20261204, 20261205) = 4 fits
  - 600 AdamW updates (lr=3e-3, wd=1e-4, clip=2.0, batch=36) on identical SEAM-01R schedules
  - L = L_dense_query + 0.2 * L_public_marginals (zero hidden Omega_tgt labels, zero DEV_TUNE touch!)
  - Checkpoints saved at u60, u120, u300, u600 under SEAM02_CACHE_DIR/checkpoints/

Output:
  - EXP_SEAM02_DIR / MATCHED-F0-TRAINING-AND-FIT-LEDGER.json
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

import seam02_core  # noqa: E402 - MUST precede numpy/torch!
import numpy as np  # noqa: E402
import torch  # noqa: E402

from seam02_core import (  # noqa: E402
    ALL_INPUTS,
    BOUNDARIES_DENSE,
    CM_CACHE_DIR,
    EXP_SEAM02_DIR,
    SEAM01R_CACHE_DIR,
    SEAM02_CACHE_DIR,
    Seam02Watchdog,
    SeamSeparatedOrgan,
    compute_exact_public_targets_batch,
    forward_seam_objective_batch,
    sha256_file,
)
from fpi_0a3t_env import configure_cpu_process, process_cpu_seconds, sample_process_tree_rss_mib  # noqa: E402
from fpi_0b2a_models import model_state_sha256  # noqa: E402
from run_seam01r_train_16fits import _eval_train_fixture  # noqa: E402

CKPT_DIR = SEAM02_CACHE_DIR / "checkpoints"
CKPT_DIR.mkdir(parents=True, exist_ok=True)
MILESTONES = (60, 120, 300, 600)


def main() -> None:
    configure_cpu_process(threads=2)
    base_rss = sample_process_tree_rss_mib()["total_rss_mib"]
    wd = Seam02Watchdog(stage_name="Gate04_4_Bounded_F0_Fits_u600", base_rss_mib=base_rss)
    wd.start()

    try:
        pop_lock = json.loads((EXP_SEAM02_DIR / "DEVELOPMENTAL-EXCHANGE-POPULATION-LOCK.json").read_text(encoding="utf-8"))
        if float(pop_lock["preflight_4_f0_fits_proj_cpu_s"]) > 360.0:
            raise RuntimeError(f"Aborted before training: projected {pop_lock['preflight_4_f0_fits_proj_cpu_s']}s > 360.0s!")

        with open(CM_CACHE_DIR / "cm_world_bundle.pkl", "rb") as fh:
            cm_b = pickle.load(fh)
        with open(SEAM01R_CACHE_DIR / "prep_01r_cache.pkl", "rb") as fh:
            prep01r = pickle.load(fh)

        tp = cm_b["train_pool"]
        y_tbl = cm_b["y_tbl"]
        canon_tp = prep01r["canon_train_pool"]
        schedules = prep01r["schedules_600"]
        all_inp_np = np.asarray(ALL_INPUTS, dtype=np.int64)

        tr_arb = prep01r["train_eval_arb"]
        tr_gk = prep01r["train_eval_gk"]
        tg_arb = compute_exact_public_targets_batch(tr_arb["sx_idx"], tr_arb["sy"], tr_arb["qx_idx"], BOUNDARIES_DENSE)
        tg_gk = compute_exact_public_targets_batch(tr_gk["sx_idx"], tr_gk["sy"], tr_gk["qx_idx"], BOUNDARIES_DENSE)

        fit_specs = [
            ("F0-KP", "G-K", tr_gk, tg_gk),
            ("F0-P", "G-A", tr_arb, tg_arb),
        ]

        fit_records: List[Dict[str, Any]] = []
        for arm_name, geom, tr_fix, tg_fix in fit_specs:
            for sd in (20261204, 20261205):
                fit_id = f"{arm_name}_s{sd}"
                sch = schedules[f"s{sd}"]
                r_arr, g_arr = sch["rules"], sch["geoms"]

                mod = SeamSeparatedOrgan("F", 0, seed=sd)
                init_sha = model_state_sha256(mod)
                opt = torch.optim.AdamW(mod.parameters(), lr=3e-3, weight_decay=1e-4)

                m0_diag = _eval_train_fixture(mod, tr_fix, tg_fix)
                milestones: List[Dict[str, Any]] = [{"update": 0, **m0_diag}]
                ckpt_files: Dict[str, Any] = {}

                fc0 = process_cpu_seconds()
                ft0 = time.perf_counter()
                for upd in range(1, 601):
                    bi = upd - 1
                    r_b, g_b = r_arr[bi], g_arr[bi]
                    if geom == "G-K":
                        sxi = canon_tp["sK_canon_idx81"][g_b]
                        qxi, qxt = canon_tp["q_idx81"][g_b], canon_tp["q_x_int"][g_b]
                    else:
                        sxi = tp["sK_idx81"][g_b]
                        qxi, qxt = tp["q_idx81"][g_b], tp["q_x_int"][g_b]
                    sxt = all_inp_np[sxi]
                    syb = y_tbl[r_b[:, None], sxi]
                    tgb = compute_exact_public_targets_batch(sxi, syb, qxi, BOUNDARIES_DENSE)

                    mod.train()
                    opt.zero_grad()
                    out = forward_seam_objective_batch(
                        mod,
                        torch.from_numpy(sxt),
                        torch.from_numpy(syb),
                        torch.from_numpy(qxt),
                        tgb,
                        BOUNDARIES_DENSE,
                        use_state_sup=True,
                    )
                    out["loss_total"].backward()
                    grad_norm = float(torch.nn.utils.clip_grad_norm_(mod.parameters(), 2.0).item())
                    opt.step()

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
                            **md_tr,
                        })

                fit_cpu = round(max(0.0, process_cpu_seconds() - fc0), 4)
                fit_wall = round(time.perf_counter() - ft0, 4)
                fit_records.append({
                    "fit_id": fit_id,
                    "arm": arm_name,
                    "family": "F",
                    "d_dim": 0,
                    "geometry": geom,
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
                m600 = next(x for x in milestones if x["update"] == 600)
                print(f"FINISHED {fit_id}: cpu={fit_cpu}s | u600 tr_acc8={m600['train_step8_acc']} cll8={m600['train_step8_cll']}", flush=True)

        led = wd.finish(status="succeeded")
        total_cpu = round(sum(r["fit_cpu_s"] for r in fit_records), 4)
        (EXP_SEAM02_DIR / "MATCHED-F0-TRAINING-AND-FIT-LEDGER.json").write_text(json.dumps({
            "run_id": "FPI-SEAM-02-DEV-PRES-V01",
            "total_fits_executed": len(fit_records),
            "max_fits_authorized": 4,
            "actual_4fits_cpu_s": total_cpu,
            "optimizer": {"type": "AdamW", "lr": 0.003, "weight_decay": 0.0001, "grad_clip": 2.0, "alpha_public_marginals": 0.2},
            "fits": fit_records,
            "ledger_entry": led,
        }, indent=2), encoding="utf-8")
        print("FPI-SEAM-02 4 F0 FITS COMPLETE:", json.dumps({"actual_4fits_cpu_s": total_cpu, "cum_cpu_s": led["cum_cpu_s"]}, indent=2))
    except Exception as exc:
        wd.finish(status="failed", error_msg=str(exc))
        raise


if __name__ == "__main__":
    main()
