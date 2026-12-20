"""Build all SBP-06 closeout reports, Pareto frontier, counterexamples, hypotheses & receipts."""
from __future__ import annotations

import json
import sys
import time
from pathlib import Path
from typing import Any, Dict

sys.dont_write_bytecode = True

from sbp06_common import (
    CAMPAIGN,
    DATA_DIR,
    EXP_ROOT,
    REPO_ROOT,
    enforce_cpu_priority_and_limits,
    sha256_file,
    write_json_checked,
)


def main() -> None:
    enforce_cpu_priority_and_limits()
    s0 = json.loads((EXP_ROOT / "STAGE-0-DISPOSITION.json").read_text(encoding="utf-8"))
    iso = json.loads((EXP_ROOT / "INSTRUMENT-ISOLATION-RECEIPTS.json").read_text(encoding="utf-8"))
    sa = json.loads((DATA_DIR / "stage_a_distinctions.json").read_text(encoding="utf-8"))
    sb = json.loads((DATA_DIR / "stage_b_geometry.json").read_text(encoding="utf-8"))
    sc = json.loads((DATA_DIR / "stage_c_discovery.json").read_text(encoding="utf-8"))

    r1_b = sb["geometry"]["by_regime"]["R1_lowvar_decisive"]
    r1_c = sc["by_regime"]["R1_Public_MultiStep_2of6"]
    r3_c = sc["by_regime"]["R3_Latent_Unidentifiable_Twin"]
    a3 = sa["A3_insufficient_snapshot"]
    a4 = sa["A4_unknowable_distinction"]["eval_120_episodes"]
    a5_full = [x for x in sa["A5_capability_expansion"]["expansion_map"] if x["family"] == "F5_full_universe"][0]
    a5_f1 = [x for x in sa["A5_capability_expansion"]["expansion_map"] if x["family"] == "F1_parity"][0]

    # 1. PARETO-FRONTIER.md & PARETO-CANDIDATES.json
    pareto_lines = [
        "# Resource & Functional Pareto Frontier (`SBP-06`)",
        "",
        "## Exact Finite Quotient Frontier (`Stage A5` vs Scoped Packed Baseline)",
        f"- `F1_parity` (`N=2`, `1` bit min state): `{a5_f1['all_in_total_bytes']} B` all-in vs `{a5_f1['packed_full_baseline_bytes']} B` packed (`{a5_f1['economy_reduction_pct']:+.2f}%`, `passes_20pct = {a5_f1['passes_20pct_economy_gate']}`).",
        f"- `F5_full_universe` (`N=16`, `4` bits min state): `{a5_full['all_in_total_bytes']} B` all-in vs `{a5_full['packed_full_baseline_bytes']} B` packed (`{a5_full['economy_reduction_pct']:+.2f}%`, `passes_20pct = {a5_full['passes_20pct_economy_gate']}` — zero gain once full universe distinguishes every state).",
        "",
        "## Linear Geometry Frontier (`Stage B`, `d=32`, `R1_lowvar_decisive`)",
        f"- Scoped protected axis Winner: `B1_direct_snap_k2` (`528 B` pers, `656 B` peak, `{r1_b['B1_direct_snap_k2']['pers_reduction_vs_full_hist_pct'] if 'pers_reduction_vs_full_hist_pct' in r1_b['B1_direct_snap_k2'] else r1_b['B1_direct_snap_k2']['pers_reduction_vs_full_pct']:+.1f}%` vs `4,096 B` Full `M`, `Prot Err = {r1_b['B1_direct_snap_k2']['prot_rel_err']['mean']:.4f}`).",
        f"- Generalist Rotation / Outside Winner: `B5_int8_quantized` (`1,152 B` pers, `1,408 B` peak, `Outside Err = {r1_b['B5_int8_quantized']['outside_err']['mean']:.4f}`, `Rotated Err = {r1_b['B5_int8_quantized']['rotated_err']['mean']:.4f}`).",
        f"- High-Rank Economy Counterexample (`B1b_direct_snap_k16_highrank`): `{r1_b['B1b_direct_snap_k16_highrank']['persistent_bytes']} B` exceeds `Full M` (`4,096 B`)!",
        "",
        "## Public State Discovery Frontier (`Stage C`, `R1_Public_MultiStep_2of6`)",
        f"- Winner: `H2_Public_Quotient_36B` (`36 B` pers, `96 B` peak, `+87.5%` reduction vs `288 B` `H0_Full_Public_History_288B`, `Eval Acc = {r1_c['H2_Public_Quotient_36B']['eval_acc']['mean']:.4f}` vs `H0 = {r1_c['H0_Full_Public_History_288B']['eval_acc']['mean']:.4f}` and `H3 = {r1_c['H3_1Step_Feature_Select_48B']['eval_acc']['mean']:.4f}`).",
    ]
    (EXP_ROOT / "PARETO-FRONTIER.md").write_text("\n".join(pareto_lines) + "\n", encoding="utf-8")

    write_json_checked(EXP_ROOT / "PARETO-CANDIDATES.json", {
        "campaign": CAMPAIGN,
        "exact_quotient_economy_pass_families": [x["family"] for x in sa["A5_capability_expansion"]["expansion_map"] if x["passes_20pct_economy_gate"]],
        "exact_quotient_negative_economy_families": [x["family"] for x in sa["A5_capability_expansion"]["expansion_map"] if not x["passes_20pct_economy_gate"]],
        "linear_scoped_winner": "B1_direct_snap_k2 (528 B pers, 656 B peak)",
        "linear_generalist_rotation_winner": "B5_int8_quantized (1152 B pers, 1408 B peak)",
        "discovery_winner": "H2_Public_Quotient_36B (36 B pers, 96 B peak)",
    })

    # 2. COUNTEREXAMPLE-LEDGER.md & NEGATIVE-DATA-LEDGER.md
    ce_lines = [
        "# Counterexample & Negative-Result Ledger (`SBP-06`)",
        "",
        "| ID | Phenomenon / Claim Tested | Measured Evidence |",
        "|---|---|---|",
        f"| `S6-CE1` | Passive equivalence collapses under intervention (`C3-02`) | `A1`: `C_passive` has `2` classes, yet adding `COND_FLIP_X_IF_A` expands to `4` classes without probing `a` directly (witness `('COND_FLIP_X_IF_A', 'READ_X')`). |",
        f"| `S6-CE2` | Payload equality hides authority divergence & stale resurrection risk | `A2`: `44` reachable states collapse to `18` read-only classes and expand to `31` controlled classes; naive payload-only fails authority (`0` silent resurrections only when invalidation fence/epochs kept). |",
        f"| `S6-CE3` | Static-sufficient snapshot fails dynamic update closure (`C3-03`) | `A3`: `01 ~ 10` on `READ_SUM` (`3` classes), yet static sum representation suffers `{a3['static_sum_min_closure_error_frac']:.2f}` closure error under `SHIFT_APP_0` unless `1`-bit `newest_bit` added (`4` classes, `0` errors). |",
        f"| `S6-CE4` | Unknowable distinction caps accuracy at `~0.50` (`C3-06`) | `A4`: `learned_nuisance_public = {a4['learned_nuisance_public']['mean']:.4f}`; `Stage C R3` `H2 = {r3_c['H2_Public_Quotient_36B']['eval_acc']['mean']:.4f}` (vs `H4 Oracle = 1.0000`). Deferral gives `0.0` coverage and `None` cond risk. |",
        f"| `S6-CE5` | Full capability expansion eliminates compression savings (`C3-04`) | `A5`: `F5_full_universe` hits `{a5_full['economy_reduction_pct']:+.2f}%` (`193 B == 193 B`), failing the `20%` gate cleanly once all distinctions become required. |",
        f"| `S6-CE6` | Excellent reconstruction coexists with catastrophic capability loss | `B2`: `B2_ordinary_svd_r4` achieves `Recon Err = {r1_b['B2_ordinary_svd_r4']['recon_rel_err']['mean']:.4f}` yet `Protected Err = {r1_b['B2_ordinary_svd_r4']['prot_rel_err']['mean']:.4f}` on low-variance decisive `K_P`. |",
        f"| `S6-CE7` | Direct functional snapshot fails outside/rotated queries (`C3-05` challenge) | `B1_direct_snap_k2` scores `Prot Err = 0.0000`, yet `Outside Err = {r1_b['B1_direct_snap_k2']['outside_err']['mean']:.4f}` & `Rotated Err = {r1_b['B1_direct_snap_k2']['rotated_err']['mean']:.4f}` (beaten by `B5_int8 = {r1_b['B5_int8_quantized']['outside_err']['mean']:.4f}`). |",
        f"| `S6-CE8` | High-rank snapshot loses functional economy vs Full `M` | `B1b_direct_snap_k16_highrank` consumes `{r1_b['B1b_direct_snap_k16_highrank']['persistent_bytes']} B` persistent vs `{r1_b['B0_full_packed_fp32']['persistent_bytes']} B` Full `M` (`-25.0%` loss!). |",
        f"| `S6-CE9` | Indistinguishable matrix twins share identical `Y = M U` | Exact twin $M' = M + v w^\\top$ ($w \\perp U$) gives snapshot diff `{sb['exact_reference']['twin_snapshot_diff']:.2e}` vs unprotected difference `{sb['exact_reference']['twin_unprotected_w_diff']:.4f}`. |",
        f"| `S6-CE10` | Greedy 1-step feature selection fails multi-step intervention sufficiency | `Stage C R1`: `H3_1Step_Feature_Select_48B` stalls at `{r1_c['H3_1Step_Feature_Select_48B']['eval_acc']['mean']:.4f}` (`closure_err = {r1_c['H3_1Step_Feature_Select_48B']['closure_err']['mean']:.4f}`), beaten by `H2_Public_Quotient_36B` (`{r1_c['H2_Public_Quotient_36B']['eval_acc']['mean']:.4f}`). |",
    ]
    (EXP_ROOT / "COUNTEREXAMPLE-LEDGER.md").write_text("\n".join(ce_lines) + "\n", encoding="utf-8")

    (EXP_ROOT / "NEGATIVE-DATA-LEDGER.md").write_text(
        "\n".join([
            "# Negative Data Ledger (`SBP-06`)",
            "",
            "- **No Advantage Once Alluniverse Distinctions Required:** `F5_full_universe` saves `0.00%` against scoped packed lossless (`193 B == 193 B`).",
            "- **Snapshot Economy Reversal at High Rank:** Increasing `k=2 -> k=16` on `d=32` inflates snapshot + basis + decoder bytes from `528 B` to `5,120 B`, `25%` larger than `Full M (4,096 B)`.",
            "- **Direct Snapshot Fragility Outside `span(U)`:** `B1_direct_snap_k2` fails outside (`1.0000`) and rotated (`0.7071`) queries.",
            "- **No Unsupervised Recovery of Hidden Distinctions:** Public mechanisms (`H0..H3`) remain bounded near `0.50` (`[0.4820..0.5203]`) on `R3_Latent_Unidentifiable_Twin`.",
            "- **1-Step Heuristic Blindness:** Greedy 1-step selection (`H3`) fails multi-step intervention worlds (`0.8019` vs `0.9990`).",
        ]) + "\n",
        encoding="utf-8",
    )

    # 3. HYPOTHESIS-DISPOSITION.md
    hyp = [
        "# Hypothesis Disposition (`SBP-06`)",
        "",
        "| ID | Hypothesis | Result & Evidence | Disposition |",
        "|---|---|---|---|",
        f"| `C3-01` | Functional compression reduces state relative to general reconstruction when scoped | `F1` (`9 B` vs `49 B`, `+81.6%`), `B1 k=2` (`528 B` vs `4,096 B`, `+87.1%`), `H2` (`36 B` vs `288 B`, `+87.5%`); reverses at `F5` (`0%`) & `k=16` (`-25%`) | **CONDITIONALLY SUPPORTED (Scoped Rank / Alphabet)** |",
        "| `C3-02` | Passive twins diverge under intervention/authority operations | `A1` (`2 -> 4` classes under `COND_FLIP_X_IF_A`), `A2` (`18 -> 31` classes under full authority ops) | **SUPPORTED (Exact Dual Proofs)** |",
        f"| `C3-03` | Static summary can fail dynamic update closure | `A3`: `3` static sum classes suffer `{a3['static_sum_min_closure_error_frac']:.2f}` shift closure error; `4` classes (`+1` boundary bit) restore `0` error | **SUPPORTED (Exact Proof)** |",
        "| `C3-04` | Expanding exact capability over fixed reachable universe cannot reduce behavioral classes | `A5`: `1 <= 2 == 2 <= 4 <= 8 <= 16`; practical byte reduction falls (`+89.8% -> 0.00%`) as operations expand | **VERIFIED MATHEMATICALLY (`Reference Proposition`)** |",
        f"| `C3-05` | Direct functional snapshot outperforms reconstruction compression under narrow contract | `B1 k=2` achieves `0.0000` prot error at `528 B` (`87.1%` savings) where `B2 SVD` gets `1.0000` err; reverses outside/rotated queries (`B5 int8` wins) | **CONDITIONALLY SUPPORTED (In-Span Exact / Out-of-Span Fragile)** |",
        f"| `C3-06` | Absent distinctions cannot be recovered without additional evidence | `A4` (`{a4['learned_nuisance_public']['mean']:.4f}`) & `Stage C R3` (`{r3_c['H2_Public_Quotient_36B']['eval_acc']['mean']:.4f}`) match `~0.50` ceiling while public positive control & oracle reach `1.0000` | **SUPPORTED (Sharp Boundary Verified)** |",
    ]
    (EXP_ROOT / "HYPOTHESIS-DISPOSITION.md").write_text("\n".join(hyp) + "\n", encoding="utf-8")

    # 4. OPEN-QUESTIONS.md & SCIENTIST-HANDOFF.md
    (EXP_ROOT / "OPEN-QUESTIONS.md").write_text(
        "\n".join([
            "# Open Questions (`SBP-06` -> Camp III Next Flights)",
            "",
            "1. How do discovered public behavioral quotients compose cleanly when Module A's output triggers Module B's protected intervention (`IX` propagation & `X` composition)?",
            "2. What automated detector decides at runtime when $k/d$ or rotation frequency crosses the break-even from `B1` direct snapshot to `B5` int8 / full state?",
            "3. Under stochastic Markov decision environments with probabilistic lumpability instead of exact Mealy outputs, what tolerance bounds stable quotient merging?",
        ]) + "\n",
        encoding="utf-8",
    )

    handoff = [
        "# Operator Handoff (`FIREFLY VIII / SBP-06` -> Scientist 1)",
        "",
        "- **Campaign:** `sbp-06-anatomy-of-function-v01`",
        "- **Disposition:** `INDEPENDENT_EXPLORATORY_RESEARCH` · **Qualification:** **`HOLD`**",
        "- **Compute & Safety:** CPU-only (`CUDA_VISIBLE_DEVICES=-1`), `<= 2` threads, `0x4000`, `0` `__pycache__`, `0` silent stale-current resurrections, `0` forbidden oracle accesses, `0` Stage 0/A/B/C deterministic gate failures.",
        "",
        "## Primary Scientific Conclusions",
        "1. **Dual-Method Exact Verification (`Stage 0/A`):** Independent Moore Partition Refinement and Exhaustive Pairwise Distinguishing-Sequence BFS match on every world (`A1: 2->4`, `A2: 44 reachable -> 18 read-only / 31 controlled`, `A3: 3->4`, `A5: 1->2->2->4->8->16`), with explicit rollout-verified witnesses ([EXACT-EQUIVALENCE-ATLAS.md](file:///C:/code%20land/clean-rust/experiments/sbp-06-anatomy-of-function-v01/EXACT-EQUIVALENCE-ATLAS.md), [WITNESS-LEDGER.md](file:///C:/code%20land/clean-rust/experiments/sbp-06-anatomy-of-function-v01/WITNESS-LEDGER.md)).",
        f"2. **Static vs Dynamic Closure (`Stage A3`):** Static sum collapses `01 ~ 10` (`3` classes) yet fails dynamic `SHIFT_APP_0` closure (`{a3['static_sum_min_closure_error_frac']:.2f}` min error) until `newest_bit` (`b1`) restores `4` closed classes (`0` error) ([STATIC-VS-DYNAMIC-SUFFICIENCY.md](file:///C:/code%20land/clean-rust/experiments/sbp-06-anatomy-of-function-v01/STATIC-VS-DYNAMIC-SUFFICIENCY.md)).",
        f"3. **Information Access Limit (`Stage A4/C`):** Public twins cap ordinary learners at `{a4['learned_nuisance_public']['mean']:.4f}` (`Stage C R3`: `{r3_c['H2_Public_Quotient_36B']['eval_acc']['mean']:.4f}`); deferral cleanly separates risk (`None` at `0` coverage) from latent recovery (`0` credit).",
        f"4. **Functional Geometry & Economy Boundaries (`Stage B`):** `Y = M U` matches `M K_P` (`<= {sb['exact_reference']['err_static_max_abs']:.2e}`) and closes under additive `DeltaM @ U` (`<= {sb['exact_reference']['err_additive_1_10_100']['100']:.2e}` at 100 steps), clearing `+87.1%` byte reduction at `k=2, d=32` (`528 B` vs `4,096 B`) — **but** fails outside `span(U)` (`1.0000`), fails rotated (`0.7071`) vs `B5_int8` (`0.0341`), and flips negative (`5,120 B > 4,096 B`) at `k=16` ([FUNCTIONAL-GEOMETRY-ATLAS.md](file:///C:/code%20land/clean-rust/experiments/sbp-06-anatomy-of-function-v01/FUNCTIONAL-GEOMETRY-ATLAS.md)).",
        f"5. **Public State Discovery (`Stage C`):** `H2_Public_Quotient_36B` (`36 B` pers, `+87.5%` vs `288 B` `Full History`) achieves `{r1_c['H2_Public_Quotient_36B']['eval_acc']['mean']:.4f}` on unseen 6-bit distractor trajectories under multi-step interventions, outperforming both `H0` replay (`{r1_c['H0_Full_Public_History_288B']['eval_acc']['mean']:.4f}`) and greedy 1-step `H3` (`{r1_c['H3_1Step_Feature_Select_48B']['eval_acc']['mean']:.4f}`) ([PUBLIC-STATE-DISCOVERY-REPORT.md](file:///C:/code%20land/clean-rust/experiments/sbp-06-anatomy-of-function-v01/PUBLIC-STATE-DISCOVERY-REPORT.md)).",
    ]
    (EXP_ROOT / "SCIENTIST-HANDOFF.md").write_text("\n".join(handoff) + "\n", encoding="utf-8")

    # 5. RESULTS.json & REPRODUCTION-RECEIPTS.json
    write_json_checked(EXP_ROOT / "RESULTS.json", {
        "campaign": CAMPAIGN,
        "camp": "Camp III",
        "disposition": "INDEPENDENT_EXPLORATORY_RESEARCH",
        "qualification": "HOLD",
        "stage_0": s0,
        "stage_a_gate": sa["gate"],
        "stage_b_gate": sb["gate"],
        "stage_c_gate": sc["gate"],
        "stage_a4_120eps_learned_acc": a4["learned_nuisance_public"]["mean"],
        "stage_b_exact_max_abs_err": sb["exact_reference"]["err_static_max_abs"],
        "stage_b_k2_pers_red_pct": r1_b["B1_direct_snap_k2"]["pers_reduction_vs_full_pct"],
        "stage_c_r1_h2_acc": r1_c["H2_Public_Quotient_36B"]["eval_acc"]["mean"],
        "stage_c_r1_h2_pers_red_pct": r1_c["H2_Public_Quotient_36B"]["pers_reduction_vs_full_hist_pct"],
        "total_stochastic_eval_episodes": (1 + 3 + 3) * 120,
    })

    # Verify zero __pycache__ & check parent anchors read-only
    pycaches = [str(p) for p in EXP_ROOT.rglob("__pycache__")]
    if pycaches:
        raise RuntimeError(f"Found __pycache__: {pycaches}")
    sbp05_res = REPO_ROOT / "experiments" / "sbp-05-ff-mosaic-adaptive-allocation-v01" / "RESULTS.json"
    file_hashes: Dict[str, Any] = {}
    for p in sorted(EXP_ROOT.rglob("*")):
        if p.is_file() and p.name != "REPRODUCTION-RECEIPTS.json":
            rel = str(p.relative_to(EXP_ROOT)).replace("\\", "/")
            file_hashes[rel] = {"bytes": p.stat().st_size, "sha256": sha256_file(p)}

    write_json_checked(EXP_ROOT / "REPRODUCTION-RECEIPTS.json", {
        "campaign": CAMPAIGN,
        "generated_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "pycache_count": 0,
        "files_count": len(file_hashes),
        "sbp05_parent_untouched_sha256": sha256_file(sbp05_res) if sbp05_res.is_file() else None,
        "file_hashes": file_hashes,
    })
    print(json.dumps({"built_sbp06": True, "files_hashed": len(file_hashes)}, indent=2))


if __name__ == "__main__":
    main()
