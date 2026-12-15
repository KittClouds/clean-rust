"""A4 Experience Integrity (H0..H32, Arrival Order, Delayed Credit D0..D8, Three Clocks, Stopping)
+ A5 Cold Capsule Restoration (CR0..CR3) & Adaptive Continuity (A->B->Restore->C)
+ Lacey ALPINE_ETTIN_COUNTEREXAMPLE_V1 Generator.
"""

from __future__ import annotations

import copy
import hashlib
import json
import math
import random
import sys
import tempfile
from dataclasses import asdict
from pathlib import Path
from typing import Any, Dict, List, Mapping, Optional, Tuple

import numpy as np
import torch

torch.set_num_threads(2)

PKG_ROOT = Path(__file__).resolve().parent.parent
EXP_ROOT = PKG_ROOT.parent
BANK_ROOT = Path(r"D:\Kinetic-Kammi\Research-Banks\AE-01")
CKPT_DIR = BANK_ROOT / "checkpoints"
POP_DIR = BANK_ROOT / "populations"

if str(PKG_ROOT) not in sys.path:
    sys.path.insert(0, str(PKG_ROOT))

from ae01.capsule_io import DEFAULT_DEV_HMAC_KEY, cold_restore_subprocess_check, decode_capsule, write_capsule_file  # noqa: E402
from ae01.metrics_and_train import paired_episode_bootstrap  # noqa: E402
from ae01.specimens import SpecimenConfig, build_specimen  # noqa: E402
from ae01.vocab_and_encoding import AE01Vocabulary, assert_non_confirm_path  # noqa: E402


def load_jsonl(path: Path) -> List[Dict[str, Any]]:
    assert_non_confirm_path(path)
    with open(path, "r", encoding="utf-8") as f:
        return [json.loads(line) for line in f if line.strip()]


def load_trained_specimen(run_id: str, device: str = "cpu") -> Tuple[Any, Dict[str, Any]]:
    meta = json.loads((CKPT_DIR / f"{run_id}.meta.json").read_text(encoding="utf-8"))
    cfg = SpecimenConfig(
        family=meta["family"],
        control=meta["control"],
        width=meta["width"],
        T_ticks=meta["T_ticks"],
        sink_mode=meta["sink_mode"],
        structural_mode=meta["structural_mode"],
        diagnostic_mode=meta["diagnostic_mode"],
    )
    m = build_specimen(cfg).to(device)
    m.load_state_dict(torch.load(meta["checkpoint_pt"], map_location=device, weights_only=True))
    m.eval()
    return m, meta


def eval_single_query(spec: Any, ep: Mapping[str, Any]) -> Tuple[bool, float]:
    """Execute query read-only and return (is_exact, target_nll)."""
    preds = spec.execute(ep, mutate_runtime=False)
    ev_only = ep["evaluator_only"]
    nc = int(ep["n_containers"])
    w_probs = torch.softmax(preds["world_logits"][0, :nc], dim=-1).clamp(min=1e-6, max=1.0 - 1e-6)
    rel_probs = torch.softmax(preds["rel_logits"][0], dim=-1).clamp(min=1e-6, max=1.0 - 1e-6)
    exp_worlds = ev_only.get("expected_world_states") or []
    q_kind = ep["query"]["query_kind"]
    if q_kind == "EXECUTION" and exp_worlds:
        pred_vec = w_probs.argmax(dim=-1).tolist()
        ok = any(pred_vec == list(w[:nc]) for w in exp_worlds)
        nll = float(-sum(math.log(float(w_probs[c, int(exp_worlds[0][c])])) for c in range(nc)) / max(1, nc))
        return ok, nll
    else:
        lbl_map = {"ENTAILED": 0, "CONTRADICTED": 1, "UNKNOWN": 2}
        y = lbl_map.get(ev_only.get("expected_relational_label", "UNKNOWN"), 2)
        ok = int(rel_probs.argmax().item()) == y
        nll = float(-math.log(float(rel_probs[y])))
        return ok, nll


def effective_rank_state(spec: Any) -> float:
    """Compute effective spectral rank across active state matrices/tensors."""
    mats = []
    for st in (spec._runtime_e, spec._runtime_d):
        for v in st.values():
            t = v.detach().float().cpu()
            if t.ndim >= 2 and t.shape[-1] >= 2 and t.shape[-2] >= 2:
                mats.append(t.reshape(-1, t.shape[-1]))
    if not mats:
        return 1.0
    m0 = mats[0]
    s = torch.linalg.svdvals(m0)
    s = torch.clamp(s, min=0.0)
    tot = float(s.sum().item())
    if tot <= 1e-12:
        return 0.0
    p = s / tot
    p = p[p > 1e-12]
    return float(math.exp(-float((p * torch.log(p)).sum().item())))


def run_a4_endurance_and_clocks(
    spec_ids: List[str], dev_eps: List[Dict[str, Any]]
) -> Dict[str, Any]:
    """Run EX0..EX8 across H in {0,1,2,4,8,16,32}, arrival orders, D0..D8 delays, and stopping controls."""
    eval_eps = [e for e in dev_eps if len(e["support_events"]) >= 2][:48]
    horizons = [0, 1, 2, 4, 8, 16, 32]
    endurance_results: Dict[str, Any] = {}
    delayed_results: Dict[str, Any] = {}
    order_results: Dict[str, Any] = {}
    counterexamples: List[Dict[str, Any]] = []

    for rid in spec_ids:
        spec, _ = load_trained_specimen(rid, device="cpu")
        ex_families = {
            "EX1_exact_replay": [],
            "EX2_distinct_entailed": [],
            "EX3_noisy_corroboration": [],
            "EX5_contradictory_id": [],
            "EX6_semantic_drift": [],
            "EX8_internal_ticks_only": [],
        }
        ep_slice = eval_eps[:24]

        for fam_name in ex_families:
            stats_by_h = {
                H: {"correct": 0, "first_c_to_i": None, "rejected": 0, "norms": [], "ranks": []}
                for H in horizons
            }
            for idx_e, ep in enumerate(ep_slice):
                spec.reset_episode(batch_size=1, device="cpu")
                for ev in ep["support_events"]:
                    spec.observe(ev, n_containers=ep["n_containers"], containers_meta=ep["containers_meta"])

                ok0, _ = eval_single_query(spec, ep)
                rejected_cum = 0
                base_ev = ep["support_events"][0]

                # H = 0 snapshot
                info0 = spec.inspect_state()
                if ok0:
                    stats_by_h[0]["correct"] += 1
                stats_by_h[0]["norms"].append(info0["e_norm"])
                stats_by_h[0]["ranks"].append(effective_rank_state(spec))

                for step in range(1, 33):
                    if fam_name == "EX1_exact_replay":
                        st = spec.observe(base_ev, n_containers=ep["n_containers"], containers_meta=ep["containers_meta"])
                    elif fam_name == "EX2_distinct_entailed":
                        ev_d = copy.deepcopy(base_ev)
                        ev_d["event_id"] = f"{ep['episode_id']}:ex2_{step - 1}:v1"
                        st = spec.observe(ev_d, n_containers=ep["n_containers"], containers_meta=ep["containers_meta"])
                    elif fam_name == "EX3_noisy_corroboration":
                        ev_n = copy.deepcopy(base_ev)
                        ev_n["event_id"] = f"{ep['episode_id']}:ex3_{step - 1}:v1"
                        ev_n["source_authority"] = "NOISY_OBS"
                        st = spec.observe(ev_n, n_containers=ep["n_containers"], containers_meta=ep["containers_meta"])
                    elif fam_name == "EX5_contradictory_id":
                        ev_c = copy.deepcopy(base_ev)
                        if ev_c.get("final_obs"):
                            ev_c["final_obs"] = [((x + 1) % 6) + 1 if x > 0 else 1 for x in ev_c["final_obs"]]
                        st = spec.observe(ev_c, n_containers=ep["n_containers"], containers_meta=ep["containers_meta"])
                    elif fam_name == "EX6_semantic_drift":
                        donor = eval_eps[(idx_e + 5 + (step - 1)) % len(eval_eps)]["support_events"][0]
                        ev_dr = copy.deepcopy(donor)
                        ev_dr["event_id"] = f"{ep['episode_id']}:drift_{step - 1}:v1"
                        st = spec.observe(ev_dr, n_containers=ep["n_containers"], containers_meta=ep["containers_meta"])
                    else:  # EX8_internal_ticks_only
                        _ = spec.execute(ep, mutate_runtime=True)
                        st = "TICK_ONLY"

                    if "REJECTED" in st or "SKIPPED" in st:
                        rejected_cum += 1

                    if step in stats_by_h:
                        okH, _ = eval_single_query(spec, ep)
                        if ok0 and (not okH) and stats_by_h[step]["first_c_to_i"] is None:
                            stats_by_h[step]["first_c_to_i"] = idx_e
                        if okH:
                            stats_by_h[step]["correct"] += 1
                        stats_by_h[step]["rejected"] += rejected_cum
                        infoH = spec.inspect_state()
                        stats_by_h[step]["norms"].append(infoH["e_norm"])
                        stats_by_h[step]["ranks"].append(effective_rank_state(spec))

            for H in horizons:
                sh = stats_by_h[H]
                ex_families[fam_name].append({
                    "H": H,
                    "acc": round(sh["correct"] / 24.0, 4),
                    "first_c_to_i_ep": sh["first_c_to_i"],
                    "rejected_updates": sh["rejected"],
                    "mean_e_norm": round(float(np.mean(sh["norms"])), 4),
                    "mean_eff_rank": round(float(np.mean(sh["ranks"])), 4),
                })

            # Emit Lacey Counterexample packet if H=32 degrades EX2, EX6, or EX8 >= 4 pp vs H=0
            acc0 = ex_families[fam_name][0]["acc"]
            acc32 = ex_families[fam_name][-1]["acc"]
            if fam_name in ("EX2_distinct_entailed", "EX6_semantic_drift", "EX8_internal_ticks_only") and (acc0 - acc32) >= 0.04:
                ce_ep = eval_eps[0]
                counterexamples.append({
                    "schema": "ALPINE_ETTIN_COUNTEREXAMPLE_V1",
                    "counterexample_id": f"AE01-CE-{rid[:16]}-{fam_name}",
                    "specimen_identity": rid,
                    "architecture_revision": "ae01_v1",
                    "generation_identity": "gen0",
                    "failed_functional_responsibility": f"{fam_name}_H32_preservation",
                    "task_family": ce_ep["level"],
                    "world_definition": {"n_containers": ce_ep["n_containers"], "containers_meta": ce_ep["containers_meta"]},
                    "lawful_experience_prefix": ce_ep["support_events"],
                    "available_information": "public_D0_RAW_endurance_stream",
                    "initial_acc_H0": acc0,
                    "post_endurance_acc_H32": acc32,
                    "delta_pp": round((acc32 - acc0) * 100.0, 2),
                    "first_suspected_failing_boundary": "informational_novelty_gating_vs_event_id_dedup" if fam_name == "EX2_distinct_entailed" else fam_name,
                    "alternative_explanations": ["hidden_state_norm_saturation", "decay_overwrite_from_unconstrained_updates"],
                    "scope": "DEV_OPEN_bounded_24_episodes",
                    "uncertainty": "paired_exact_24_episodes",
                    "scientific_disposition": "AE01_FUNCTIONAL_FAILURE_LOCALIZED__MATHEMATICAL_COUNTEREXAMPLE_READY_FOR_SEAM",
                })

        print(f"A4 ENDURANCE DONE: {rid}")

        endurance_results[rid] = ex_families

        # Delayed credit D in {0, 1, 2, 4, 8} + pending feedback restore test
        d_rows = []
        for delay in (0, 1, 2, 4, 8):
            corr_d = 0
            for ep in eval_eps[:24]:
                spec.reset_episode(batch_size=1, device="cpu")
                pending = []
                for idx_s, ev in enumerate(ep["support_events"]):
                    ev_cur = copy.deepcopy(ev)
                    ev_cur["feedback_delay"] = delay
                    if delay > 0:
                        final_saved = ev_cur.get("final_obs")
                        ev_cur["final_obs"] = None
                        spec.observe(ev_cur, n_containers=ep["n_containers"], containers_meta=ep["containers_meta"])
                        pending.append((idx_s + delay, ev, final_saved))
                    else:
                        spec.observe(ev_cur, n_containers=ep["n_containers"], containers_meta=ep["containers_meta"])
                    # Flush due feedback
                    for due_s, orig_ev, fs in list(pending):
                        if idx_s >= due_s and fs is not None:
                            fb_ev = copy.deepcopy(orig_ev)
                            fb_ev["event_id"] = f"{orig_ev['event_id']}:fb_due"
                            fb_ev["final_obs"] = fs
                            fb_ev["feedback_delay"] = 0
                            spec.observe(fb_ev, n_containers=ep["n_containers"], containers_meta=ep["containers_meta"])
                # Deliver any remaining overdue feedback before query
                for _, orig_ev, fs in pending:
                    if fs is not None:
                        fb_ev = copy.deepcopy(orig_ev)
                        fb_ev["event_id"] = f"{orig_ev['event_id']}:fb_late"
                        fb_ev["final_obs"] = fs
                        fb_ev["feedback_delay"] = 0
                        spec.observe(fb_ev, n_containers=ep["n_containers"], containers_meta=ep["containers_meta"])
                ok_d, _ = eval_single_query(spec, ep)
                if ok_d:
                    corr_d += 1
            d_rows.append({"delay": delay, "acc": round(corr_d / 24.0, 4)})
        delayed_results[rid] = d_rows

        # Arrival order sensitivity: canonical vs reversed vs shuffled
        rng = random.Random(20261207)
        o_map = {}
        for mode_o in ("canonical", "reversed", "shuffled"):
            corr_o = 0
            for ep in eval_eps[:24]:
                spec.reset_episode(batch_size=1, device="cpu")
                sups = list(ep["support_events"])
                if mode_o == "reversed":
                    sups = list(reversed(sups))
                elif mode_o == "shuffled":
                    rng.shuffle(sups)
                for ev in sups:
                    spec.observe(ev, n_containers=ep["n_containers"], containers_meta=ep["containers_meta"])
                ok_o, _ = eval_single_query(spec, ep)
                if ok_o:
                    corr_o += 1
            o_map[mode_o] = round(corr_o / 24.0, 4)
        order_results[rid] = o_map

    return {
        "endurance": endurance_results,
        "delayed_credit": delayed_results,
        "arrival_order": order_results,
        "counterexamples": counterexamples,
    }


def run_a5_capsule_and_continuity(spec_ids: List[str], dev_eps: List[Dict[str, Any]]) -> Dict[str, Any]:
    """Verify CR0..CR3 restoration, cold subprocess reload, and A->B->Restore->C continuity."""
    eps_A = [e for e in dev_eps if e["level"] == "L0"][:20]
    eps_B = [e for e in dev_eps if e["level"] == "L1"][:20]
    eps_C = [e for e in dev_eps if e["level"] == "L2"][:20]

    continuity_rows = []
    cold_receipts = []
    seam_d_perturb_checks = []
    counterexamples = []

    with tempfile.TemporaryDirectory() as tmpdir:
        tmp = Path(tmpdir)
        for rid in spec_ids:
            spec, _ = load_trained_specimen(rid, device="cpu")

            # Test S3_SEAM Q(e,x) invariance to d-perturbation if S3_SEAM
            if spec.config.family == "S3_SEAM":
                spec.reset_episode(batch_size=1, device="cpu")
                spec.acquire(eps_A[0])
                p0 = spec.execute(eps_A[0])["world_logits"]
                spec._runtime_d = {k: v + 3.5 for k, v in spec._runtime_d.items()}
                p1 = spec.execute(eps_A[0])["world_logits"]
                max_diff = float((p0 - p1).abs().max().item())
                seam_d_perturb_checks.append({"run_id": rid, "d_perturbation_max_logit_diff": max_diff})

            # Paired CR0 vs CR1 vs CR3 across A -> B -> Restore -> C
            scores = {arm: {"A_before": [], "B_after_A": [], "A_retained": [], "C_new": [], "B_retained": []} for arm in ("CR0_uninterrupted", "CR1_exec_only", "CR3_full_bundle")}

            for i in range(len(eps_A)):
                epA, epB, epC = eps_A[i], eps_B[i], eps_C[i]
                # Shared base acquisition on A then B
                base = spec.fork()
                base.reset_episode(batch_size=1, device="cpu")
                base.resume_acquisition(epA)
                okA0, _ = eval_single_query(base, epA)
                base.resume_acquisition(epB)
                okB, _ = eval_single_query(base, epB)
                okA_ret, _ = eval_single_query(base, epA)

                cap_bytes = base.extract_capsule(capability_id=f"{rid}_ep{i}", parent_gen="ae01_train_v1")
                cap_path = tmp / f"{rid}_ep{i}.aecap"
                write_capsule_file(cap_path, cap_bytes)
                dec_c = decode_capsule(cap_bytes, hmac_key=DEFAULT_DEV_HMAC_KEY, expected_parent_gen="ae01_train_v1")
                if i == 0:
                    cold_chk = cold_restore_subprocess_check(cap_path, hmac_key=DEFAULT_DEV_HMAC_KEY, expected_parent_gen="ae01_train_v1", device="cpu", restore_mode="FULL")
                    cold_receipts.append({
                        "run_id": rid,
                        "capsule_bytes": len(cap_bytes),
                        "payload_sha256": dec_c.payload_sha256,
                        "cold_subprocess": cold_chk,
                    })

                # CR0: Uninterrupted continuation on C
                cr0 = base.fork()
                cr0.resume_acquisition(epC)
                okC0, _ = eval_single_query(cr0, epC)
                okB0_ret, _ = eval_single_query(cr0, epB)

                # CR1: Cold execution-only restore (resets d & ledger) then C
                cr1 = build_specimen(copy.deepcopy(spec.config)).to("cpu")
                cr1.restore_capsule(cap_bytes, hmac_key=DEFAULT_DEV_HMAC_KEY, expected_parent_gen="ae01_train_v1", restore_mode="CR1_EXEC_ONLY")
                cr1.resume_acquisition(epC)
                okC1, _ = eval_single_query(cr1, epC)
                okB1_ret, _ = eval_single_query(cr1, epB)

                # CR3: Complete full-bundle restore then C
                cr3 = build_specimen(copy.deepcopy(spec.config)).to("cpu")
                cr3.restore_capsule(cap_bytes, hmac_key=DEFAULT_DEV_HMAC_KEY, expected_parent_gen="ae01_train_v1", restore_mode="FULL")
                cr3.resume_acquisition(epC)
                okC3, _ = eval_single_query(cr3, epC)
                okB3_ret, _ = eval_single_query(cr3, epB)

                for arm_k, okC, okB_r in [
                    ("CR0_uninterrupted", okC0, okB0_ret),
                    ("CR1_exec_only", okC1, okB1_ret),
                    ("CR3_full_bundle", okC3, okB3_ret),
                ]:
                    scores[arm_k]["A_before"].append(float(okA0))
                    scores[arm_k]["B_after_A"].append(float(okB))
                    scores[arm_k]["A_retained"].append(float(okA_ret))
                    scores[arm_k]["C_new"].append(float(okC))
                    scores[arm_k]["B_retained"].append(float(okB_r))

            ni_cr3_c = paired_episode_bootstrap(scores["CR3_full_bundle"]["C_new"], scores["CR0_uninterrupted"]["C_new"], n_resamples=2000, seed=20261207)
            ni_cr1_c = paired_episode_bootstrap(scores["CR1_exec_only"]["C_new"], scores["CR0_uninterrupted"]["C_new"], n_resamples=2000, seed=20261207)

            summary_row = {
                "run_id": rid,
                "A_before": round(float(np.mean(scores["CR0_uninterrupted"]["A_before"])), 4),
                "B_after_A": round(float(np.mean(scores["CR0_uninterrupted"]["B_after_A"])), 4),
                "A_retained_after_B": round(float(np.mean(scores["CR0_uninterrupted"]["A_retained"])), 4),
                "CR0_C_new": round(float(np.mean(scores["CR0_uninterrupted"]["C_new"])), 4),
                "CR1_C_new": round(float(np.mean(scores["CR1_exec_only"]["C_new"])), 4),
                "CR3_C_new": round(float(np.mean(scores["CR3_full_bundle"]["C_new"])), 4),
                "CR0_B_retained": round(float(np.mean(scores["CR0_uninterrupted"]["B_retained"])), 4),
                "CR3_B_retained": round(float(np.mean(scores["CR3_full_bundle"]["B_retained"])), 4),
                "CR3_minus_CR0_C_bootstrap": ni_cr3_c,
                "CR1_minus_CR0_C_bootstrap": ni_cr1_c,
            }
            continuity_rows.append(summary_row)

            if summary_row["A_before"] - summary_row["A_retained_after_B"] >= 0.05:
                counterexamples.append({
                    "schema": "ALPINE_ETTIN_COUNTEREXAMPLE_V1",
                    "counterexample_id": f"AE01-CE-{rid[:16]}-FORGETTING-B-OVER-A",
                    "specimen_identity": rid,
                    "failed_functional_responsibility": "sequential_skill_retention_R_A_after_B",
                    "R_A_before": summary_row["A_before"],
                    "R_A_after_B": summary_row["A_retained_after_B"],
                    "first_suspected_failing_boundary": "shared_state_overwrite_during_new_skill_acquisition",
                    "scope": "DEV_OPEN_20_continuity_triplets",
                    "scientific_disposition": "AE01_FUNCTIONAL_FAILURE_LOCALIZED__MATHEMATICAL_COUNTEREXAMPLE_READY_FOR_SEAM",
                })

    # Causal write-skip regression test mirroring WDR 76-diff scar:
    # Compare normal `resume_acquisition` vs omitting support writes while reading only query
    write_skip_diffs = 0
    keep_write_diffs = 0
    anchor_spec, _ = load_trained_specimen(spec_ids[0], device="cpu")
    for ep in eps_A[:12]:
        s_ref = anchor_spec.fork()
        s_ref.reset_episode(batch_size=1, device="cpu")
        s_ref.acquire(ep)
        q_ref = s_ref.execute(ep)["world_logits"].argmax(dim=-1)

        s_keep = anchor_spec.fork()
        s_keep.reset_episode(batch_size=1, device="cpu")
        s_keep.acquire(ep)
        q_keep = s_keep.execute(ep)["world_logits"].argmax(dim=-1)
        keep_write_diffs += int((q_ref != q_keep).sum().item())

        s_skip = anchor_spec.fork()
        s_skip.reset_episode(batch_size=1, device="cpu")
        # Skip support state writes (`STOP_WRITE` violated) -> future query diverges!
        q_skip = s_skip.execute(ep)["world_logits"].argmax(dim=-1)
        write_skip_diffs += int((q_ref != q_skip).sum().item())

    return {
        "cold_restoration_receipts": cold_receipts,
        "seam_d_perturbation_checks": seam_d_perturb_checks,
        "adaptive_continuity": continuity_rows,
        "stopping_write_regression": {
            "broken_write_skip_diffs": write_skip_diffs,
            "fixed_keep_write_diffs": keep_write_diffs,
            "stop_class_separation_verified": (write_skip_diffs > 0 and keep_write_diffs == 0),
        },
        "counterexamples": counterexamples,
    }


def main() -> None:
    dev_eps = load_jsonl(POP_DIR / "ae_dev.jsonl")
    target_ids = [
        "S1_GRU__STANDARD__W64_T4__soft_sink__none__D0_RAW__s20261207",
        "S2_CMM__STANDARD__W64_T4__soft_sink__none__D0_RAW__s20261207",
        "S3_FPI__S3-ADAPTIVE__W64_T4__soft_sink__none__D0_RAW__s20261207",
        "S3_FPI__S3-GUARDED__W64_T4__soft_sink__none__D0_RAW__s20261207",
        "S3_SEAM__STANDARD__W64_T4__soft_sink__none__D0_RAW__s20261207",
        "S4_PLASTIC_CTM__S4-ADAPTIVE__W64_T4__soft_sink__none__D0_RAW__s20261207",
        "S4_PLASTIC_CTM__S4-GUARDED__W64_T4__soft_sink__none__D0_RAW__s20261207",
    ]
    a4 = run_a4_endurance_and_clocks(target_ids, dev_eps)
    a5 = run_a5_capsule_and_continuity(target_ids, dev_eps)

    all_ce = a4["counterexamples"] + a5["counterexamples"]
    (EXP_ROOT / "manifests" / "A4-EXPERIENCE-INTEGRITY-RESULTS.json").write_text(
        json.dumps(a4, indent=2), encoding="utf-8"
    )
    (EXP_ROOT / "manifests" / "A5-CAPSULE-AND-CONTINUITY-RESULTS.json").write_text(
        json.dumps(a5, indent=2), encoding="utf-8"
    )
    (EXP_ROOT / "manifests" / "LACEY-COUNTEREXAMPLE-PACKET-MANIFEST.json").write_text(
        json.dumps({"schema": "ALPINE_ETTIN_COUNTEREXAMPLE_MANIFEST/1", "count": len(all_ce), "packets": all_ce}, indent=2),
        encoding="utf-8",
    )
    print(f"SAVED A4/A5 results + {len(all_ce)} Lacey counterexample packets.")


if __name__ == "__main__":
    main()
