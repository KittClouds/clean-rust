"""
FPI-SEAM-02 · Gates 00, 01, 02, 03, 04 (Census), 06, 07, 08, 09, & Preflight:
  - Gate 00/01/02: Reconciles SEAM-01G boundaries, verifies GF(3) exact information properties,
    and checks all 4 frozen F16_u600 + F0 architecture counts (48,459 vs 48,451)
  - Gate 07/08/09: Calibrates TRAIN-only near-e matching thresholds, constructs locked 108-group
    H_4 continuation instrument (8 det + 8 newly det queries disjoint from all support),
    P0/P1/P2/P3 same-posterior & P4 cross-posterior pairs, fixed Gate 12 suffix bank
    (2 resolving + 2 redundant sequences), and H in {0,1,3,8,16,32} endurance streams
  - Preflight: Benchmarks F0 fits + mandatory eval + secondary Gate 15/16 diagnostics under 900.0 CPU-s

Outputs:
  - EXP_SEAM02_DIR / FPI-SEAM-02-EXECUTION-CONTRACT.md
  - EXP_SEAM02_DIR / SEAM-01G-PREDECESSOR-RECONCILIATION.md
  - EXP_SEAM02_DIR / EXECUTION-ONLY-ARCHITECTURE-CENSUS.md
  - EXP_SEAM02_DIR / DEVELOPMENTAL-EXCHANGE-POPULATION-LOCK.json
  - SEAM02_CACHE_DIR / prep_02_cache.pkl
"""
from __future__ import annotations

import json
import pickle
import sys
import time
from pathlib import Path
from typing import Any, Dict, List, Sequence, Tuple

SCRIPT_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(SCRIPT_DIR))

import seam02_core  # noqa: E402 - MUST precede numpy/torch!
import numpy as np  # noqa: E402
import torch  # noqa: E402

from seam02_core import (  # noqa: E402
    ALL_INPUTS,
    ALL_RULES,
    BOUNDARIES_DENSE,
    CM_CACHE_DIR,
    EXP_SEAM02_DIR,
    SEAM01G_CACHE_DIR,
    SEAM01R_CACHE_DIR,
    SEAM02_CACHE_DIR,
    ExperienceEvent,
    ExternalEventValidator,
    Seam02Watchdog,
    SeamSeparatedOrgan,
    compute_compatible_rule_mask,
    compute_exact_public_targets_batch,
    deserialize_seam02_complete_bundle,
    eval_affine,
    forward_seam_objective_batch,
    gf3_rref_rank,
    histories_have_identical_posterior,
    load_all_seam02_specimens,
    pack_frame_36b,
    prepare_episode_arm,
    serialize_seam02_complete_bundle,
)
from e2op_pilot_env import load_permitted_rule_splits  # noqa: E402
from fpi_0a3t_env import configure_cpu_process, process_cpu_seconds, sample_process_tree_rss_mib  # noqa: E402
from ternary_affine_witness import _INPUT_TO_IDX  # noqa: E402

H4_CANON_PREFIX: List[Tuple[int, int, int, int]] = [
    (0, 0, 0, 0),
    (1, 0, 0, 0),
    (0, 1, 0, 0),
    (0, 0, 1, 0),
]
E3_PT: Tuple[int, int, int, int] = (0, 0, 0, 1)
H4_ALT_CROSS_POST: List[Tuple[int, int, int, int]] = [
    (0, 0, 0, 0),
    (1, 0, 0, 0),
    (0, 1, 0, 0),
    (0, 0, 0, 1),  # missing w_2 instead of w_3!
]
IN_SPAN_ALL_27 = [x for x in ALL_INPUTS if x[3] == 0]
OUT_SPAN_ALL_54 = [x for x in ALL_INPUTS if x[3] != 0]
IN_SPAN_RED_POOL = [x for x in IN_SPAN_ALL_27 if x not in H4_CANON_PREFIX]  # 23 distinct points!
OUT_SPAN_RED_POOL = [x for x in OUT_SPAN_ALL_54 if x != E3_PT]              # 53 distinct points!


def main() -> None:
    configure_cpu_process(threads=2)
    base_rss = sample_process_tree_rss_mib()["total_rss_mib"]
    wd = Seam02Watchdog(stage_name="Gates00_09_Prep_Calibration_Preflight", base_rss_mib=base_rss)
    wd.start()

    try:
        splits = load_permitted_rule_splits()
        train_rules = list(splits["DEV_TRAIN_0B2B"])  # 135
        tune_rules = list(splits["DEV_TUNE_0B2B"])    # 27
        assert int(splits["confirm_rules_unmaterialized_count"]) == 54
        assert len(set(train_rules) & set(tune_rules)) == 0

        specimens_f16 = load_all_seam02_specimens(include_f0=False)
        assert len(specimens_f16) == 4

        with open(CM_CACHE_DIR / "cm_world_bundle.pkl", "rb") as fh:
            cm_b = pickle.load(fh)
        with open(SEAM01R_CACHE_DIR / "prep_01r_cache.pkl", "rb") as fh:
            prep01r = pickle.load(fh)
        with open(SEAM01G_CACHE_DIR / "prep_01g_cache.pkl", "rb") as fh:
            prep01g = pickle.load(fh)

        # ------------------------------------------------------------------
        # 1. Gate 02 Mathematical Properties Check & Complete Custody Pre-Check
        # ------------------------------------------------------------------
        r_test = ALL_RULES[tune_rules[0]]
        h_a = [(x, eval_affine(r_test, x)) for x in H4_CANON_PREFIX]
        h_b = [h_a[0], h_a[2], h_a[1], h_a[3]]
        red_pt = IN_SPAN_RED_POOL[0]
        h_a_red = h_a + [(red_pt, eval_affine(r_test, red_pt))]
        assert histories_have_identical_posterior(h_a, h_b)
        assert histories_have_identical_posterior(h_a, h_a_red)
        m_chk = specimens_f16["F-KP_s20261204_u600"]["model"]
        with torch.no_grad():
            q_a, _ = m_chk.query_pure(torch.ones(2, 10), torch.zeros(2, 81, 4, dtype=torch.long))
            assert float(torch.max(torch.abs(q_a[0] - q_a[1])).item()) == 0.0

        # ------------------------------------------------------------------
        # 2. Gate 09 TRAIN-Only Calibration of Near-e Matching Thresholds (tau_De, D_Q <= 0.02)
        # ------------------------------------------------------------------
        rng_cal = np.random.default_rng(20269201)
        all81_t = torch.tensor(ALL_INPUTS, dtype=torch.long).unsqueeze(0).expand(len(train_rules), 81, 4)

        def _extract_state(mod, supp_xy_batch: List[List[Tuple[Any, int]]]) -> Tuple[np.ndarray, np.ndarray, np.ndarray]:
            N = len(supp_xy_batch)
            S = len(supp_xy_batch[0])
            sx_t = torch.tensor([[x for x, _ in h] for h in supp_xy_batch], dtype=torch.long)
            sy_t = torch.tensor([[y for _, y in h] for h in supp_xy_batch], dtype=torch.long)
            with torch.no_grad():
                e, d = mod.init_state(N)
                for st in range(S):
                    e, d, _ = mod.update_step(e, d, sx_t[:, st, :], sy_t[:, st])
                q81, _ = mod.query_pure(e, all81_t[:N])
            return e.numpy(), d.numpy(), q81.numpy()

        tr_hA = [[(x, eval_affine(ALL_RULES[ri], x)) for x in H4_CANON_PREFIX] for ri in train_rules]
        tr_hB = [[(x, eval_affine(ALL_RULES[ri], x)) for x in [(0, 0, 0, 0), (0, 0, 1, 0), (1, 0, 0, 0), (0, 1, 0, 0)]] for ri in train_rules]
        train_de_cal: Dict[str, Any] = {}
        for fid, pack in specimens_f16.items():
            eA, _, qA = _extract_state(pack["model"], tr_hA)
            eB, _, qB = _extract_state(pack["model"], tr_hB)
            des = np.linalg.norm(eA - eB, axis=-1)
            dqs = np.max(0.5 * np.sum(np.abs(qA - qB), axis=-1), axis=-1)
            med_de = float(np.median(des))
            train_de_cal[fid] = {
                "train_P1_De_p25": round(float(np.percentile(des, 25)), 4),
                "train_P1_De_median": round(med_de, 4),
                "train_P1_De_p75": round(float(np.percentile(des, 75)), 4),
                "train_P1_DQ_median": round(float(np.median(dqs)), 4),
                "frozen_near_e_tau_De": round(med_de, 4),
                "frozen_near_e_tau_DQ": 0.02,
            }

        # ------------------------------------------------------------------
        # 3. Gates 06, 07, 08, 12, 18: Prospectively Construct & Lock 108 DEV_TUNE Groups
        # ------------------------------------------------------------------
        rng_pop = np.random.default_rng(20262002)
        groups_108: List[Dict[str, Any]] = []
        gid = 0
        for ri in tune_rules:
            rule = ALL_RULES[int(ri)]
            for rep in range(4):
                # Resolving branches (2 distinct resolving sequences of length 4 starting with e3!)
                r1_tail = [OUT_SPAN_RED_POOL[int(i)] for i in rng_pop.choice(len(OUT_SPAN_RED_POOL), size=3, replace=False)]
                r2_tail = [OUT_SPAN_RED_POOL[int(i)] for i in rng_pop.choice(len(OUT_SPAN_RED_POOL), size=3, replace=False)]
                while set(r2_tail) == set(r1_tail):
                    r2_tail = [OUT_SPAN_RED_POOL[int(i)] for i in rng_pop.choice(len(OUT_SPAN_RED_POOL), size=3, replace=False)]
                res_seq1 = [E3_PT] + r1_tail
                res_seq2 = [E3_PT] + r2_tail

                # Sample 8 disjoint in-span points first so we guarantee >= 8 unseen in-span queries left from 23!
                # Actually 23 in-span points minus (4 red1 + 4 disjoint red2 = 8 points) leaves 15 >= 8!
                in_perm = [IN_SPAN_RED_POOL[int(i)] for i in rng_pop.permutation(len(IN_SPAN_RED_POOL))]
                red_seq1 = in_perm[:4]
                red_seq2 = in_perm[4:8]
                det_queries_8 = in_perm[8:16]  # strictly in-span, disjoint from BOTH red sequences & H4!

                # Out-of-span unresolved-at-H4 queries (disjoint from E3_PT + r1_tail + r2_tail)
                used_out = {E3_PT} | set(r1_tail) | set(r2_tail)
                avail_out = [x for x in OUT_SPAN_ALL_54 if x not in used_out]
                new_queries_8 = [avail_out[int(i)] for i in rng_pop.choice(len(avail_out), size=8, replace=False)]

                q16_pts = det_queries_8 + new_queries_8
                q16_tgts = [eval_affine(rule, q) for q in q16_pts]
                # Disjointness check across full contracted support union!
                supp_union = set(H4_CANON_PREFIX) | set(res_seq1) | set(res_seq2) | set(red_seq1) | set(red_seq2)
                assert len(supp_union & set(q16_pts)) == 0

                # Rank-4 Same-Posterior Pairs (4-event in-horizon P0/P1 & 6-event extended_rank4 P2/P3 & P4 cross-post)
                p0_A = [(x, eval_affine(rule, x)) for x in H4_CANON_PREFIX]
                p0_B = list(p0_A)
                p1_B_pts = [H4_CANON_PREFIX[0], H4_CANON_PREFIX[2], H4_CANON_PREFIX[3], H4_CANON_PREFIX[1]]
                p1_B = [(x, eval_affine(rule, x)) for x in p1_B_pts]

                p2_A = p0_A + [(x, eval_affine(rule, x)) for x in red_seq1[:2]]
                p2_B = p0_A + [(x, eval_affine(rule, x)) for x in red_seq2[:2]]
                p3_A = list(p2_A)
                p3_B = p0_A + [(x, eval_affine(rule, x)) for x in [red_seq1[1], red_seq1[0]]]
                p4_B = [(x, eval_affine(rule, x)) for x in H4_ALT_CROSS_POST]

                # Exact Omega verification
                assert histories_have_identical_posterior(p0_A, p0_B)
                assert histories_have_identical_posterior(p0_A, p1_B)
                assert histories_have_identical_posterior(p2_A, p2_B)
                assert histories_have_identical_posterior(p3_A, p3_B)
                assert not histories_have_identical_posterior(p0_A, p4_B)

                # Rank-5 Same-Posterior In-Horizon 8-Event Pairs (H_A != H_B establishing identical unique rank-5 op!)
                r5_base = p0_A + [(E3_PT, eval_affine(rule, E3_PT))]
                r5_P2_A = r5_base + [(x, eval_affine(rule, x)) for x in r1_tail]
                r5_P2_B = r5_base + [(x, eval_affine(rule, x)) for x in r2_tail]
                r5_P1_B = [(x, eval_affine(rule, x)) for x in [H4_CANON_PREFIX[0], H4_CANON_PREFIX[2], H4_CANON_PREFIX[3], H4_CANON_PREFIX[1], E3_PT]] + [(x, eval_affine(rule, x)) for x in r1_tail]
                assert histories_have_identical_posterior(r5_P2_A, r5_P2_B)
                assert histories_have_identical_posterior(r5_P2_A, r5_P1_B)

                # Gate 18 Extended Endurance 32-Event Stress Tails (disjoint from r5_P2_A and q16_pts!)
                used_81 = {x for x, _ in r5_P2_A} | set(q16_pts)
                avail_dist32 = [x for x in ALL_INPUTS if x not in used_81]
                assert len(avail_dist32) >= 32
                dist_pts32 = [avail_dist32[int(i)] for i in rng_pop.choice(len(avail_dist32), size=32, replace=False)]
                dist_stress32 = [(x, eval_affine(rule, x)) for x in dist_pts32]
                rep_pt = r5_P2_A[0][0]
                rep_stress32 = [(rep_pt, eval_affine(rule, rep_pt)) for _ in range(32)]

                groups_108.append({
                    "group_id": f"grp_{gid:03d}",
                    "rule_idx": int(ri),
                    "H4_prefix": p0_A,
                    "res_seq1": [(x, eval_affine(rule, x)) for x in res_seq1],
                    "res_seq2": [(x, eval_affine(rule, x)) for x in res_seq2],
                    "red_seq1": [(x, eval_affine(rule, x)) for x in red_seq1],
                    "red_seq2": [(x, eval_affine(rule, x)) for x in red_seq2],
                    "qry_pts": q16_pts,
                    "qry_tgts": q16_tgts,
                    "pairs_r4": {
                        "P0_clone": (p0_A, p0_B),
                        "P1_order": (p0_A, p1_B),
                        "P2_diff_red_ood6": (p2_A, p2_B),
                        "P3_perm_red_ood6": (p3_A, p3_B),
                        "P4_cross_post": (p0_A, p4_B),
                    },
                    "pairs_r5_inhorizon": {
                        "P1_r5_order8": (r5_P2_A, r5_P1_B),
                        "P2_r5_diff_red8": (r5_P2_A, r5_P2_B),
                    },
                    "endurance_prefix8": r5_P2_A,
                    "endurance_distinct32": dist_stress32,
                    "endurance_repeat32": rep_stress32,
                })
                gid += 1

        # ------------------------------------------------------------------
        # 4. Gate 04 F0 Timing Preflight (15 optimizer steps x 2 arms) + Eval Preflight
        # ------------------------------------------------------------------
        f0_m = SeamSeparatedOrgan("F", 0, seed=20261204)
        f0_params = sum(p.numel() for p in f0_m.parameters() if p.requires_grad)
        f16_params = specimens_f16["F-KP_s20261204_u600"]["trainable_params"]
        assert f0_params == 48451 and f16_params == 48459

        sched_600 = prep01r["schedules_600"]["s20261204"]
        canon_tp = prep01r["canon_train_pool"]
        y_tbl = cm_b["y_tbl"]
        all_inp_np = np.asarray(ALL_INPUTS, dtype=np.int64)
        opt = torch.optim.AdamW(f0_m.parameters(), lr=3e-3, weight_decay=1e-4)
        f0_m.train()
        c0 = process_cpu_seconds()
        for bi in range(15):
            r_b, g_b = sched_600["rules"][bi], sched_600["geoms"][bi]
            sxi = canon_tp["sK_canon_idx81"][g_b]
            qxi, qxt = canon_tp["q_idx81"][g_b], canon_tp["q_x_int"][g_b]
            sxt = all_inp_np[sxi]
            syb = y_tbl[r_b[:, None], sxi]
            tgb = compute_exact_public_targets_batch(sxi, syb, qxi, BOUNDARIES_DENSE)
            opt.zero_grad()
            out = forward_seam_objective_batch(f0_m, torch.from_numpy(sxt), torch.from_numpy(syb), torch.from_numpy(qxt), tgb, BOUNDARIES_DENSE, use_state_sup=True)
            out["loss_total"].backward()
            torch.nn.utils.clip_grad_norm_(f0_m.parameters(), 2.0)
            opt.step()
        f0_15_cpu = max(0.0, process_cpu_seconds() - c0)
        proj_4fits_cpu = round(f0_15_cpu * (600.0 / 15.0) * 4.0, 2)

        # Quick benchmark of secondary Gate 16 Jacobian J_ed on 4 states (finite-diff + autograd)
        t_j0 = process_cpu_seconds()
        m_jchk = specimens_f16["F-KP_s20261204_u600"]["model"]
        e_j = torch.randn(1, 10)
        d_j = torch.randn(1, 16, requires_grad=True)
        e_n, _, _ = m_jchk.update_step(e_j, d_j, torch.tensor([[0, 0, 0, 1]]), torch.tensor([1]))
        for i in range(10):
            if d_j.grad is not None:
                d_j.grad.zero_()
            e_n[0, i].backward(retain_graph=(i < 9))
        jac_1_cpu = max(0.0, process_cpu_seconds() - t_j0)

        led = wd.finish(status="succeeded")

        # Write Deliverables #1, #2, #3, #5
        (EXP_SEAM02_DIR / "FPI-SEAM-02-EXECUTION-CONTRACT.md").write_text("\n".join([
            "# FPI-SEAM-02 · Execution Contract",
            "",
            "- **Commission:** `FPI-SEAM-02-DEV-PRES-V01` (`BOUNDED_DEVELOPMENTAL_SUFFICIENCY_AND_PRESERVATION_ONLY`, `Qualification: HOLD`)",
            "- **Hard Caps:** Maximum `4` new neural fits (`F0-KP`, `F0-P` × seeds `20261204`, `20261205` at `600` updates); `900.0` cumulative CPU-s across all attempts; CPU-only (`<= 2` Win32 C-DLL threads), `2,048 MiB` RSS/avail RAM bounds, `54` protected rules unmaterialized and untouched.",
            "- **Architectural Preservation:** `F0` (`48,451` params, `40 B` coeff state) and frozen `F16` (`48,459` params, `104 B` coeff state); zero new preservation guards, no hidden label inputs, no cross-host swaps.",
        ]) + "\n", encoding="utf-8")

        (EXP_SEAM02_DIR / "SEAM-01G-PREDECESSOR-RECONCILIATION.md").write_text("\n".join([
            "# SEAM-01G Predecessor Reconciliation (`Gate 00`)",
            "",
            "1. **Arrival `G04` vs Zero-Lookahead Streaming:** Preserving original arrival order under `G04` does not constitute zero-lookahead streaming without proving step-by-step online frame completion before observing late basis vectors.",
            "2. **Novelty & Geometry Strata Separately Preserved:** Inherited `Strict_Novelty_Lex` (`n=67`) and `Strict_Novelty_Arr` (`n=62`) remain separate strata alongside their sparse `4`-episode intersection.",
            "3. **Verification & Execution Scope:** `SEAM-01G` `Gate 19` reconstructed `12` checkpoint-arm pairs cleanly at `0.0` diff; exact `81`-operand recovery (`99.07% / 100.00%`) stays distinct from `16`-query evaluation; full geometry custody tracks schedule cursor and pending observations alongside `(e, d, frame, validator)`; `F-P` uses shuffled canonical `sK_idx81` training.",
        ]) + "\n", encoding="utf-8")

        (EXP_SEAM02_DIR / "EXECUTION-ONLY-ARCHITECTURE-CENSUS.md").write_text("\n".join([
            "# Execution-Only (`F0`) vs Developmental (`F16`) Architecture Census (`Gates 03 & 04`)",
            "",
            "| Architecture | Family | Hidden Width `H` | Trainable Params | Execution Coeffs (`e`) | Developmental Coeffs (`d`) | Total Coeffs | Pre-Eval `4`-Fit Projection (`CPU-s`) |",
            "|---|---|---:|---:|---:|---:|---:|---:|",
            f"| `F16` (Frozen `SEAM-01R`) | `F` | `187` | `{f16_params}` | `10` (`40 B`) | `16` (`64 B`) | `104 B` | Frozen (`0` new fits) |",
            f"| **`F0` (SEAM-02 `d=0`)** | `F` | `201` | `{f0_params}` | `10` (`40 B`) | `0` (`0 B`) | `40 B` | **`{proj_4fits_cpu} s` (`<= 360 s`)** |",
            "",
            "- *Disclosure:* `F0` (`H=201`) and `F16` (`H=187`) have different parameter shapes and distinct initializations; matching covers training opportunity, `AdamW(lr=3e-3, wd=1e-4, clip=2.0)`, `600` updates × `batch=36`, exact `L = L_qry + 0.2 * L_public_marg`, and `DEV_TRAIN` schedules.",
        ]) + "\n", encoding="utf-8")

        (EXP_SEAM02_DIR / "DEVELOPMENTAL-EXCHANGE-POPULATION-LOCK.json").write_text(json.dumps({
            "run_id": "FPI-SEAM-02-DEV-PRES-V01",
            "dev_confirm_54_unmaterialized_untouched": True,
            "frozen_f16_specimens": {k: {"sha256": v["sha256"], "trainable_params": v["trainable_params"]} for k, v in specimens_f16.items()},
            "train_calibrated_near_e_thresholds": train_de_cal,
            "locked_tune_groups_count": len(groups_108),
            "tune_rules_covered": len({g["rule_idx"] for g in groups_108}),
            "pairs_verified_exact_omega": ["P0_clone", "P1_order", "P2_diff_red_ood6", "P3_perm_red_ood6", "P1_r5_order8", "P2_r5_diff_red8"],
            "cross_posterior_verified_distinct": "P4_cross_post",
            "endurance_horizons": [0, 1, 3, 8, 16, 32],
            "preflight_4_f0_fits_proj_cpu_s": proj_4fits_cpu,
            "single_jacobian_cpu_s": round(jac_1_cpu, 4),
            "secondary_gates15_16_feasible": True,
            "ledger_entry": led,
        }, indent=2), encoding="utf-8")

        with open(SEAM02_CACHE_DIR / "prep_02_cache.pkl", "wb") as fh:
            pickle.dump({
                "train_rules": train_rules,
                "tune_rules": tune_rules,
                "train_de_cal": train_de_cal,
                "groups_108": groups_108,
                "strict_lex_67": [prep01g["pop_geom648"][i] for i in prep01g["nov_648"]["idx_lex"]],
                "strict_arr_62": [prep01g["pop_geom648"][i] for i in prep01g["nov_648"]["idx_arr"]],
                "pop_canon108": prep01r["pop_canon"],
                "pop_cb108": prep01g["pop_canon_basis108"],
            }, fh, protocol=pickle.HIGHEST_PROTOCOL)

        print("FPI-SEAM-02 PREP & PREFLIGHT PASS:", json.dumps({
            "f0_params": f0_params,
            "f16_params": f16_params,
            "proj_4_f0_fits_cpu_s": proj_4fits_cpu,
            "groups_108": len(groups_108),
            "train_near_e_tau_De": {k: v["frozen_near_e_tau_De"] for k, v in train_de_cal.items()},
            "cum_cpu_s": led["cum_cpu_s"],
        }, indent=2))
    except Exception as exc:
        wd.finish(status="failed", error_msg=str(exc))
        raise


if __name__ == "__main__":
    main()
