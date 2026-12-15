"""
FPI-00 Stage 0B.2B-I-L · Gates 05-08 Runner:
  - Gate 05: 8 Bounded Positive-Control Microfits (2 arches x 2 seeds x 2 instruments L3/L4, <=120 updates/fit)
  - Gate 06: Causal Evaluation (A0 seq/indep, A1 nosupp, A2 withheld, L4 alt-swap, CI-B post-ZeroP, CI-C zeroP-all)
  - Gate 07: Prospective Screen Checks (L3 >=0.90; L4 >=0.75, >=+0.15 vs A2, NLL gain, alt-follow)
  - Gate 08: P Geometry Comparison vs Predecessor Failed Acquisition Population (ZERO rank interventions!)
"""
from __future__ import annotations

import hashlib
import json
import math
import os
import pickle
import sys
import time
from pathlib import Path
from typing import Any, Dict, List, Sequence, Tuple

import numpy as np

os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
import torch  # noqa: E402
import torch.nn as nn  # noqa: E402

torch.set_num_threads(2)

SCRIPT_DIR = Path(__file__).resolve().parent
EXP_LOC_DIR = SCRIPT_DIR.parent
REPO_ROOT = EXP_LOC_DIR.parent.parent
EXP_PILOT_DIR = REPO_ROOT / "experiments" / "fpi-00-acquisition-pilot-0b2bip-v01"
EXP_PILOT_SCRIPTS = EXP_PILOT_DIR / "scripts"
EXP_0A3T_SCRIPTS = REPO_ROOT / "experiments" / "fpi-00-adaptive-frontier-0a3t-v01" / "scripts"
EXP_0B2BI_SCRIPTS = REPO_ROOT / "experiments" / "fpi-00-acquisition-witness-0b2bi-v01" / "scripts"

LOC_CACHE_DIR = Path(r"D:\codex-runs\fpi-00-failure-localization-0b2bil-v01")
CKPT_DIR = LOC_CACHE_DIR / "checkpoints"
CKPT_DIR.mkdir(parents=True, exist_ok=True)

sys.path.insert(0, str(EXP_0A3T_SCRIPTS))
sys.path.insert(0, str(EXP_0B2BI_SCRIPTS))
sys.path.insert(0, str(EXP_PILOT_SCRIPTS))

from fpi_0a3t_env import (  # noqa: E402
    configure_cpu_process,
    host_ram_status,
    process_cpu_seconds,
    sample_process_tree_rss_mib,
)
from ternary_affine_witness import score_e2op_queries  # noqa: E402
from e2op_pilot_models import (  # noqa: E402
    forward_e2op_batch,
    instantiate_fresh_e2op_model,
    model_state_sha256,
    pack_e2op_batch,
)

SEEDS = (20261204, 20261205)
ARCHES = ("P0_MatchedFixedP_W64", "P1_PlasticCTM_FastP_T4_W64")
TOTAL_CPU_CAP_S = 1200.0
MIN_AVAIL_RAM_MIB = 2048.0


def _sha256_file(p: Path) -> str:
    return hashlib.sha256(p.read_bytes()).hexdigest()


def eval_world(
    arch: str,
    mod: nn.Module,
    eps: List[Dict[str, Any]],
    *,
    withhold: bool = False,
    no_support: bool = False,
    post_zero: bool = False,
    zero_all: bool = False,
    indep_fork: bool = False,
    collect_telem: bool = False,
) -> Dict[str, Any]:
    mod.eval()
    batch = pack_e2op_batch(eps, withhold_support_labels=withhold, no_support_query_only=no_support)
    with torch.no_grad():
        r = forward_e2op_batch(
            arch, mod, batch,
            post_support_zeroP=post_zero,
            zeroP_throughout=zero_all,
            independent_query_forks=indep_fork,
            collect_telemetry=collect_telem,
            record_span_world=(0 if collect_telem else None),
        )
    probs = r["qry_probs"].numpy()  # [N, 16, 3]
    tgts = [y for ep in eps for y in ep["qry_tgts"]]
    sc = score_e2op_queries(probs.reshape(-1, 3).tolist(), [False] * len(tgts), tgts, [True] * len(tgts))
    out: Dict[str, Any] = {
        "overall": {
            "n_queries": sc["n_queries"],
            "acc": sc["forced_choice_acc"],
            "cll": sc["clipped_logloss"],
            "brier": sc["brier"],
        },
        "probs": probs,
    }
    if collect_telem and "telemetry" in r:
        out["telemetry"] = r["telemetry"]
    return out


def eval_l4_paired_follow(
    arch: str,
    mod: nn.Module,
    l4_ev: List[Dict[str, Any]],
) -> Dict[str, Any]:
    """
    Explicit paired L4 evaluation where inputs X_supp, X_qry are IDENTICAL across odd/even pairs,
    and authoritative labels flip (r81 vs r83), 100% of queries disagree!
    Reports experienced-rule follow rate, alternate-rule follow rate, neither rate,
    prob TV displacement, and hard flip rate!
    """
    ev_a = [ep for ep in l4_ev if ep["op_arm"] == "A_r81"]
    ev_b = [ep for ep in l4_ev if ep["op_arm"] == "B_r83"]
    assert len(ev_a) == len(ev_b) == 36
    ra = eval_world(arch, mod, ev_a)["probs"]  # [36, 16, 3]
    rb = eval_world(arch, mod, ev_b)["probs"]

    pa_hard = np.argmax(ra, axis=-1)
    pb_hard = np.argmax(rb, axis=-1)
    ya = np.array([ep["qry_tgts"] for ep in ev_a])
    yb = np.array([ep["qry_tgts"] for ep in ev_b])

    # Pair A (exp=A, alt=B) and Pair B (exp=B, alt=A) pooled over 72 * 16 = 1,152 disagreeing queries
    f_exp = np.concatenate([(pa_hard == ya).reshape(-1), (pb_hard == yb).reshape(-1)])
    f_alt = np.concatenate([(pa_hard == yb).reshape(-1), (pb_hard == ya).reshape(-1)])
    f_nei = (~f_exp) & (~f_alt)

    tv_swap = 0.5 * np.sum(np.abs(ra - rb), axis=-1)
    flip_rate = float(np.mean(pa_hard != pb_hard))
    both_pair_correct = float(np.mean((pa_hard == ya) & (pb_hard == yb)))

    return {
        "n_pairs": len(ev_a),
        "n_disagree_queries": int(f_exp.size),
        "follows_experienced_acc": round(float(np.mean(f_exp)), 5),
        "follows_alternate_rate": round(float(np.mean(f_alt)), 5),
        "follows_neither_rate": round(float(np.mean(f_nei)), 5),
        "both_pair_arms_correct_rate": round(both_pair_correct, 5),
        "prob_mean_tv_under_label_swap": round(float(np.mean(tv_swap)), 6),
        "hard_prediction_flip_rate": round(flip_rate, 5),
        "pair_A_r81_acc": round(float(np.mean(pa_hard == ya)), 5),
        "pair_B_r83_acc": round(float(np.mean(pb_hard == yb)), 5),
    }


def run_microfit(
    world_name: str,
    arch: str,
    seed: int,
    trn_eps: List[Dict[str, Any]],
    ev_eps: List[Dict[str, Any]],
    n_epochs: int = 30,
) -> Tuple[Dict[str, Any], Dict[str, Any]]:
    """Run bounded 120-update (30 epochs x 4 batches of 36) microfit cleanly."""
    t0, c0 = time.perf_counter(), process_cpu_seconds()
    mod = instantiate_fresh_e2op_model(arch, seed)
    opt = torch.optim.AdamW(mod.parameters(), lr=3e-3, weight_decay=1e-4)

    ckpt_best = CKPT_DIR / f"{world_name}_{arch}_s{seed}_best.pt"
    ckpt_last = CKPT_DIR / f"{world_name}_{arch}_s{seed}_last120.pt"
    best_cll = float("inf")
    best_ep = -1
    traj = []

    for ep_i in range(1, n_epochs + 1):
        rng = np.random.default_rng(seed * 1000 + ep_i)
        perm = rng.permutation(len(trn_eps))
        shuf = [trn_eps[int(i)] for i in perm]
        batches = [pack_e2op_batch(shuf[st : st + 36]) for st in range(0, len(shuf), 36)]

        mod.train()
        tr_l, tr_a = [], []
        for step_b in batches:
            opt.zero_grad()
            res = forward_e2op_batch(arch, mod, step_b)
            loss = res["loss"]
            assert torch.isfinite(loss)
            loss.backward()
            gn = float(torch.nn.utils.clip_grad_norm_(mod.parameters(), 2.0).item())
            assert math.isfinite(gn)
            opt.step()
            with torch.no_grad():
                tr_l.append(float(loss.item()))
                pr = torch.argmax(res["qry_logits"], dim=-1)
                tr_a.append(float((pr == step_b["Y_qry"]).float().mean().item()))

        ev = eval_world(arch, mod, ev_eps)["overall"]
        sel = False
        if ev["cll"] < best_cll:
            best_cll = ev["cll"]
            best_ep = ep_i
            torch.save(mod.state_dict(), ckpt_best)
            sel = True

        if ep_i in (1, 5, 10, 15, 20, 25, 30) or sel:
            traj.append({
                "epoch": ep_i,
                "updates_cum": ep_i * 4,
                "trn_loss": round(float(np.mean(tr_l)), 5),
                "trn_acc": round(float(np.mean(tr_a)), 5),
                "ev_cll": ev["cll"],
                "ev_acc": ev["acc"],
                "is_best": sel,
            })

    torch.save(mod.state_dict(), ckpt_last)
    fit_cpu = round(process_cpu_seconds() - c0, 3)
    fit_wall = round(time.perf_counter() - t0, 3)

    # Full Gate 06 & 08 Evaluation on BEST checkpoint (+ last120 native summary)
    diag_out = {}
    for w_label, cpath in (("best", ckpt_best), ("last120", ckpt_last)):
        m_ev = instantiate_fresh_e2op_model(arch, seed)
        m_ev.load_state_dict(torch.load(cpath, map_location="cpu", weights_only=True))
        m_ev.eval()
        for p in m_ev.parameters():
            p.requires_grad_(False)

        is_p1 = (arch == "P1_PlasticCTM_FastP_T4_W64")
        a0 = eval_world(arch, m_ev, ev_eps, collect_telem=(is_p1 and w_label == "best"))
        a0_ind = eval_world(arch, m_ev, ev_eps, indep_fork=True)["overall"]
        a1 = eval_world(arch, m_ev, ev_eps, no_support=True)["overall"]
        a2 = eval_world(arch, m_ev, ev_eps, withhold=True)["overall"]

        cib = eval_world(arch, m_ev, ev_eps, post_zero=True) if is_p1 else None
        cic = eval_world(arch, m_ev, ev_eps, zero_all=True) if is_p1 else None
        q_tv_p = None
        if is_p1 and cib is not None:
            q_tv_p = round(float(0.5 * np.mean(np.sum(np.abs(a0["probs"] - cib["probs"]), axis=-1))), 6)

        l4_swap = eval_l4_paired_follow(arch, m_ev, ev_eps) if world_name == "L4" else None

        diag_out[w_label] = {
            "A0_native_seq": a0["overall"],
            "A0_native_indep_fork": a0_ind,
            "A1_no_support": a1,
            "A2_withheld_labels": a2,
            "CI_B_post_zeroP": cib["overall"] if cib else None,
            "CI_C_zeroP_throughout": cic["overall"] if cic else None,
            "CI_A_vs_CI_B_mean_tv": q_tv_p,
            "L4_paired_swap": l4_swap,
            "P_geometry_k8": a0.get("telemetry"),
        }

    fit_meta = {
        "world": world_name,
        "arch": arch,
        "seed": seed,
        "optimizer_updates": n_epochs * 4,
        "best_epoch": best_ep,
        "best_update": best_ep * 4,
        "best_ev_cll": best_cll,
        "ckpt_best_sha256": _sha256_file(ckpt_best),
        "ckpt_last_sha256": _sha256_file(ckpt_last),
        "fit_cpu_s": fit_cpu,
        "fit_wall_s": fit_wall,
        "trajectory_milestones": traj,
        "evals": diag_out,
    }
    print(
        f"  [{world_name} {arch} s{seed}] best@{best_ep*4}upd: "
        f"A0={diag_out['best']['A0_native_acc'] if 'A0_native_acc' in diag_out['best'] else diag_out['best']['A0_native_seq']['acc']:.4f}/"
        f"{diag_out['best']['A0_native_seq']['cll']:.4f} A2={diag_out['best']['A2_withheld_labels']['acc']:.4f} "
        + (f"CIB={diag_out['best']['CI_B_post_zeroP']['acc']:.4f}/{diag_out['best']['CI_B_post_zeroP']['cll']:.4f} " if arch.startswith("P1") else "")
        + f"last={diag_out['last120']['A0_native_seq']['acc']:.4f} cpu={fit_cpu}s"
    )
    return fit_meta, {"cpu_s": fit_cpu, "wall_s": fit_wall}


def main() -> None:
    t0_all, c0_all = time.perf_counter(), process_cpu_seconds()
    prio = configure_cpu_process(threads=2)
    base_rss = sample_process_tree_rss_mib()["total_rss_mib"]

    g04_receipt = json.loads((LOC_CACHE_DIR / "gate00_04_loc_receipt.json").read_text(encoding="utf-8"))
    with open(LOC_CACHE_DIR / "l3_l4_bundle.pkl", "rb") as fh:
        l34 = pickle.load(fh)

    g04_cpu = float(g04_receipt["phase_cpu_s"])
    dev_failed_est = 4.0  # Conservative billing for 2 fast script startup bugs (~1.5s + ~1.5s) in Gate 00-04 dev
    cum_cpu = dev_failed_est + g04_cpu

    ledger_rows = [
        {"phase": "Dev_Failed_Gate01_ArgOrder_And_RetainGrad_Checks", "cpu_s": 4.0, "wall_s": 4.0, "status": "FAILED_BILLED_EST", "cum_cpu_s": 4.0},
        {"phase": "Gate00_04_Clean_Audit_Anatomy_Witness_Probes_Bench", "cpu_s": g04_cpu, "wall_s": float(g04_receipt["phase_wall_s"]), "status": "PASS", "inc_rss_mib": g04_receipt["inc_rss_mib"], "avail_ram_mib": g04_receipt["host_avail_ram_mib"], "cum_cpu_s": round(cum_cpu, 3)},
    ]

    l3_results, l4_results = {}, {}
    for world_name, trn_eps, ev_eps, dst in (
        ("L3", l34["l3_trn"], l34["l3_ev"], l3_results),
        ("L4", l34["l4_trn"], l34["l4_ev"], l4_results),
    ):
        print(f"[Gate 05-06] Running {world_name} 4-arm microfits (<=120 updates each)...")
        for seed in SEEDS:
            for arch in ARCHES:
                assert host_ram_status()["avail_mib"] >= MIN_AVAIL_RAM_MIB
                assert (cum_cpu + (process_cpu_seconds() - c0_all)) < TOTAL_CPU_CAP_S
                f_res, cost = run_microfit(world_name, arch, seed, trn_eps, ev_eps, n_epochs=30)
                k = f"{arch}_s{seed}"
                dst[k] = f_res
                ledger_rows.append({
                    "phase": f"Gate05_06_Microfit_{world_name}_{k}_120upd",
                    "cpu_s": cost["cpu_s"],
                    "wall_s": cost["wall_s"],
                    "avail_ram_mib": host_ram_status()["avail_mib"],
                    "status": "PASS",
                    "cum_cpu_s": round(cum_cpu + (process_cpu_seconds() - c0_all), 3),
                })

    # Gate 07 Prospective Screens Evaluation (check best AND last120 explicitly)
    screens = {"L3_screen": {}, "L4_screen": {}}
    for seed in SEEDS:
        for arch in ARCHES:
            k = f"{arch}_s{seed}"
            b3 = l3_results[k]["evals"]["best"]["A0_native_seq"]
            l3 = l3_results[k]["evals"]["last120"]["A0_native_seq"]
            screens["L3_screen"][k] = {
                "best_acc": b3["acc"],
                "best_cll": b3["cll"],
                "last120_acc": l3["acc"],
                "passes_ge_090": bool(b3["acc"] >= 0.90),
            }

            b4 = l4_results[k]["evals"]["best"]
            a0_4, a2_4, sw_4 = b4["A0_native_seq"], b4["A2_withheld_labels"], b4["L4_paired_swap"]
            gain_vs_a2 = round(sw_4["follows_experienced_acc"] - a2_4["acc"], 5)
            nll_improved = bool(a0_4["cll"] < a2_4["cll"] - 1e-4)
            screens["L4_screen"][k] = {
                "experienced_acc": sw_4["follows_experienced_acc"],
                "a2_withheld_acc": a2_4["acc"],
                "gain_over_withheld_acc": gain_vs_a2,
                "native_cll": a0_4["cll"],
                "withheld_cll": a2_4["cll"],
                "nll_improved_over_withheld": nll_improved,
                "prob_tv_under_swap": sw_4["prob_mean_tv_under_label_swap"],
                "follows_alternate_rate": sw_4["follows_alternate_rate"],
                "passes_l4_screen": bool(sw_4["follows_experienced_acc"] >= 0.75 and gain_vs_a2 >= 0.15 and nll_improved),
                "CI_A_vs_CI_B_acc_diff": (round(a0_4["acc"] - b4["CI_B_post_zeroP"]["acc"], 5) if b4["CI_B_post_zeroP"] else None),
                "CI_A_vs_CI_B_cll_diff": (round(a0_4["cll"] - b4["CI_B_post_zeroP"]["cll"], 5) if b4["CI_B_post_zeroP"] else None),
            }

    # Evaluate Outcomes A..F cleanly!
    l3_p0_ok = all(screens["L3_screen"][f"P0_MatchedFixedP_W64_s{s}"]["passes_ge_090"] for s in SEEDS)
    l3_p1_ok = all(screens["L3_screen"][f"P1_PlasticCTM_FastP_T4_W64_s{s}"]["passes_ge_090"] for s in SEEDS)
    l4_p0_ok = all(screens["L4_screen"][f"P0_MatchedFixedP_W64_s{s}"]["passes_l4_screen"] for s in SEEDS)
    l4_p1_ok = all(screens["L4_screen"][f"P1_PlasticCTM_FastP_T4_W64_s{s}"]["passes_l4_screen"] for s in SEEDS)

    outcomes_triggered = []
    if not (l3_p0_ok and l3_p1_ok):
        outcomes_triggered.append("Outcome_B_Fixed_Operation_Failure")
    if (l3_p0_ok and not l4_p0_ok) or (l3_p1_ok and not l4_p1_ok):
        outcomes_triggered.append("Outcome_C_Fixed_Succeeds_Experience_Conditioned_Fails")
    if (l3_p0_ok and l4_p0_ok) or (l3_p1_ok and l4_p1_ok):
        outcomes_triggered.append("Outcome_D_Both_Positive_Controls_Succeed")
    if (l3_p0_ok and not l3_p1_ok) or (l4_p0_ok and not l4_p1_ok):
        outcomes_triggered.append("Outcome_F_P0_Succeeds_P1_Fails")

    # Compare geometry across predecessor failed DEV_TUNE (k=8) vs L3 vs L4
    pilot_res = json.loads((EXP_PILOT_DIR / "PILOT-MATCHED-RESULTS.json").read_text(encoding="utf-8"))
    geom_comp = {}
    for seed in SEEDS:
        kp = f"P1_PlasticCTM_FastP_T4_W64_s{seed}"
        geom_comp[kp] = {
            "predecessor_tune_k8": pilot_res["tune_diagnostics"][kp]["geometry_anatomy_by_k"]["8"],
            "L3_k8": l3_results[kp]["evals"]["best"]["P_geometry_k8"],
            "L4_k8": l4_results[kp]["evals"]["best"]["P_geometry_k8"],
        }

    step_cpu = round(process_cpu_seconds() - c0_all, 3)
    tot_cpu = round(cum_cpu + step_cpu, 3)
    inc_rss = round(sample_process_tree_rss_mib()["total_rss_mib"] - base_rss, 2)
    ram_end = host_ram_status()["avail_mib"]
    assert tot_cpu <= TOTAL_CPU_CAP_S

    ledger_rows.append({
        "phase": "EXPEDITION_0B2BIL_TOTAL_INCL_DEV_FAILURES",
        "priority": prio,
        "total_cumulative_cpu_s": tot_cpu,
        "measured_cpu_s": round(tot_cpu - dev_failed_est, 3),
        "estimated_dev_failure_cpu_s": dev_failed_est,
        "allocation_cap_cpu_s": TOTAL_CPU_CAP_S,
        "remaining_unused_cpu_s": round(TOTAL_CPU_CAP_S - tot_cpu, 3),
        "max_inc_rss_mib": max(inc_rss, float(g04_receipt["inc_rss_mib"])),
        "end_avail_ram_mib": ram_end,
    })

    (EXP_LOC_DIR / "LOCALIZATION-RESOURCE-LEDGER.jsonl").write_text(
        "\n".join(json.dumps(r) for r in ledger_rows) + "\n", encoding="utf-8"
    )
    (EXP_LOC_DIR / "SINGLE-OPERATION-MICROFIT-RESULTS.json").write_text(
        json.dumps({"world": "L3_single_rule_81", "l3_spec": g04_receipt["gate04"]["L3_spec"], "screens": screens["L3_screen"], "fits": l3_results}, indent=2),
        encoding="utf-8",
    )
    (EXP_LOC_DIR / "TWO-OPERATION-ACQUISITION-RESULTS.json").write_text(
        json.dumps({"world": "L4_two_op_81_vs_83", "l4_spec": g04_receipt["gate04"]["L4_spec"], "screens": screens["L4_screen"], "fits": l4_results}, indent=2),
        encoding="utf-8",
    )
    (LOC_CACHE_DIR / "gates05_08_summary.json").write_text(
        json.dumps({"screens": screens, "outcomes_triggered": outcomes_triggered, "geometry_comparison": geom_comp, "tot_cpu_s": tot_cpu}, indent=2),
        encoding="utf-8",
    )
    print(f"[Gate 05-08 COMPLETE] outcomes={outcomes_triggered} tot_cpu={tot_cpu}s/{TOTAL_CPU_CAP_S}s")


if __name__ == "__main__":
    main()
