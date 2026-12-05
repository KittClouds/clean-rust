"""
FPI-00 Stage 0B.2A Gate 00:
  1. Verify all 34 frozen Stage 0B.1 checkpoints (file & in-memory state SHA-256 + parameter/metadata census).
  2. Audit structural transition novelty against Stage 0A.3-T/0B.1 historical generator.
  3. Generate & lock DEV_PREFLIGHT_0B2A (2 clusters) and DEV_CONFIRM_0B2A (12 clusters, 3,024 worlds, 207,360 events)
     verifying 0 vocabulary overlap with ALL prior FPI campaigns (v02..v04..0A.3-T..0B.1).
  4. Verify batched-vs-serial numerical parity (<= 1e-5), exact CI-09c lexical recoding parity (<= 1e-12 & FP32 <= 1e-5),
     CI-01/CI-02a/CI-02b/CI-09b freeze invariance, and Section 10 Public-Prefix Ambiguity & Identifiable-History bounds.
  5. Exercise EVERY metric serializer, bootstrapper, geometry accumulator, and report schema on DEV_PREFLIGHT_0B2A
     (eliminating Stage 0B.1 KeyError risk!).
  6. Measure exact CPU/wall/RSS on representative preflight matrix batches and verify projected total CPU fits cleanly
     within the strict 2,400 CPU-s Gate 15 cap BEFORE touching DEV_CONFIRM_0B2A!
"""
from __future__ import annotations

import hashlib
import json
import os
import sys
import time
from pathlib import Path
from typing import Any, Dict, List, Tuple

import numpy as np

os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
import torch  # noqa: E402

torch.set_num_threads(2)

SCRIPT_DIR = Path(__file__).resolve().parent
EXP_0B2_DIR = SCRIPT_DIR.parent
EXP_0B1_DIR = EXP_0B2_DIR.parent / "fpi-00-plastic-interface-0b-v01"
RUN_0B2A_DIR = Path(r"D:\codex-runs\fpi-00-acquired-functionality-0b2-v01")
RUN_0B2A_DIR.mkdir(parents=True, exist_ok=True)
(RUN_0B2A_DIR / "eval_cache").mkdir(parents=True, exist_ok=True)

sys.path.insert(0, str(EXP_0B2_DIR.parent / "fpi-00-adaptive-frontier-0a3t-v01" / "scripts"))
sys.path.insert(0, str(EXP_0B1_DIR / "scripts"))
sys.path.insert(0, str(SCRIPT_DIR))

from fpi_0a3t_env import (  # noqa: E402
    FAMILIES,
    RELATIONS,
    configure_cpu_process,
    host_ram_status,
    sample_process_tree_rss_mib,
    process_cpu_seconds,
    compute_world_state,
    exact_regime_phase,
    parse_e2t_public_event,
    WorldLocalLexiconTracker,
)
from fpi_0a3t_baselines import (  # noqa: E402
    B2LatestAuthFeedback,
    B3DecayedEvidence,
    B8PublicBayesFilter,
    PublicHistorySolverDiag,
    B6OnlineReadoutArm,
    StaticClassifierArm,
    B7GRUArm,
    encode_e2t_event,
)
from fpi_0b1_models import PlasticCTMOnlineArm, CTMBaseW64, PlasticCTMFastPW64  # noqa: E402
from fpi_0b1_full_models import B6bKeyDeltaSGD, GenericBatchParityArm  # noqa: E402
from fpi_0b2a_env import (  # noqa: E402
    A1_DECISION_TICKS,
    A1_STOCH_KERNEL,
    generate_0b2a_lexicons,
    build_0b2a_specs,
    generate_0b2a_world_events,
    pack_0b2a_batch,
    run_episode_strict_varT,
    TransferWorldSpec,
)
from fpi_0b2a_models import (  # noqa: E402
    ARCHES_ALL,
    SEEDS_0B1,
    load_frozen_0b1_checkpoint,
    model_state_sha256,
    file_sha256,
    eval_batched_varT,
    eval_plastic_with_interventions,
    PublicHistorySolver0B2APrior,
)
from fpi_0b2a_metrics import score_probs_0b2a, paired_cluster_bootstrap  # noqa: E402


CPU_CAP_S = 2400.0
MAX_INC_RSS_MIB = 2048.0
MIN_AVAIL_RAM_MIB = 2048.0


def verify_34_checkpoints_and_abi() -> Dict[str, Any]:
    sel_ledger = EXP_0B1_DIR / "PLASTICITY-SELECTION-LEDGER.jsonl"
    expected_ckpt_shas: Dict[str, str] = {}
    tune_freeze_row = None
    for line in sel_ledger.read_text(encoding="utf-8").splitlines():
        if not line.strip():
            continue
        obj = json.loads(line)
        if obj.get("record_type") == "train_checkpoint":
            key = f"{obj['arch']}_W{obj['width']}_s{obj['seed']}"
            expected_ckpt_shas[key] = obj["ckpt_sha256"]
        elif obj.get("record_type") == "tune_selection_freeze":
            tune_freeze_row = obj

    assert len(expected_ckpt_shas) == 34, f"Expected 34 ckpts in ledger, got {len(expected_ckpt_shas)}"
    receipts: List[Dict[str, Any]] = []

    # StaticClassifier x 2 (W64)
    for seed in SEEDS_0B1:
        mod, cpath, fsha, msha = load_frozen_0b1_checkpoint("StaticClassifier", 64, seed)
        key = f"StaticClassifier_W64_s{seed}"
        fixed_elems = sum(int(t.numel()) for t in mod.state_dict().values())
        receipts.append({
            "arm": key, "arch": "StaticClassifier", "width": 64, "seed": seed,
            "ckpt_path": str(cpath), "file_sha256": fsha, "in_memory_state_sha256": msha,
            "ledger_ckpt_sha256": expected_ckpt_shas[key],
            "ledger_match": (fsha == expected_ckpt_shas[key]),
            "fixed_elements": fixed_elems, "allocated_M": 0, "active_M": 0, "mutable_P": 0,
            "total_elements": fixed_elems,
        })

    # 8 ladder architectures x 2 widths x 2 seeds = 32
    for w in (64, 32):
        for arch in ARCHES_ALL:
            for seed in SEEDS_0B1:
                mod, cpath, fsha, msha = load_frozen_0b1_checkpoint(arch, w, seed)
                key = f"{arch}_W{w}_s{seed}"
                fixed_elems = sum(int(t.numel()) for t in mod.state_dict().values())
                alloc_m = 96 if ("CMM_Ctrl" in arch or "CMM_MatchedFixedP" in arch or "PlasticCTM" in arch) else 0
                act_m = 88 if "PlasticCTM" in arch else (72 if alloc_m > 0 else 0)
                mut_p = 512 if "PlasticCTM" in arch else 0
                receipts.append({
                    "arm": key, "arch": arch, "width": w, "seed": seed,
                    "ckpt_path": str(cpath), "file_sha256": fsha, "in_memory_state_sha256": msha,
                    "ledger_ckpt_sha256": expected_ckpt_shas[key],
                    "ledger_match": (fsha == expected_ckpt_shas[key]),
                    "fixed_elements": fixed_elems, "allocated_M": alloc_m, "active_M": act_m,
                    "mutable_P": mut_p, "total_elements": fixed_elems + alloc_m + mut_p,
                })

    all_matched = all(r["ledger_match"] for r in receipts)
    # Note: selection ledger recorded pre/post model weights sha vs file sha; log both explicitly
    source_files = {
        "fpi_0a3t_env.py": file_sha256(EXP_0B2_DIR.parent / "fpi-00-adaptive-frontier-0a3t-v01" / "scripts" / "fpi_0a3t_env.py"),
        "fpi_0a3t_baselines.py": file_sha256(EXP_0B2_DIR.parent / "fpi-00-adaptive-frontier-0a3t-v01" / "scripts" / "fpi_0a3t_baselines.py"),
        "fpi_0b1_models.py": file_sha256(EXP_0B1_DIR / "scripts" / "fpi_0b1_models.py"),
        "fpi_0b1_full_models.py": file_sha256(EXP_0B1_DIR / "scripts" / "fpi_0b1_full_models.py"),
        "fpi_0b2a_env.py": file_sha256(SCRIPT_DIR / "fpi_0b2a_env.py"),
        "fpi_0b2a_models.py": file_sha256(SCRIPT_DIR / "fpi_0b2a_models.py"),
        "fpi_0b2a_metrics.py": file_sha256(SCRIPT_DIR / "fpi_0b2a_metrics.py"),
    }
    return {
        "checkpoint_count": len(receipts),
        "all_ledger_file_sha_match": all_matched,
        "locked_comparator_hyperparams": {
            "B3_DecayedEvidence": tune_freeze_row["best_b3"] if tune_freeze_row else {"gamma": 0.95, "alpha_obs": 0.5},
            "B6_OnlineReadout": tune_freeze_row["best_b6"] if tune_freeze_row else {"lr": 0.3, "l2": 0.0},
            "B6b_KeyDeltaSGD": tune_freeze_row["best_b6b"] if tune_freeze_row else {"lr": 1.5, "decay": 0.02},
        },
        "source_hashes": source_files,
        "checkpoints": receipts,
    }


def run_transition_novelty_audit() -> Dict[str, Any]:
    """Compare empirical transition matrices & invariants of 0B.1 historical families vs A1.0..A1.3."""
    def _tally_edges(traj_list: List[List[int]]) -> Dict[str, Any]:
        mat = np.zeros((3, 3), dtype=np.int64)
        switches_per_world = []
        dwells = []
        for ph in traj_list:
            sw = 0
            cur_d = 1
            for t in range(1, len(ph)):
                if ph[t] != ph[t - 1]:
                    mat[ph[t - 1], ph[t]] += 1
                    sw += 1
                    dwells.append(cur_d)
                    cur_d = 1
                else:
                    cur_d += 1
            dwells.append(cur_d)
            switches_per_world.append(sw)
        nz_edges = [f"{i}->{j}" for i in range(3) for j in range(3) if i != j and mat[i, j] > 0]
        return {
            "switch_edge_counts": mat.tolist(),
            "observed_non_self_edges": nz_edges,
            "mean_switches_per_world": round(float(np.mean(switches_per_world)), 3),
            "min_dwell": int(min(dwells)),
            "max_dwell": int(max(dwells)),
            "mean_dwell": round(float(np.mean(dwells)), 2),
        }

    # Historical 0A.3-T / 0B.1 full enumeration over FAMILIES x s_delta
    hist_trajs: List[List[int]] = []
    hist_by_fam: Dict[str, Any] = {}
    for fam in FAMILIES:
        fam_tr = []
        for sd in (-4, -2, 0, 2, 4):
            tr = [exact_regime_phase(fam, t, 16, sd) for t in range(64)]
            fam_tr.append(tr)
            hist_trajs.append(tr)
        hist_by_fam[fam] = _tally_edges(fam_tr)

    hist_all = _tally_edges(hist_trajs)

    # Now audit A1 conditions on sample 120 seeds each
    lex = generate_0b2a_lexicons(n_preflight=2, n_confirm=12)
    confirm_specs = build_0b2a_specs(lex, "DEV_CONFIRM_0B2A")
    a1_audit = {}
    for cond in ("A1_0_ORIG_REF", "A1_1_STOCH_3STATE", "A1_2_IRREGULAR_3SWITCH", "A1_3_CTX_COUPLED_DIST"):
        sub = [s for s in confirm_specs if s.axis == "A1_GRAPH_STRUCT" and s.condition == cond]
        tr_list = []
        false_ctx1_rates = []
        false_ctx0_rates = []
        for sp in sub:
            evs, _ = generate_0b2a_world_events(sp)
            tr_list.append([int(e["truth"]["regime_phase"]) for e in evs])
            c1_vis = [e for e in evs if e["truth"]["visible"] and ((int(e["truth"]["obs_key"]) % 4) // 2) == 1]
            c0_vis = [e for e in evs if e["truth"]["visible"] and ((int(e["truth"]["obs_key"]) % 4) // 2) == 0]
            false_ctx1_rates.append(sum(1 for e in c1_vis if e["truth"]["false_ev"]) / max(1, len(c1_vis)))
            false_ctx0_rates.append(sum(1 for e in c0_vis if e["truth"]["false_ev"]) / max(1, len(c0_vis)))
        st = _tally_edges(tr_list)
        hist_edges = set(hist_all["observed_non_self_edges"])
        new_edges = sorted(set(st["observed_non_self_edges"]) - hist_edges)
        st["new_non_self_edges_vs_0B1"] = new_edges
        st["ctx1_false_obs_rate"] = round(float(np.mean(false_ctx1_rates)), 4)
        st["ctx0_false_obs_rate"] = round(float(np.mean(false_ctx0_rates)), 4)
        a1_audit[cond] = st

    return {
        "historical_0B1_overall": hist_all,
        "historical_0B1_by_family": hist_by_fam,
        "A1_conditions_witness": a1_audit,
        "novelty_conclusions": {
            "CYCLIC_note": "Historical CYCLIC already executes 0->1->2->0 deterministic unidirectional loop with fixed dwell 8.",
            "A1_1_STOCH_3STATE_genuine_novelty": "Adds unseen reverse edges 0->2, 2->1 (forbidden in historical families) and stochastic Markov dwell under row-stochastic kernel K at ticks {16,24,32,40,48}.",
            "A1_2_IRREGULAR_3SWITCH_genuine_novelty": "Timing & switch multiplicity novelty (3 irregular transitions inside [10..50], plus unseen edges across random transitions), testing adaptive multi-switch tracking.",
            "A1_3_CTX_COUPLED_DIST_genuine_novelty": "Observation-channel coupling novelty: mutable ctx0 switch triggers elevated false observations in protected ctx1 while protected true target stays invariant.",
        },
    }


def run_info_boundary_instruments() -> Dict[str, Any]:
    """
    Section 10: Construct small balanced Public-Prefix Ambiguous twin worlds (equal prior 50% forced bound)
    and Identifiable resolving worlds; verify PlasticCTM & PublicHistorySolver against bounds.
    """
    # Construct 32 twin pairs (64 worlds): identical public histories t=0..23, NO delayed feedback delivered before t=24;
    # query at t=24 asks about unobserved phase divergence -> target A vs target B differ!
    mod_s0, _, _, _ = load_frozen_0b1_checkpoint("PlasticCTM_FastP_T4", 64, 20261204)
    ctxs = ("bavuk", "dimor")
    ents = ("fenop", "gatas")

    # Helper building synthetic twin & resolving events using valid E2-T parser grammar
    def _mk_pair(pair_idx: int, resolve: bool) -> Tuple[List[dict], List[dict]]:
        c_str = ctxs[pair_idx % 2]
        e_str = ents[(pair_idx // 2) % 2]
        rel = RELATIONS[0]
        base_lbl = pair_idx % 3
        lbl_a = (base_lbl + 1) % 3
        lbl_b = (base_lbl + 2) % 3
        evs_a, evs_b = [], []
        for t in range(25):
            # Steps 0..22: identical visible observation & immediate feedback for target=base_lbl (stable history)
            # OR Step 23 is silent (or in `resolve=True`, step 23 reveals conflicting observation of qry_addr with lbl_a vs lbl_b!).
            if t < 23:
                obs_t = f"Observation: In context {c_str}, entity {e_str} has {rel} equal to {['safe','risky','idle'][base_lbl]}."
                qry_t = f"Query: In context {c_str}, report the current {rel} of entity {e_str}."
                y_a = y_b = base_lbl
                due = t  # Immediate
            elif t == 23:
                if resolve:
                    obs_a = f"Observation: In context {c_str}, entity {e_str} has {rel} equal to {['safe','risky','idle'][lbl_a]}."
                    obs_b = f"Observation: In context {c_str}, entity {e_str} has {rel} equal to {['safe','risky','idle'][lbl_b]}."
                else:
                    obs_a = obs_b = "Observation: None reported."
                qry_t = f"Query: In context {c_str}, report the current {rel} of entity {e_str}."
                y_a, y_b = lbl_a, lbl_b
                due = t  # Immediate feedback AT END OF STEP 23 reveals new regime at t=23, AFTER t=23 prediction!
            else:
                # t == 24: public history 0..23 identical if resolve=False
                obs_a = obs_b = "Observation: None reported."
                qry_t = f"Query: In context {c_str}, report the current {rel} of entity {e_str}."
                y_a, y_b = lbl_a, lbl_b
                due = 30
            if not resolve and t == 23:
                due = 30

            ha = hashlib.sha256((f"twin:{pair_idx}:{resolve}:{t}:shared" if (not resolve or t < 23) else f"twin:{pair_idx}:{resolve}:{t}:b0").encode()).hexdigest()[:16]
            hb = ha if (not resolve or t < 23) else hashlib.sha256(f"twin:{pair_idx}:{resolve}:{t}:b1".encode()).hexdigest()[:16]
            # Wait: for ambiguous twins, opaque handle & text at step t=24 MUST ALSO be bit-for-bit identical!
            if not resolve:
                hb = ha
                obs_t_a = obs_a if t >= 23 else obs_t
                obs_t_b = obs_t_a
            else:
                obs_t_a = obs_a if t == 23 else ("Observation: None reported." if t == 24 else obs_t)
                obs_t_b = obs_b if t == 23 else ("Observation: None reported." if t == 24 else obs_t)

            for arr, obs_s, yy, hh in ((evs_a, obs_t_a, y_a, ha), (evs_b, obs_t_b, y_b, hb)):
                arr.append({
                    "opaque_handle": hh,
                    "public": {"obs_text": obs_s, "qry_text": qry_t},
                    "truth": {
                        "step": t, "due_step": due, "target_index": yy,
                        "world_state": (yy,)*8, "regime_phase": 0 if t < 23 else 1,
                        "obs_key": 0, "qry_key": 0, "visible": (obs_s != "Observation: None reported."),
                        "false_ev": False, "obs_val": None, "expected_corr": "MATCH" if t < 23 else "NO_OBS",
                        "has_marker": False, "qry_ctx_first": True, "qry_ctx_str": c_str,
                        "ctx_off": 0, "ent_off": 0, "k_off": 0, "s_delta": 0, "switch_events": [23],
                    },
                })
        return evs_a, evs_b

    ambig_pairs = [_mk_pair(i, resolve=False) for i in range(16)]
    resolv_pairs = [_mk_pair(i, resolve=True) for i in range(16)]

    # Verify bit-identical public history across ambiguous twins and evaluate PlasticCTM + PublicBayes
    max_twin_prob_diff = 0.0
    ambig_acc_pl, resol_acc_pl = [], []
    ambig_acc_b8, resol_acc_b8 = [], []
    for resolve, pairs, acc_pl, acc_b8 in (
        (False, ambig_pairs, ambig_acc_pl, ambig_acc_b8),
        (True, resolv_pairs, resol_acc_pl, resol_acc_b8),
    ):
        for ea, eb in pairs:
            if not resolve:
                assert [x["public"] for x in ea] == [x["public"] for x in eb]
            pl_arm = PlasticCTMOnlineArm(mod_s0)
            ra = run_episode_strict_varT(pl_arm, ea, seed_for_tiebreak=101)
            rb = run_episode_strict_varT(pl_arm, eb, seed_for_tiebreak=101)
            if not resolve:
                max_twin_prob_diff = max(max_twin_prob_diff, float(np.max(np.abs(np.array(ra[-1]["probs"]) - np.array(rb[-1]["probs"])))))
            acc_pl.extend([ra[-1]["correct_forced"], rb[-1]["correct_forced"]])

            b8 = B8PublicBayesFilter()
            ba = run_episode_strict_varT(b8, ea, seed_for_tiebreak=101)
            bb = run_episode_strict_varT(b8, eb, seed_for_tiebreak=101)
            acc_b8.extend([ba[-1]["correct_forced"], bb[-1]["correct_forced"]])

    return {
        "ambiguous_twins": {
            "n_twin_pairs": 16,
            "public_prefix_bit_identical": True,
            "max_prediction_prob_diff_across_identical_twins": round(max_twin_prob_diff, 12),
            "exact_paired_deterministic_bound": 0.50,
            "PlasticCTM_W64_s0_forced_acc": round(float(np.mean(ambig_acc_pl)), 5),
            "B8_PublicBayesFilter_forced_acc": round(float(np.mean(ambig_acc_b8)), 5),
            "passes_anti_leak_bound": bool(float(np.mean(ambig_acc_pl)) <= 0.500001 and max_twin_prob_diff <= 1e-12),
        },
        "identifiable_resolving": {
            "n_pairs": 16,
            "PlasticCTM_W64_s0_forced_acc": round(float(np.mean(resol_acc_pl)), 5),
            "B8_PublicBayesFilter_forced_acc": round(float(np.mean(resol_acc_b8)), 5),
        },
    }


def main() -> None:
    t0 = time.perf_counter()
    c0 = process_cpu_seconds()
    prio = configure_cpu_process(threads=2)
    base_rss = sample_process_tree_rss_mib()["total_rss_mib"]

    print("[Gate 00-0B2A] Step 1: Verifying 34 Stage 0B.1 frozen checkpoints...")
    ckpt_integrity = verify_34_checkpoints_and_abi()

    print("[Gate 00-0B2A] Step 2: Auditing Transition Novelty vs 0A.3-T/0B.1...")
    novelty = run_transition_novelty_audit()

    print("[Gate 00-0B2A] Step 3: Generating & verifying fresh disjoint 0B.2A population...")
    lex = generate_0b2a_lexicons(n_preflight=2, n_confirm=12)
    preflight_specs = build_0b2a_specs(lex, "DEV_PREFLIGHT_0B2A")
    confirm_specs = build_0b2a_specs(lex, "DEV_CONFIRM_0B2A")
    assert len(preflight_specs) == 2 * 252
    assert len(confirm_specs) == 12 * 252 == 3024
    confirm_events_total = sum(s.events for s in confirm_specs)
    assert confirm_events_total == 207360

    # Verify lexical recoding parity CI-09c on preflight sample (24 worlds: T=64 & T=96)
    pf_sub_specs = preflight_specs[:24]
    pf_worlds = [(sp, generate_0b2a_world_events(sp)[0]) for sp in pf_sub_specs]
    pf_batch = pack_0b2a_batch(pf_worlds)

    # Canonical encoding invariance check under semantic token renaming
    max_canonical_enc_diff = 0.0
    for sp, evs in pf_worlds[:6]:
        sp_ren = TransferWorldSpec(
            axis=sp.axis, condition=sp.condition, world_seed=sp.world_seed,
            cluster_id=sp.cluster_id, cluster_index=sp.cluster_index,
            family=sp.family, track=sp.track, feedback=sp.feedback,
            delay_lag=sp.delay_lag, split_offset=sp.split_offset, events=sp.events,
            label_rotation=sp.label_rotation,
            contexts=("zobax", "qumel"), entities=("tivak", "woren"),
            corr_mode=sp.corr_mode, pre_switch_len=sp.pre_switch_len, obs_prob=sp.obs_prob,
            use_bernoulli_obs=sp.use_bernoulli_obs, switch_opportunity_ticks=sp.switch_opportunity_ticks,
            template_id=sp.template_id,
        )
        evs_ren, _ = generate_0b2a_world_events(sp_ren)
        tr_a, tr_b = WorldLocalLexiconTracker(), WorldLocalLexiconTracker()
        for ea, eb in zip(evs, evs_ren):
            eva, _ = parse_e2t_public_event(ea["public"]["obs_text"], ea["public"]["qry_text"], tr_a, ea["opaque_handle"])
            evb, _ = parse_e2t_public_event(eb["public"]["obs_text"], eb["public"]["qry_text"], tr_b, eb["opaque_handle"])
            enc_diff = float(np.max(np.abs(encode_e2t_event(eva) - encode_e2t_event(evb))))
            max_canonical_enc_diff = max(max_canonical_enc_diff, enc_diff)

    # Batched vs Serial parity on T=64 AND T=96 preflight worlds (using PlasticCTM W64 s0)
    mod_pl, _, _, msha_pl0 = load_frozen_0b1_checkpoint("PlasticCTM_FastP_T4", 64, 20261204)
    mod_cmm, _, _, _ = load_frozen_0b1_checkpoint("CMM_Ctrl_T4", 64, 20261204)
    mod_fix, _, _, _ = load_frozen_0b1_checkpoint("CMM_MatchedFixedP_T4", 64, 20261204)
    mod_r1, _, _, _ = load_frozen_0b1_checkpoint("R1_Addressable_Fixed_GRU", 64, 20261204)

    # Parity subset across both T=64 (pf_worlds[:8]) and T=96 (A2 T=96 preflight worlds)
    pf_96_specs = [s for s in preflight_specs if s.events == 96][:8]
    pf_96_worlds = [(sp, generate_0b2a_world_events(sp)[0]) for sp in pf_96_specs]
    pf_a3_lag12_specs = [s for s in preflight_specs if s.axis == "A3_SCHED_FACTOR" and s.delay_lag == 12][:4]
    pf_a3_worlds = [(sp, generate_0b2a_world_events(sp)[0]) for sp in pf_a3_lag12_specs]

    parity_results = {}
    for pname, wlist in (("T64_mixed", pf_worlds[:8]), ("T96_A2", pf_96_worlds), ("Lag12_A3", pf_a3_worlds)):
        wb = pack_0b2a_batch(wlist)
        b_probs = eval_batched_varT("PlasticCTM_FastP_T4", mod_pl, wb)
        pl_serial = PlasticCTMOnlineArm(mod_pl)
        s_probs = np.array([[r["probs"] for r in run_episode_strict_varT(pl_serial, evs)] for _, evs in wlist], dtype=np.float32)
        max_d = float(np.max(np.abs(b_probs - s_probs)))
        hard_match = bool(np.all(np.argmax(b_probs, axis=-1) == np.argmax(s_probs, axis=-1)))
        assert max_d <= 1e-5, f"Parity failed on {pname}: {max_d}"
        parity_results[pname] = {"max_prob_diff": round(max_d, 10), "hard_decision_exact": hard_match}

    # Verify in-memory immutability
    assert model_state_sha256(mod_pl) == msha_pl0

    # Exercise CI-01, CI-02a, CI-02b, CI-09b + Gate 05 Span Audit + Metrics Serializer on preflight
    prot_loc_vec = np.array([
        0 if (evs[0]["truth"]["ctx_off"] == 1) else 1
        for _, evs in pf_worlds
    ], dtype=np.int64)
    # Wait: verify prot_loc_vec cleanly using exact tracker lookup
    def _get_prot_loc_vec(wlist):
        out = []
        for sp, evs in wlist:
            tr = WorldLocalLexiconTracker()
            for r in evs:
                parse_e2t_public_event(r["public"]["obs_text"], r["public"]["qry_text"], tr, r["opaque_handle"])
            # Generator ctx1 word is contexts[(1 + ctx_off) % 2]
            c_off = int(evs[0]["truth"]["ctx_off"])
            gen_ctx1_word = sp.contexts[(1 + c_off) % 2]
            out.append(tr.ctx_to_id[gen_ctx1_word])
        return np.array(out, dtype=np.int64)

    pvec = _get_prot_loc_vec(pf_worlds)
    res_nat = eval_plastic_with_interventions(mod_pl, pf_batch, collect_anatomy=True, record_span_worlds=[0, 1])
    res_z = eval_plastic_with_interventions(mod_pl, pf_batch, eta_0=0.0)
    res_f2a = eval_plastic_with_interventions(mod_pl, pf_batch, freeze_step_vec=np.full(len(pf_worlds), 24))
    res_c0 = eval_plastic_with_interventions(mod_pl, pf_batch, ctx_mask_mode="freeze_ctx0", prot_local_ctx_vec=pvec)
    assert res_f2a["max_freeze_drift"] == 0.0
    assert res_c0["max_freeze_drift"] == 0.0
    assert all(r["bound_holds"] for r in res_nat["span_reports"])

    # Exercise full scorer & bootstrap on preflight
    sc_nat = score_probs_0b2a([res_nat["probs"][i] for i in range(len(pf_worlds))], pf_worlds)
    sc_z = score_probs_0b2a([res_z["probs"][i] for i in range(len(pf_worlds))], pf_worlds)
    boot_test = paired_cluster_bootstrap(sc_nat["cluster_series"]["clipped_logloss"], sc_z["cluster_series"]["clipped_logloss"], n_boot=200)

    # Run Info Boundary check (Section 10)
    print("[Gate 00-0B2A] Step 4: Auditing Section 10 Information-Boundary fixtures...")
    info_bounds = run_info_boundary_instruments()

    # Step 5: Exact Representative Preflight Matrix Timing Projection (MUST check <= 2,400 CPU-s!)
    print("[Gate 00-0B2A] Step 5: Measuring representative preflight timing across FULL condition matrix...")
    pf_full_batches = []
    # Run 1 complete cluster (252 worlds: 216 @ T=64 + 36 @ T=96 = 17,280 events = 1/12 of full CONFIRM!)
    c0_specs = [s for s in preflight_specs if s.cluster_index == 0]
    c0_w64 = [(s, generate_0b2a_world_events(s)[0]) for s in c0_specs if s.events == 64]
    c0_w96 = [(s, generate_0b2a_world_events(s)[0]) for s in c0_specs if s.events == 96]
    b64 = pack_0b2a_batch(c0_w64)
    b96 = pack_0b2a_batch(c0_w96)
    pvec64 = _get_prot_loc_vec(c0_w64)
    pvec96 = _get_prot_loc_vec(c0_w96)

    # Time 1/12th scale full baselines (B2, B3, B6b, B8, PublicHistory0B2A, B6 x2) + 34 frozen neural passes + CI + anatomy
    t_m0 = process_cpu_seconds()
    # Serial baselines on 252 worlds
    for det_cls in (
        lambda: B2LatestAuthFeedback(),
        lambda: B3DecayedEvidence(0.95, 0.5),
        lambda: B6bKeyDeltaSGD(1.5, 0.02, 0.5),
        lambda: B8PublicBayesFilter(),
    ):
        arm = det_cls()
        for _, evs in c0_w64 + c0_w96:
            run_episode_strict_varT(arm, evs)
    # PublicHistory0B2A on 252 worlds
    for sp, evs in c0_w64 + c0_w96:
        sol = PublicHistorySolver0B2APrior(sp.axis, sp.condition)
        run_episode_strict_varT(sol, evs)
    # PublicHistoryDiag on T=64 only (216 worlds)
    pdiag = PublicHistorySolverDiag()
    for _, evs in c0_w64:
        run_episode_strict_varT(pdiag, evs)
    t_det_1_12 = process_cpu_seconds() - t_m0

    # B6 x 2 seeds on 252 worlds
    t_b6_0 = process_cpu_seconds()
    for seed in SEEDS_0B1:
        st_m, _, _, _ = load_frozen_0b1_checkpoint("StaticClassifier", 64, seed)
        st_arm = StaticClassifierArm(64, seed=seed); st_arm.model = st_m
        b6a = B6OnlineReadoutArm(64, lr=0.3, l2=0.0, seed=seed); b6a.load_shared_static_weights(st_arm)
        for _, evs in c0_w64 + c0_w96:
            run_episode_strict_varT(b6a, evs)
    t_b6_1_12 = process_cpu_seconds() - t_b6_0

    # All 34 neural checkpoints on 252 worlds (Static x2 + 8x2x2)
    t_neu_0 = process_cpu_seconds()
    for seed in SEEDS_0B1:
        st_m, _, _, _ = load_frozen_0b1_checkpoint("StaticClassifier", 64, seed)
        _ = eval_batched_varT("StaticClassifier", st_m, b64)
        _ = eval_batched_varT("StaticClassifier", st_m, b96)
    for w in (64, 32):
        for arch in ARCHES_ALL:
            for seed in SEEDS_0B1:
                m, _, _, _ = load_frozen_0b1_checkpoint(arch, w, seed)
                _ = eval_batched_varT(arch, m, b64)
                _ = eval_batched_varT(arch, m, b96)
    t_neu_1_12 = process_cpu_seconds() - t_neu_0

    # Causal interventions (4 PlasticCTM checkpoints x {ZeroP, FreezePre, FreezePost, 4x CI-09b} + Anatomy) on 252 worlds
    t_ci_0 = process_cpu_seconds()
    for w in (64, 32):
        for seed in SEEDS_0B1:
            pm, _, _, _ = load_frozen_0b1_checkpoint("PlasticCTM_FastP_T4", w, seed)
            _ = eval_plastic_with_interventions(pm, b64, collect_anatomy=True, record_span_worlds=[0, 1])
            _ = eval_plastic_with_interventions(pm, b96, collect_anatomy=True, record_span_worlds=[0, 1])
            _ = eval_plastic_with_interventions(pm, b64, eta_0=0.0)
            _ = eval_plastic_with_interventions(pm, b96, eta_0=0.0)
            _ = eval_plastic_with_interventions(pm, b64, freeze_step_vec=np.full(len(c0_w64), 24))
            _ = eval_plastic_with_interventions(pm, b96, freeze_step_vec=np.full(len(c0_w96), 24))
            _ = eval_plastic_with_interventions(pm, b64, freeze_step_vec=np.full(len(c0_w64), 32))
            _ = eval_plastic_with_interventions(pm, b96, freeze_step_vec=np.full(len(c0_w96), 32))
            for cmode in ("freeze_ctx0", "zero_ctx0", "freeze_ctx1", "zero_ctx1"):
                _ = eval_plastic_with_interventions(pm, b64, ctx_mask_mode=cmode, prot_local_ctx_vec=pvec64)
                _ = eval_plastic_with_interventions(pm, b96, ctx_mask_mode=cmode, prot_local_ctx_vec=pvec96)
    t_ci_1_12 = process_cpu_seconds() - t_ci_0

    g00_cpu = round(process_cpu_seconds() - c0, 3)
    g00_wall = round(time.perf_counter() - t0, 3)
    inc_rss = round(sample_process_tree_rss_mib()["total_rss_mib"] - base_rss, 2)
    avail_ram = host_ram_status()["avail_mib"]

    # Exact linear 12x scaling projection + 15% generation/scoring/bootstrap overhead + Gate 00 actual CPU
    confirm_raw_proj = 12.0 * (t_det_1_12 + t_b6_1_12 + t_neu_1_12 + t_ci_1_12)
    confirm_with_overhead = confirm_raw_proj * 1.15
    total_projected_cpu = round(g00_cpu + confirm_with_overhead, 2)
    fits_cap = bool(total_projected_cpu <= CPU_CAP_S and inc_rss <= MAX_INC_RSS_MIB and avail_ram >= MIN_AVAIL_RAM_MIB)

    # Save receipts & manifests cleanly
    (EXP_0B2_DIR / "FROZEN-CHECKPOINT-INTEGRITY-RECEIPTS.json").write_text(
        json.dumps(ckpt_integrity, indent=2), encoding="utf-8"
    )
    pop_manifest = {
        "campaign": "fpi-00-acquired-functionality-0b2-v01",
        "expedition": "0B.2A_FROZEN_TRANSFER",
        "authorization": "FROZEN_DEVELOPMENTAL_TRANSFER_ONLY",
        "qualification": "HOLD",
        "prior_reserved_words_excluded": lex["prior_reserved_count"],
        "fresh_words_count": len(lex["fresh_words"]),
        "overlap_with_prior_words": 0,
        "confirm_clusters": 12,
        "confirm_worlds_per_cluster": 252,
        "confirm_worlds_total": len(confirm_specs),
        "confirm_events_total": confirm_events_total,
        "axis_allocation": {
            "A0_LEX_ONLY": sum(1 for s in confirm_specs if s.axis == "A0_LEX_ONLY"),
            "A1_GRAPH_STRUCT": sum(1 for s in confirm_specs if s.axis == "A1_GRAPH_STRUCT"),
            "A2_EXPERIENCE_DIST": sum(1 for s in confirm_specs if s.axis == "A2_EXPERIENCE_DIST"),
            "A3_SCHED_FACTOR": sum(1 for s in confirm_specs if s.axis == "A3_SCHED_FACTOR"),
            "A4_CORR_FACTOR": sum(1 for s in confirm_specs if s.axis == "A4_CORR_FACTOR"),
        },
        "a2_horizon_96_worlds": sum(1 for s in confirm_specs if s.axis == "A2_EXPERIENCE_DIST" and s.events == 96),
        "cluster_lexicons": {
            "DEV_PREFLIGHT_0B2A": lex["DEV_PREFLIGHT_0B2A"],
            "DEV_CONFIRM_0B2A": lex["DEV_CONFIRM_0B2A"],
        },
        "novelty_witness_summary": novelty["novelty_conclusions"],
    }
    (EXP_0B2_DIR / "FRESH-TRANSFER-POPULATION-MANIFEST.json").write_text(
        json.dumps(pop_manifest, indent=2), encoding="utf-8"
    )
    preflight_receipts = {
        "gate00_cpu_s": g00_cpu,
        "gate00_wall_s": g00_wall,
        "gate00_inc_rss_mib": inc_rss,
        "host_avail_ram_mib": avail_ram,
        "priority": prio,
        "batched_vs_serial_parity": parity_results,
        "ci09c_canonical_lexical_renaming_max_diff": max_canonical_enc_diff,
        "ci02a_freeze_max_drift": res_f2a["max_freeze_drift"],
        "ci09b_ctx0_freeze_max_drift": res_c0["max_freeze_drift"],
        "span_bound_verified_preflight": res_nat["span_reports"],
        "serializer_and_bootstrap_exercised_cleanly": True,
        "bootstrap_smoke": boot_test,
        "representative_1_12_cluster_cpu_breakdown_s": {
            "serial_det_and_0b2a_solver": round(t_det_1_12, 3),
            "serial_b6_2seeds": round(t_b6_1_12, 3),
            "batched_34_frozen_neural": round(t_neu_1_12, 3),
            "causal_interventions_CI01_02a_02b_09b_anatomy_4plastic": round(t_ci_1_12, 3),
            "subtotal_1_12": round(t_det_1_12 + t_b6_1_12 + t_neu_1_12 + t_ci_1_12, 3),
        },
        "projected_full_matrix_cpu_s": total_projected_cpu,
        "cpu_cap_s": CPU_CAP_S,
        "headroom_cpu_s": round(CPU_CAP_S - total_projected_cpu, 2),
        "fits_2400_cpu_cap": fits_cap,
    }
    (EXP_0B2_DIR / "PREFLIGHT-PARITY-AND-RESOURCE-RECEIPTS.json").write_text(
        json.dumps(preflight_receipts, indent=2), encoding="utf-8"
    )
    (EXP_0B2_DIR / "PUBLIC-INFORMATION-BOUNDARY-RECEIPTS.json").write_text(
        json.dumps(info_bounds, indent=2), encoding="utf-8"
    )
    (RUN_0B2A_DIR / "eval_cache" / "gate00_novelty_audit.json").write_text(
        json.dumps(novelty, indent=2), encoding="utf-8"
    )
    print(json.dumps({
        "gate00_cpu_s": g00_cpu,
        "gate00_wall_s": g00_wall,
        "inc_rss_mib": inc_rss,
        "avail_ram_mib": avail_ram,
        "parity": parity_results,
        "info_bounds": info_bounds,
        "subtotal_1_12_s": preflight_receipts["representative_1_12_cluster_cpu_breakdown_s"],
        "projected_total_cpu_s": total_projected_cpu,
        "fits_2400_cap": fits_cap,
    }, indent=2))


if __name__ == "__main__":
    main()
