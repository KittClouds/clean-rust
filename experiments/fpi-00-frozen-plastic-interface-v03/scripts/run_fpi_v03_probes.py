"""FPI-00 Stage 0A.2R Supervisor: Expeditions 04 & 05 Isolated CPU Probes.
Enforces Gate 00 R01-R04 in-flight ResourceGuard:
  - CUDA_VISIBLE_DEVICES="-1", OMP/MKL/torch threads=2, BelowNormal (0x4000)
  - Serialized single subprocess per surface/task
  - Live process-tree incremental RSS <= 2,048 MiB, host free RAM >= 2,048 MiB
  - Clean TRAIN->TUNE selection before single-shot untouched DEV_R_CONFIRM evaluation
"""
from __future__ import annotations

import ctypes
import ctypes.wintypes as wt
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
RUN_V03 = pathlib.Path(r"D:\codex-runs\fpi-00-frozen-plastic-interface-v03")
PROBE_WORK = RUN_V03 / "stage0a2r_probes"
WORKER_SCRIPT = V03_ROOT / "scripts" / "fpi_v03_stage0a2r_worker.py"

sys.path.insert(0, str(V03_ROOT / "scripts"))
import fpi_v03_stage0a2r_worker as wk  # noqa: E402
import run_fpi_v03_gate00 as g00  # noqa: E402


def append_resource_ledger(rec: dict) -> None:
    line = json.dumps(rec) + "\n"
    for p in (RUN_V03 / "RESOURCE-LEDGER.jsonl", V03_ROOT / "RESOURCE-LEDGER.jsonl"):
        with p.open("a", encoding="utf-8") as f:
            f.write(line)


def run_worker_subproc(args: list[str], guard: g00.ResourceGuard, label: str) -> tuple[dict, dict]:
    env = os.environ.copy()
    env["CUDA_VISIBLE_DEVICES"] = "-1"
    env["OMP_NUM_THREADS"] = "2"
    env["MKL_NUM_THREADS"] = "2"

    cmd = [sys.executable, "-B", str(WORKER_SCRIPT)] + args
    t0 = time.perf_counter()
    proc = subprocess.Popen(cmd, env=env, creationflags=g00.BELOW_NORMAL_PRIORITY_CLASS)
    guard.active_proc = proc
    rc = proc.wait()
    guard.active_proc = None
    wall_s = round(time.perf_counter() - t0, 3)
    guard.cumulative_worker_cpu_s += wall_s
    assert guard.breach is None, f"Resource breach during {label}: {guard.breach}"
    assert rc == 0, f"Worker failed ({label}) with exit code {rc}"
    out_idx = args.index("--out-json") + 1
    out_p = pathlib.Path(args[out_idx])
    data = json.loads(out_p.read_text(encoding="utf-8"))
    return data, {"label": label, "wall_s": wall_s, "worker_mem": data.get("memory", {})}


def main() -> None:
    PROBE_WORK.mkdir(parents=True, exist_ok=True)
    wk.setup_worker()
    base_tree = g00.sample_process_tree(os.getpid())
    baseline_rss = base_tree["tree_rss_mib"]
    pause_p = V03_ROOT / "RESOURCE-BOUNDARY-PAUSE-STAGE0A2R.json"
    if pause_p.exists():
        pause_p.unlink()

    t_all0 = time.perf_counter()
    worker_logs = []
    with g00.ResourceGuard(os.getpid(), "STAGE0A2R_EXP04_EXP05", baseline_rss, pause_p) as guard:
        # 1. NC-07 width controls (including 6144 C/3 Dup_L15Q_x3)
        nc07_out = PROBE_WORK / "nc07.json"
        nc07_res, wlog = run_worker_subproc(["--mode", "nc07", "--out-json", str(nc07_out)], guard, "nc07")
        worker_logs.append(wlog)
        nc07_map = nc07_res["results"]

        # 2. All 10 candidate surface evaluations on DEV_R_TRAIN -> DEV_R_TUNE
        surf_tune = {}
        for sname, parts, width, tier in wk.CANDIDATE_SURFACES:
            out_p = PROBE_WORK / f"tune_{sname}.json"
            res, wlog = run_worker_subproc(["--mode", "surface_tune", "--surface", sname, "--out-json", str(out_p)], guard, f"tune:{sname}")
            surf_tune[sname] = {**res, "width": width, "tier": tier}
            worker_logs.append(wlog)

        # 3. All 4 pairwise Obs-vs-Query geometry evaluations on DEV_R_TRAIN -> DEV_R_TUNE
        pair_tune = {}
        for pname, op, qp in wk.PAIRWISE_CF_SPECS:
            out_p = PROBE_WORK / f"tune_{pname}.json"
            res, wlog = run_worker_subproc(["--mode", "pairwise_tune", "--pair-name", pname, "--out-json", str(out_p)], guard, f"tune:{pname}")
            pair_tune[pname] = res
            worker_logs.append(wlog)

        # 4. Clean DEV_R_TUNE selection (zero contact with DEV_R_CONFIRM)
        # Check base surface gate eligibility on TRAIN->TUNE
        def _surface_gates(sname: str) -> dict:
            t = surf_tune[sname]["tasks"]
            nc06_lin_ok = t["nc06_noobs_latent"]["lin"]["forced_choice_ba"] <= 0.40 and t["nc06_noobs_latent"]["lin"]["ci95_hi"] <= 0.45
            nc06_mlp_ok = t["nc06_noobs_latent"]["mlp"]["forced_choice_ba"] <= 0.40 and t["nc06_noobs_latent"]["mlp"]["ci95_hi"] <= 0.45
            nc06_pt_ok = t["nc06_noobs_latent"]["lin"]["forced_choice_ba"] <= 0.40 and t["nc06_noobs_latent"]["mlp"]["forced_choice_ba"] <= 0.40
            ov_ok = t["observed_value"]["lin"]["forced_choice_ba"] >= 0.90
            rel_ok = t["relation_role"]["lin"]["forced_choice_ba"] >= 0.90
            sc_ok = t["same_ctx__abs_diff"]["lin"]["forced_choice_ba"] >= 0.60
            se_ok = t["same_ent__abs_diff"]["lin"]["forced_choice_ba"] >= 0.60
            sk_ok = t["same_key__abs_diff"]["lin"]["forced_choice_ba"] >= 0.60
            return {
                "nc06_pt_ok": nc06_pt_ok,
                "nc06_strict_ci_ok": nc06_lin_ok and nc06_mlp_ok,
                "observed_value_ok": ov_ok,
                "relation_role_ok": rel_ok,
                "same_ctx_ok": sc_ok,
                "same_ent_ok": se_ok,
                "same_key_ok": sk_ok,
                "base_gates_ok": nc06_pt_ok and ov_ok and rel_ok and sc_ok and se_ok and sk_ok,
            }

        surf_eligibility = {sname: _surface_gates(sname) for sname, _, _, _ in wk.CANDIDATE_SURFACES}

        best_std_corr3 = max(
            max(surf_tune[s]["tasks"]["correspondence_3cls"]["lin"]["forced_choice_ba"],
                surf_tune[s]["tasks"]["correspondence_3cls"]["mlp"]["forced_choice_ba"])
            for s, _, w, _ in wk.CANDIDATE_SURFACES if w <= 4096
        )
        best_std_bin = max(
            max(surf_tune[s]["tasks"]["bin_role_swap"]["lin"]["forced_choice_ba"],
                surf_tune[s]["tasks"]["bin_role_swap"]["mlp"]["forced_choice_ba"])
            for s, _, w, _ in wk.CANDIDATE_SURFACES if w <= 4096
        )

        candidates = []
        for sname, _, width, tier in wk.CANDIDATE_SURFACES:
            t = surf_tune[sname]["tasks"]
            elig = surf_eligibility[sname]["base_gates_ok"]
            for arch in ("lin", "mlp"):
                b_ba = t["bin_role_swap"][arch]["forced_choice_ba"]
                c_ba = t["correspondence_3cls"][arch]["forced_choice_ba"]
                width_ok = (width <= 4096) or (b_ba > best_std_bin and c_ba > best_std_corr3 and nc07_map["Dup_L15Q_x3"]["pass"])
                bind_ok = (b_ba >= 0.60 and c_ba >= 0.60)
                candidates.append({
                    "id": f"{sname}::surface_concat::{arch}",
                    "surface": sname,
                    "width": width,
                    "binding_mode": "surface_concat",
                    "binding_pair": sname,
                    "binding_arch": arch,
                    "base_gates_ok": elig,
                    "width_tier_ok": width_ok,
                    "binding_gates_ok": bind_ok,
                    "all_tune_gates_ok": elig and width_ok and bind_ok,
                    "tune_bin_swap": b_ba,
                    "tune_corr_3cls": c_ba,
                    "tune_composite": round(0.5 * (b_ba + c_ba), 6),
                    "tune_nc06_max": max(t["nc06_noobs_latent"]["lin"]["forced_choice_ba"], t["nc06_noobs_latent"]["mlp"]["forced_choice_ba"]),
                    "tune_obs_val_lin": t["observed_value"]["lin"]["forced_choice_ba"],
                    "tune_rel_lin": t["relation_role"]["lin"]["forced_choice_ba"],
                })

        for pname, op, qp in wk.PAIRWISE_CF_SPECS:
            parent_s = f"Sensor_{op}_{qp}" if f"Sensor_{op}_{qp}" in surf_tune else "Sensor_L14O_L15Q"
            elig = surf_eligibility[parent_s]["base_gates_ok"]
            t_parent = surf_tune[parent_s]["tasks"]
            for gmode in ("abs_diff", "hadamard", "hybrid_4096"):
                gm = pair_tune[pname]["modes"][gmode]
                for arch in ("lin", "mlp"):
                    b_ba = gm["bin_role_swap"][arch]["forced_choice_ba"]
                    c_ba = gm["correspondence_3cls"][arch]["forced_choice_ba"]
                    bind_ok = (b_ba >= 0.60 and c_ba >= 0.60)
                    candidates.append({
                        "id": f"{parent_s}::{pname}::{gmode}::{arch}",
                        "surface": parent_s,
                        "width": 4096 if gmode == "hybrid_4096" else 2048,
                        "binding_mode": gmode,
                        "binding_pair": pname,
                        "binding_arch": arch,
                        "base_gates_ok": elig,
                        "width_tier_ok": True,
                        "binding_gates_ok": bind_ok,
                        "all_tune_gates_ok": elig and bind_ok,
                        "tune_bin_swap": b_ba,
                        "tune_corr_3cls": c_ba,
                        "tune_composite": round(0.5 * (b_ba + c_ba), 6),
                        "tune_nc06_max": max(t_parent["nc06_noobs_latent"]["lin"]["forced_choice_ba"], t_parent["nc06_noobs_latent"]["mlp"]["forced_choice_ba"]),
                        "tune_obs_val_lin": t_parent["observed_value"]["lin"]["forced_choice_ba"],
                        "tune_rel_lin": t_parent["relation_role"]["lin"]["forced_choice_ba"],
                    })

        candidates_sorted = sorted(
            candidates,
            key=lambda c: (
                int(c["all_tune_gates_ok"]),
                int(c["base_gates_ok"] and c["width_tier_ok"]),
                round(c["tune_composite"], 6),
                int(c["binding_arch"] == "lin"),
                int(c["width"] <= 4096),
            ),
            reverse=True,
        )
        winner = candidates_sorted[0]

        ledger_p = V03_ROOT / "V03-SENSOR-SELECTION-LEDGER.jsonl"
        with ledger_p.open("w", encoding="utf-8") as f:
            for c in candidates_sorted:
                f.write(json.dumps({**c, "selected_winner": (c["id"] == winner["id"])}) + "\n")

        # 5. Single-shot confirmation on untouched DEV_R_CONFIRM
        confirm_out = PROBE_WORK / "confirm_winner.json"
        confirm_res, wlog = run_worker_subproc(
            [
                "--mode", "confirm",
                "--surface", winner["surface"],
                "--binding-mode", winner["binding_mode"],
                "--binding-pair", winner["binding_pair"],
                "--binding-arch", winner["binding_arch"],
                "--out-json", str(confirm_out),
            ],
            guard,
            f"confirm:{winner['id']}",
        )
        worker_logs.append(wlog)

    # Guard stopped cleanly
    assert guard.breach is None, f"Resource breach: {guard.breach}"

    # Evaluate formal Stage 0A.2R confirmation gates on DEV_R_CONFIRM (no post-outcome revision!)
    ct = confirm_res["tasks"]
    b_arch = winner["binding_arch"]
    confirm_gates = {
        "selected_cleanly_on_tune": winner["all_tune_gates_ok"],
        "nc06_lin_le_040": ct["nc06_noobs_latent"]["lin"]["forced_choice_ba"] <= 0.40,
        "nc06_mlp_le_040": ct["nc06_noobs_latent"]["mlp"]["forced_choice_ba"] <= 0.40,
        "observed_value_ge_090": ct["observed_value"]["lin"]["forced_choice_ba"] >= 0.90,
        "relation_role_ge_090": ct["relation_role"]["lin"]["forced_choice_ba"] >= 0.90,
        "same_ctx_ge_060": ct["same_ctx"]["lin"]["forced_choice_ba"] >= 0.60,
        "same_ent_ge_060": ct["same_ent"]["lin"]["forced_choice_ba"] >= 0.60,
        "same_key_ge_060": ct["same_key"]["lin"]["forced_choice_ba"] >= 0.60,
        "bin_role_swap_ge_060": ct["bin_role_swap"][b_arch]["forced_choice_ba"] >= 0.60,
        "correspondence_3cls_ge_060": ct["correspondence_3cls"][b_arch]["forced_choice_ba"] >= 0.60,
        "bin_role_swap_target_ge_075": ct["bin_role_swap"][b_arch]["forced_choice_ba"] >= 0.75,
        "correspondence_3cls_target_ge_075": ct["correspondence_3cls"][b_arch]["forced_choice_ba"] >= 0.75,
    }
    all_min_pass = all([
        confirm_gates["selected_cleanly_on_tune"],
        confirm_gates["nc06_lin_le_040"],
        confirm_gates["nc06_mlp_le_040"],
        confirm_gates["observed_value_ge_090"],
        confirm_gates["relation_role_ge_090"],
        confirm_gates["same_ctx_ge_060"],
        confirm_gates["same_ent_ge_060"],
        confirm_gates["same_key_ge_060"],
        confirm_gates["bin_role_swap_ge_060"],
        confirm_gates["correspondence_3cls_ge_060"],
    ])
    target_pass = all_min_pass and confirm_gates["bin_role_swap_target_ge_075"] and confirm_gates["correspondence_3cls_target_ge_075"]
    if target_pass:
        disposition_code = "PASS_TARGET_CONFIRMED_READY_FOR_0A3_DESIGN"
    elif all_min_pass:
        disposition_code = "PASS_MINIMUM_CONFIRMED_READY_FOR_0A3_DESIGN"
    else:
        disposition_code = "STAGE_0A2R_CONFIRMATION_INCOMPLETE_HOLD"

    summary = {
        "campaign": "fpi-00-frozen-plastic-interface-v03",
        "stage": "0A.2R_EXP04_EXP05",
        "timestamp_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
        "nc07": nc07_map,
        "surface_eligibility": surf_eligibility,
        "top_10_tune_candidates": candidates_sorted[:10],
        "selected_winner": winner,
        "confirm_results": confirm_res,
        "confirm_gates": confirm_gates,
        "disposition_code": disposition_code,
        "resource_summary": {
            "wall_seconds": round(time.perf_counter() - t_all0, 3),
            "peak_tree_inc_rss_mib": round(guard.max_tree_inc_rss_mib, 2),
            "peak_tree_rss_mib": round(guard.max_tree_rss_mib, 2),
            "min_host_avail_mib": round(guard.min_host_avail_mib, 2),
            "max_cum_cpu_s": round(guard.cumulative_worker_cpu_s, 3),
            "worker_count": len(worker_logs),
        },
    }
    (V03_ROOT / "STAGE0A2R-PROBE-SUMMARY.json").write_text(json.dumps(summary, indent=2), encoding="utf-8")

    # Compact surf_tune + pair_tune dump for atlas generation (without duplicating raw arrays)
    (PROBE_WORK / "all_tune_compact.json").write_text(
        json.dumps({"surf_tune": surf_tune, "pair_tune": pair_tune, "candidates_sorted": candidates_sorted}, indent=2),
        encoding="utf-8",
    )

    append_resource_ledger({
        "phase": "EXP04_EXP05_ISOLATED_CPU_PROBES",
        "timestamp_utc": summary["timestamp_utc"],
        "peak_tree_inc_rss_mib": summary["resource_summary"]["peak_tree_inc_rss_mib"],
        "min_host_avail_mib": summary["resource_summary"]["min_host_avail_mib"],
        "cum_cpu_s": summary["resource_summary"]["max_cum_cpu_s"],
        "wall_seconds": summary["resource_summary"]["wall_seconds"],
        "disposition_code": disposition_code,
    })

    ct_b = ct["bin_role_swap"][b_arch]["forced_choice_ba"]
    ct_c = ct["correspondence_3cls"][b_arch]["forced_choice_ba"]
    print(
        f"EXP04_05 DONE | disp={disposition_code} | winner={winner['id']} "
        f"| confirm_bin_swap={ct_b:.4f} | confirm_corr_3cls={ct_c:.4f} "
        f"| tree_inc_rss={guard.max_tree_inc_rss_mib:.1f} MiB"
    )


if __name__ == "__main__":
    main()
