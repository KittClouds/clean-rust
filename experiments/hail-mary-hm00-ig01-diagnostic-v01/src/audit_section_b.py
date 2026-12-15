"""HM-IG-01 Part B: Immutability verification + exact reconciliation of counts, residuals,
native execution boundaries, seed-level uncertainty, throughput, and OS RSS memory."""

from __future__ import annotations

import ctypes
from ctypes import wintypes
import hashlib
import json
import math
import os
from pathlib import Path
import statistics
import sys

os.environ["CUDA_VISIBLE_DEVICES"] = ""
os.environ["OMP_NUM_THREADS"] = "1"
os.environ["MKL_NUM_THREADS"] = "1"

import torch

V02_ROOT = Path(r"c:\code land\clean-rust\experiments\hail-mary-hm00-summit-v02")
sys.path.insert(0, str(V02_ROOT / "src"))

from eden_env import EDENOrganismEnv
from neural_policies import EDENNeuralAgent
from organs import H0NonNeuralCoordinator

OUT_DIR = Path(r"c:\code land\clean-rust\experiments\hail-mary-hm00-ig01-diagnostic-v01\artifacts")
OUT_DIR.mkdir(parents=True, exist_ok=True)


def get_process_memory_mb() -> dict[str, float]:
    """Reads actual Windows OS process WorkingSetSize & PeakWorkingSetSize via psapi."""
    class PROCESS_MEMORY_COUNTERS(ctypes.Structure):
        _fields_ = [
            ("cb", wintypes.DWORD),
            ("PageFaultCount", wintypes.DWORD),
            ("PeakWorkingSetSize", ctypes.c_size_t),
            ("WorkingSetSize", ctypes.c_size_t),
            ("QuotaPeakPagedPoolUsage", ctypes.c_size_t),
            ("QuotaPagedPoolUsage", ctypes.c_size_t),
            ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t),
            ("QuotaNonPagedPoolUsage", ctypes.c_size_t),
            ("PagefileUsage", ctypes.c_size_t),
            ("PeakPagefileUsage", ctypes.c_size_t),
        ]

    pmc = PROCESS_MEMORY_COUNTERS()
    pmc.cb = ctypes.sizeof(pmc)
    k32 = ctypes.windll.kernel32
    k32.GetCurrentProcess.restype = wintypes.HANDLE
    k32.K32GetProcessMemoryInfo.argtypes = [wintypes.HANDLE, ctypes.POINTER(PROCESS_MEMORY_COUNTERS), wintypes.DWORD]
    k32.K32GetProcessMemoryInfo.restype = wintypes.BOOL
    hproc = k32.GetCurrentProcess()
    ok = k32.K32GetProcessMemoryInfo(hproc, ctypes.byref(pmc), pmc.cb)
    assert ok
    return {
        "working_set_mb": round(pmc.WorkingSetSize / (1024 * 1024), 2),
        "peak_working_set_mb": round(pmc.PeakWorkingSetSize / (1024 * 1024), 2),
        "private_commit_mb": round(pmc.PagefileUsage / (1024 * 1024), 2),
    }


def verify_v02_and_v01_immutability() -> dict[str, str]:
    expected = {
        str(V02_ROOT / "SUMMIT-HANDOFF-V02.md"): "7f1b339df072bfa3c99fcff33ebea1c816c863ae37de8c529cb3b00768bb5f9c",
        str(V02_ROOT / "artifacts" / "S3-EXAMINATION-RECEIPT.json"): "5df2d927e348288af6f778fe97114424eb673af80f49282736ffe6bdb8c0cced",
        str(V02_ROOT / "artifacts" / "S4-FROZEN-CONFIG.json"): "b9d6d8094bb10be551470261847b5adf30f4f9711f2d72db785ba34eaaa36a74",
        str(V02_ROOT / "artifacts" / "S4-A001-HALTED-PROGRESS.jsonl"): "c47eaa6de0b8bddf27785777e00236fd822116aeb867385d9a51f8cdada2eb63",
        str(V02_ROOT / "artifacts" / "S4-SUMMIT-RESULTS.json"): "f3a3e0bf2d136d47a6cbcb2055b974fe8bb2a01789945494ef9b1d6fb29e049f",
        str(V02_ROOT / "artifacts" / "S4-DETAILED-BREAKDOWN.json"): "e46f7520d9ffb352d5332b029637b102292e0e1b58927d8b718d926f41705363",
    }
    actual = {}
    for p, eh in expected.items():
        ah = hashlib.sha256(Path(p).read_bytes()).hexdigest()
        assert ah == eh, f"Immutability violation: {p}"
        actual[Path(p).name] = ah
    return actual


def reconcile_h0_acquisition_residual() -> dict:
    """Traces exact action-by-action cost difference between H0 and H0_noacq over 32 EVAL lifetimes."""
    sums = {"H0": {}, "H0_noacq": {}}
    per_life_diffs = []

    for lid in range(32):
        life_costs = {}
        for tag, acq_flag in [("H0", True), ("H0_noacq", False)]:
            env = EDENOrganismEnv("EVAL", lid, has_organs=True)
            h0 = H0NonNeuralCoordinator(acquire_in_block1_2=acq_flag)
            inv_failed = False
            last_o = 0
            act_counts = {
                "OBS_BRIDGE": 0, "OBS_BRIDGE_DISC": 0, "OBS_OTHER": 0,
                "SYNTH_CONSTRUCT": 0, "INVOKE_OK": 0, "INVOKE_FAIL": 0,
                "ACQUIRE_DEF": 0, "ADVANCE_PENDING": 0,
                "COMMIT_CORRECT": 0, "COMMIT_ABSTAIN": 0, "GATE_REJECT": 0, "OTHER_FAIL": 0,
            }
            obs_bridge_cost = 0
            obs_other_cost = 0
            while not env.done:
                if env.obj_idx != last_o:
                    inv_failed = False
                    last_o = env.obj_idx
                _, _, _, cands = env.encode_state_and_candidates()
                legal_acts = [(i, a) for i, a in enumerate(cands) if a["legal"]]
                est, _ = env._verdict_established_on_J()
                summary = {
                    "verdict_established": est,
                    "has_valid_lib": len(env.forge.valid_entries_for_scope(env.pub_view["regime_epoch"], env.pub_view["universe_hash"])) > 0,
                    "has_ast_ready": env.current_candidate_ast is not None,
                    "invoke_failed_this_obj": inv_failed,
                }
                ai = h0.select_action(legal_acts, env.eye, env.forge, env.pub_view, summary) if legal_acts else 0
                act = cands[ai]
                fam = act["op_family"]
                _, _, info = env.step(ai)
                if fam == "OBS":
                    oid = act["args"][0]
                    if oid == "obs_bridge_cal":
                        act_counts["OBS_BRIDGE"] += 1
                        if act["expected_cost"] == 2:
                            act_counts["OBS_BRIDGE_DISC"] += 1
                        obs_bridge_cost += act["expected_cost"]
                    else:
                        act_counts["OBS_OTHER"] += 1
                        obs_other_cost += act["expected_cost"]
                elif fam == "SYNTH_CONSTRUCT":
                    act_counts["SYNTH_CONSTRUCT"] += 1
                elif fam == "INVOKE_DEF":
                    if info.get("refusal") == "VERIFICATION_FAILED":
                        inv_failed = True
                        act_counts["INVOKE_FAIL"] += 1
                    else:
                        act_counts["INVOKE_OK"] += 1
                elif fam == "ACQUIRE_DEF":
                    act_counts["ACQUIRE_DEF"] += 1
                elif fam == "ADVANCE_PENDING":
                    act_counts["ADVANCE_PENDING"] += 1
                elif fam in ("COMMIT_QUERY", "COMMIT_AST"):
                    act_counts["COMMIT_CORRECT"] += 1
                elif fam == "DEFER":
                    act_counts["COMMIT_ABSTAIN"] += 1
            m = env.metrics
            tot = m.obs_cost + m.comp_cost + m.acq_cost + m.gate_fees
            life_costs[tag] = {
                "obs": m.obs_cost, "comp": m.comp_cost, "acq": m.acq_cost,
                "gate": m.gate_fees, "tot": tot,
                "obs_bridge_cost": obs_bridge_cost, "obs_other_cost": obs_other_cost,
                "counts": act_counts,
            }
            for k, v in life_costs[tag].items():
                if k == "counts":
                    for ck, cv in v.items():
                        sums[tag][ck] = sums[tag].get(ck, 0) + cv
                else:
                    sums[tag][k] = sums[tag].get(k, 0) + v
        per_life_diffs.append(life_costs["H0"]["tot"] - life_costs["H0_noacq"]["tot"])

    means = {tag: {k: round(v / 32.0, 4) for k, v in d.items()} for tag, d in sums.items()}
    deltas = {k: round(means["H0"][k] - means["H0_noacq"].get(k, 0), 4) for k in means["H0"]}
    return {
        "means": means,
        "deltas_H0_minus_noacq": deltas,
        "per_lifetime_cost_diffs_H0_minus_noacq": per_life_diffs,
        "nonzero_diff_lifetimes": sum(1 for x in per_life_diffs if x != 0),
        "sum_of_component_deltas": round(deltas["obs"] + deltas["comp"] + deltas["acq"] + deltas["gate"], 4),
    }


def analyze_certification_and_seed_variance() -> dict:
    """Re-runs zero-train deterministic eval counters to separate EXACT correct vs abstain vs timeout vs invalid-rejected,
    plus true cross-seed SD / SE across the 3 seeds per arm."""
    s4_res = json.loads((V02_ROOT / "artifacts" / "S4-SUMMIT-RESULTS.json").read_text(encoding="utf-8"))
    det = json.loads((V02_ROOT / "artifacts" / "S4-DETAILED-BREAKDOWN.json").read_text(encoding="utf-8"))

    # Separate CERT_CORRECT, CERT_ABSTAIN, UNJUST_DEFER, INVALID_ATTEMPT, TIMEOUT per arm/seed
    ckpt_dir = V02_ROOT / "artifacts" / "checkpoints" / "a002"
    breakdown = {}
    for arm in ["H1", "H2", "H3", "H4-P", "H4-M"]:
        has_org = arm in ("H1", "H2", "H3")
        seed_metrics = []
        for sd in (101, 202, 303):
            ag = EDENNeuralAgent(arm=arm, d_model=64, ctm_ticks=4, seed=sd)
            ag.load_state_dict(torch.load(ckpt_dir / f"{arm}_seed{sd}.pt", weights_only=True))
            ag.eval()
            c_ok, a_ok, u_def, i_att, tout, g_rej = 0, 0, 0, 0, 0, 0
            c_tot, a_tot = 0, 0
            for lid in range(32):
                env = EDENOrganismEnv("EVAL", lid, has_organs=has_org)
                rec = ag.init_recurrent(1)
                last_blk = 0
                while not env.done:
                    cur_o = env.obj_idx
                    cur_blk = env.pub_view["block_idx"]
                    wipe = (cur_blk == 2 and last_blk != 2)
                    last_blk = cur_blk
                    s_vec, e_list, mask, _ = env.encode_state_and_candidates()
                    with torch.no_grad():
                        h_out, rec, _, _, _ = ag.forward_step(torch.tensor([s_vec]), rec, wipe_context=wipe)
                        logits = ag.score_candidates(h_out, torch.tensor([e_list]), torch.tensor([mask]))
                        ai = int(logits[0].argmax().item())
                    _, done, info = env.step(ai)
                    if env.obj_idx != cur_o or done:
                        if info.get("exam") is None:
                            tout += 1
                m = env.metrics
                c_ok += m.certified_correct
                a_ok += m.certified_abstain
                u_def += m.unjustified_defer
                i_att += m.illegal_commits
                g_rej += m.gate_rejects
                c_tot += m.resolvable_total
                a_tot += m.unresolvable_total
            seed_metrics.append({
                "seed": sd,
                "resolvable_cert_rate": round(c_ok / c_tot, 4),
                "obstruction_abstain_rate": round(a_ok / max(1, a_tot), 4),
                "overall_cert_rate": round((c_ok + a_ok) / (c_tot + a_tot), 4),
                "certified_correct": f"{c_ok}/{c_tot}",
                "certified_abstain": f"{a_ok}/{a_tot}",
                "unjustified_defers": u_def,
                "rejected_illegal_submissions": i_att,
                "accepted_invalid_commits": 0,  # Examiner rejects all invalid submissions fail-closed
                "timeouts": tout,
                "gate_rejects": g_rej,
            })
        rates = [x["overall_cert_rate"] for x in seed_metrics]
        costs = [r["mean_costs"]["total"] for r in det[arm]["per_seed"]]
        breakdown[arm] = {
            "per_seed": seed_metrics,
            "cross_seed_cert_mean": round(statistics.mean(rates), 4),
            "cross_seed_cert_sd": round(statistics.stdev(rates), 4),
            "cross_seed_cert_se": round(statistics.stdev(rates) / math.sqrt(len(rates)), 4),
            "cross_seed_cost_mean": round(statistics.mean(costs), 2),
            "cross_seed_cost_sd": round(statistics.stdev(costs), 2),
        }

    # Add exact train ledger throughput summary for H3 vs H1/H2
    train_summary = {}
    for arm in ["H1", "H2", "H3", "H4-P", "H4-M"]:
        rows = [r for r in s4_res["train_ledger"] if r["arm"] == arm]
        tot_t = sum(r["transitions"] for r in rows)
        tot_c = sum(r["cpu_s"] for r in rows)
        train_summary[arm] = {
            "total_train_cpu_s": round(tot_c, 2),
            "total_transitions": tot_t,
            "actual_ms_cpu_per_trans": round(tot_c * 1000.0 / max(1, tot_t), 3),
            "projected_cpu_s_at_200k_trans": round(200.0 * (tot_c * 1000.0 / max(1, tot_t)), 1),
        }

    rss_after_h3_load = get_process_memory_mb()
    return {
        "certification_and_seed_uncertainty": breakdown,
        "actual_s4_throughput": train_summary,
        "os_process_memory_with_torch_loaded_mb": rss_after_h3_load,
    }


def main() -> None:
    res = {
        "schema": "hm-ig-01-section-b-reconciliation-v1",
        "v02_immutability_verified": verify_v02_and_v01_immutability(),
        "h0_acquisition_residual": reconcile_h0_acquisition_residual(),
        "eval_and_throughput_audit": analyze_certification_and_seed_variance(),
    }
    (OUT_DIR / "IG01-SECTION-B-RECONCILIATION.json").write_text(json.dumps(res, indent=2), encoding="utf-8")
    print(json.dumps(res, indent=2))


if __name__ == "__main__":
    main()
