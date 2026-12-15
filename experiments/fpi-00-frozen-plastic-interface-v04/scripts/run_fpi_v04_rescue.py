"""FPI-00 Stage 0A.2R v04 Supervisor: Expeditions 03, 04, and 05 Under Gate 00 R01-R04 Guard.
Runs strictly CPU-only (CUDA_VISIBLE_DEVICES=-1, 2 threads, 0x4000, <= 2,048 MiB inc tree RSS).
Enforces strict TRAIN->TUNE gate eligibility: if no arm clears TUNE gates, stops WITHOUT touching DEV_B_CONFIRM.
Otherwise runs ONE single-shot evaluation on DEV_B_CONFIRM alongside fixed R0/R1 comparators.
"""
from __future__ import annotations

import argparse
import datetime as dt
import json
import os
import pathlib
import subprocess
import sys
import time

sys.dont_write_bytecode = True
os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
os.environ["OMP_NUM_THREADS"] = "2"
os.environ["MKL_NUM_THREADS"] = "2"

V03_ROOT = pathlib.Path(r"C:\code land\clean-rust\experiments\fpi-00-frozen-plastic-interface-v03")
V04_ROOT = pathlib.Path(r"C:\code land\clean-rust\experiments\fpi-00-frozen-plastic-interface-v04")
RUN_V04 = pathlib.Path(r"D:\codex-runs\fpi-00-frozen-plastic-interface-v04")
WORK_DIR = RUN_V04 / "stage0a2r_work"
WORKER_PY = V04_ROOT / "scripts" / "fpi_v04_risc_worker.py"

sys.path.insert(0, str(V03_ROOT / "scripts"))
import run_fpi_v03_gate00 as g00  # noqa: E402

SEEDS = (20261202, 20261203)


def append_resource_ledger(rec: dict) -> None:
    line = json.dumps(rec) + "\n"
    for p in (RUN_V04 / "RESOURCE-LEDGER.jsonl", V04_ROOT / "RESOURCE-LEDGER.jsonl"):
        with p.open("a", encoding="utf-8") as f:
            f.write(line)


def run_worker(guard: g00.ResourceGuard, args: list[str], label: str) -> tuple[dict, float]:
    env = os.environ.copy()
    env["CUDA_VISIBLE_DEVICES"] = "-1"
    env["OMP_NUM_THREADS"] = "2"
    env["MKL_NUM_THREADS"] = "2"
    t0 = time.perf_counter()
    proc = subprocess.Popen([sys.executable, "-B", str(WORKER_PY)] + args, env=env, creationflags=g00.BELOW_NORMAL_PRIORITY_CLASS)
    guard.active_proc = proc
    rc = proc.wait()
    guard.active_proc = None
    w_s = round(time.perf_counter() - t0, 3)
    guard.cumulative_worker_cpu_s += w_s
    assert guard.breach is None, f"Resource breach during {label}: {guard.breach}"
    assert rc == 0, f"Worker failed ({label}) rc={rc}"
    out_p = pathlib.Path(args[args.index("--out-json") + 1])
    return json.loads(out_p.read_text(encoding="utf-8")), w_s


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--resume-confirm", action="store_true")
    cli = ap.parse_args()

    WORK_DIR.mkdir(parents=True, exist_ok=True)
    base_tree = g00.sample_process_tree(os.getpid())
    pause_p = V04_ROOT / "RESOURCE-BOUNDARY-PAUSE-RESCUE.json"
    if pause_p.exists():
        pause_p.unlink()

    t_all0 = time.perf_counter()
    with g00.ResourceGuard(os.getpid(), "V04_STAGE0A2R_RESCUE_CPU", base_tree["tree_rss_mib"], pause_p) as guard:
        if cli.resume_confirm:
            r0_tune = json.loads((WORK_DIR / "r0_tune.json").read_text(encoding="utf-8"))
            arm_runs = {f"{arch}_dual_s{seed}": json.loads((WORK_DIR / f"tune_{arch}_dual_s{seed}.json").read_text(encoding="utf-8")) for arch in ("R2", "R3", "R4") for seed in SEEDS}
            ctrl_weak = json.loads((WORK_DIR / "ctrl_R3_weak.json").read_text(encoding="utf-8"))
            ctrl_l14 = json.loads((WORK_DIR / "ctrl_R3_l14.json").read_text(encoding="utf-8"))
            ctrl_l15 = json.loads((WORK_DIR / "ctrl_R3_l15.json").read_text(encoding="utf-8"))
            ctrl_misc = json.loads((WORK_DIR / "ctrl_misc.json").read_text(encoding="utf-8"))
        else:
            # 1. R0 + NC_06 + within-split address pairs on DEV_B_TUNE
            r0_tune, _ = run_worker(guard, ["--mode", "r0_and_pairs", "--eval-split", "DEV_B_TUNE", "--out-json", str(WORK_DIR / "r0_tune.json")], "r0_tune")

            # 2. Candidate RISC ladder (R2, R3, R4 x 2 seeds) on DEV_B_TUNE
            arm_runs = {}
            for arch in ("R2", "R3", "R4"):
                for seed in SEEDS:
                    tag = f"{arch}_dual_s{seed}"
                    out_p = WORK_DIR / f"tune_{tag}.json"
                    res, w_s = run_worker(
                        guard,
                        ["--mode", "train_eval_arm", "--arch", arch, "--depth", "dual", "--seed", str(seed), "--epochs", "120", "--eval-split", "DEV_B_TUNE", "--out-json", str(out_p)],
                        f"tune:{tag}",
                    )
                    arm_runs[tag] = res

            # 3. Matched attribution controls (Weak supervision, Single-depth L14/L15 on top ordered architecture R3, plus random/destruction/BoW)
            ctrl_weak, _ = run_worker(guard, ["--mode", "train_eval_arm", "--arch", "R3", "--depth", "dual", "--seed", "20261202", "--epochs", "120", "--weak-only", "--eval-split", "DEV_B_TUNE", "--out-json", str(WORK_DIR / "ctrl_R3_weak.json")], "ctrl:R3_weak")
            ctrl_l14, _ = run_worker(guard, ["--mode", "train_eval_arm", "--arch", "R3", "--depth", "l14", "--seed", "20261202", "--epochs", "120", "--eval-split", "DEV_B_TUNE", "--out-json", str(WORK_DIR / "ctrl_R3_l14.json")], "ctrl:R3_l14")
            ctrl_l15, _ = run_worker(guard, ["--mode", "train_eval_arm", "--arch", "R3", "--depth", "l15", "--seed", "20261202", "--epochs", "120", "--eval-split", "DEV_B_TUNE", "--out-json", str(WORK_DIR / "ctrl_R3_l15.json")], "ctrl:R3_l15")
            ctrl_misc, _ = run_worker(guard, ["--mode", "controls", "--arch", "R3", "--eval-split", "DEV_B_TUNE", "--out-json", str(WORK_DIR / "ctrl_misc.json")], "ctrl:misc")

        # 4. Evaluate TUNE Prerequisite Gates cleanly BEFORE any DEV_B_CONFIRM contact
        nc06_tune_lin = r0_tune["nc06_query_only"]["lin"]
        nc06_tune_mlp = r0_tune["nc06_query_only"]["mlp"]
        pairs_tune = r0_tune["pairs_abs_diff"]
        shared_tune_ok = (
            nc06_tune_lin["forced_choice_ba"] <= 0.40 and nc06_tune_lin["ci95_hi"] <= 0.45
            and nc06_tune_mlp["forced_choice_ba"] <= 0.40 and nc06_tune_mlp["ci95_hi"] <= 0.45
            and pairs_tune["same_ctx"]["lin"]["forced_choice_ba"] >= 0.60
            and pairs_tune["same_ent"]["lin"]["forced_choice_ba"] >= 0.60
            and pairs_tune["same_key"]["lin"]["forced_choice_ba"] >= 0.60
        )

        # Check aggregate (2-seed mean) AND per-run eligibility cleanly
        ledger_rows = []
        for tag, res in arm_runs.items():
            d0 = res["oracle_ladder"]["D0"]
            arm_ok = (
                d0["observed_value_ba"] >= 0.90
                and d0["relation_role_ba"] >= 0.90
                and d0["bin_role_swap_ba"] >= 0.60
                and d0["corr_3cls_ba"] >= 0.60
                and d0["swap_recall"] >= 0.60
                and d0["wrong_query_address_commits"] == 0
                and shared_tune_ok
            )
            ledger_rows.append({
                "id": tag,
                "arch": res["arch"],
                "depth": res["depth"],
                "seed": res["seed"],
                "n_params": res["n_params"],
                "shared_tune_ok": shared_tune_ok,
                "arm_tune_ok": arm_ok,
                "tune_corr_3cls_ba": d0["corr_3cls_ba"],
                "tune_bin_role_swap_ba": d0["bin_role_swap_ba"],
                "tune_swap_recall": d0["swap_recall"],
                "tune_bin_seen_syntax_ba": d0["bin_seen_syntax_ba"],
                "tune_bin_unseen_syntax_ba": d0["bin_unseen_syntax_ba"],
                "tune_obs_val_ba": d0["observed_value_ba"],
                "tune_rel_ba": d0["relation_role_ba"],
                "tune_exact_full_record_acc": d0["exact_full_record_acc"],
                "tune_wrong_qry_writes": d0["wrong_query_address_commits"],
                "tune_composite": round((d0["corr_3cls_ba"] + d0["bin_role_swap_ba"] + d0["swap_recall"] + d0["exact_full_record_acc"]) / 4.0, 6),
            })

        # Add R0 pooled baseline row to TUNE selection ledger (for completeness)
        r0_c3 = r0_tune["r0_pooled_corr3"]["lin"]["forced_choice_ba"]
        r0_b = r0_tune["r0_pooled_bin"]["lin"]["forced_choice_ba"]
        ledger_rows.append({
            "id": "R0_PooledRef_L15Q_lin",
            "arch": "R0",
            "depth": "l15_mean",
            "seed": 0,
            "n_params": 2048 * 3,
            "shared_tune_ok": shared_tune_ok,
            "arm_tune_ok": False,
            "tune_corr_3cls_ba": r0_c3,
            "tune_bin_role_swap_ba": r0_b,
            "tune_swap_recall": None,
            "tune_composite": round(0.5 * (r0_c3 + r0_b), 6),
        })

        ledger_sorted = sorted(ledger_rows, key=lambda x: (int(x["arm_tune_ok"]), x["tune_composite"]), reverse=True)
        winner = ledger_sorted[0]
        with (V04_ROOT / "V04-SENSOR-SELECTION-LEDGER.jsonl").open("w", encoding="utf-8") as f:
            for row in ledger_sorted:
                f.write(json.dumps({**row, "selected_winner": (row["id"] == winner["id"])}) + "\n")

        # 5. Strictly gated single-shot confirmation on DEV_B_CONFIRM
        confirm_res = None
        r0_confirm = None
        confirm_gates = {}
        confirm_executed = False
        if winner["arm_tune_ok"]:
            confirm_executed = True
            confirm_res, _ = run_worker(
                guard,
                [
                    "--mode", "train_eval_arm",
                    "--arch", winner["arch"], "--depth", winner["depth"], "--seed", str(winner["seed"]),
                    "--epochs", "120", "--eval-split", "DEV_B_CONFIRM",
                    "--out-json", str(WORK_DIR / "confirm_winner.json"),
                ],
                f"confirm:{winner['id']}",
            )
            r0_confirm, _ = run_worker(
                guard,
                ["--mode", "r0_and_pairs", "--eval-split", "DEV_B_CONFIRM", "--out-json", str(WORK_DIR / "r0_confirm.json")],
                "confirm:r0",
            )
            cd0 = confirm_res["oracle_ladder"]["D0"]
            nc_cf_l = r0_confirm["nc06_query_only"]["lin"]
            nc_cf_m = r0_confirm["nc06_query_only"]["mlp"]
            pr_cf = r0_confirm["pairs_abs_diff"]
            ex = confirm_res["confirm_extras"]

            confirm_gates = {
                "nc06_lin_ok": nc_cf_l["forced_choice_ba"] <= 0.40 and nc_cf_l["ci95_hi"] <= 0.45,
                "nc06_mlp_ok": nc_cf_m["forced_choice_ba"] <= 0.40 and nc_cf_m["ci95_hi"] <= 0.45,
                "observed_value_ge_090": cd0["observed_value_ba"] >= 0.90,
                "relation_role_ge_090": cd0["relation_role_ba"] >= 0.90,
                "same_ctx_ge_060": pr_cf["same_ctx"]["lin"]["forced_choice_ba"] >= 0.60,
                "same_ent_ge_060": pr_cf["same_ent"]["lin"]["forced_choice_ba"] >= 0.60,
                "same_key_ge_060": pr_cf["same_key"]["lin"]["forced_choice_ba"] >= 0.60,
                "bin_role_swap_ge_060": cd0["bin_role_swap_ba"] >= 0.60,
                "corr_3cls_ge_060": cd0["corr_3cls_ba"] >= 0.60,
                "swap_recall_ge_060": cd0["swap_recall"] >= 0.60,
                "zero_wrong_qry_writes": cd0["wrong_query_address_commits"] == 0,
                "stream_slice_obs_val_ge_090": ex["stream_slice_obs_val_acc"] >= 0.90,
                "stream_slice_rel_ge_090": ex["stream_slice_rel_acc"] >= 0.90,
                "desired_ge_075": cd0["bin_role_swap_ba"] >= 0.75 and cd0["corr_3cls_ba"] >= 0.75 and cd0["swap_recall"] >= 0.75,
            }
            full_min = all([
                confirm_gates["nc06_lin_ok"], confirm_gates["nc06_mlp_ok"],
                confirm_gates["observed_value_ge_090"], confirm_gates["relation_role_ge_090"],
                confirm_gates["same_ctx_ge_060"], confirm_gates["same_ent_ge_060"], confirm_gates["same_key_ge_060"],
                confirm_gates["bin_role_swap_ge_060"], confirm_gates["corr_3cls_ge_060"], confirm_gates["swap_recall_ge_060"],
                confirm_gates["zero_wrong_qry_writes"],
                confirm_gates["stream_slice_obs_val_ge_090"], confirm_gates["stream_slice_rel_ge_090"],
            ])
            if full_min and confirm_gates["desired_ge_075"]:
                disp = "FULL_RESCUE_CONFIRMED_TARGET_READY_FOR_0A3_DESIGN"
            elif full_min:
                disp = "FULL_RESCUE_CONFIRMED_MINIMUM_READY_FOR_0A3_DESIGN"
            elif cd0["bin_role_swap_ba"] >= 0.60 and cd0["swap_recall"] >= 0.60:
                disp = "MECHANISTIC_RESCUE_PARTIAL_CONFIRMATION_HOLD"
            else:
                disp = "BOUNDED_NEGATIVE_CONFIRMATION_HOLD"
        else:
            disp = "BOUNDED_NEGATIVE_NO_TUNE_QUALIFIER_STOP_HOLD"

    summary = {
        "schema": "kammi.fpi00.v04.rescue_summary.v1",
        "campaign": "fpi-00-frozen-plastic-interface-v04",
        "timestamp_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
        "disposition_code": disp,
        "confirm_executed": confirm_executed,
        "r0_and_pairs_tune": r0_tune,
        "tune_arms": arm_runs,
        "tune_controls": {"weak": ctrl_weak, "l14_only": ctrl_l14, "l15_only": ctrl_l15, "misc": ctrl_misc},
        "tune_ledger_top": ledger_sorted,
        "selected_winner": winner,
        "confirm_result": confirm_res,
        "r0_and_pairs_confirm": r0_confirm,
        "confirm_gates": confirm_gates,
        "resource_summary": {
            "wall_seconds": round(time.perf_counter() - t_all0, 3),
            "peak_tree_inc_rss_mib": round(guard.max_tree_inc_rss_mib, 2),
            "peak_tree_rss_mib": round(guard.max_tree_rss_mib, 2),
            "min_host_avail_mib": round(guard.min_host_avail_mib, 2),
            "cum_cpu_s": round(guard.cumulative_worker_cpu_s, 3),
        },
    }
    (V04_ROOT / "RESCUE-EXECUTION-SUMMARY.json").write_text(json.dumps(summary, indent=2), encoding="utf-8")

    append_resource_ledger({
        "phase": "EXP03_05_ISOLATED_CPU_RISC_RESCUE",
        "timestamp_utc": summary["timestamp_utc"],
        "peak_tree_inc_rss_mib": summary["resource_summary"]["peak_tree_inc_rss_mib"],
        "min_host_avail_mib": summary["resource_summary"]["min_host_avail_mib"],
        "cum_cpu_s": summary["resource_summary"]["cum_cpu_s"],
        "wall_seconds": summary["resource_summary"]["wall_seconds"],
        "disposition_code": disp,
    })

    if confirm_executed:
        cd0 = confirm_res["oracle_ladder"]["D0"]
        print(
            f"V04_RESCUE DONE | disp={disp} | winner={winner['id']} "
            f"| CONFIRM corr3={cd0['corr_3cls_ba']:.4f} bin={cd0['bin_role_swap_ba']:.4f} "
            f"swap_rec={cd0['swap_recall']:.4f} full_rec={cd0['exact_full_record_acc']:.4f} "
            f"| tree_inc={guard.max_tree_inc_rss_mib:.1f} MiB"
        )
    else:
        print(f"V04_RESCUE STOPPED AT TUNE | disp={disp} | top={winner['id']} | tree_inc={guard.max_tree_inc_rss_mib:.1f} MiB")


if __name__ == "__main__":
    main()
