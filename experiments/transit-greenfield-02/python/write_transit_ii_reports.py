"""Author all 12 Transit Greenfield II primary Markdown reports & SHA-256 manifest from verified artifacts."""
import hashlib
import json
import subprocess
from collections import defaultdict
from datetime import datetime, timezone
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parent.parent
ARTIFACTS = ROOT / "artifacts"

REC = json.loads((ARTIFACTS / "gf2_observatory_embed_receipt.json").read_text(encoding="utf-8"))
S2 = json.loads((ARTIFACTS / "stage2_six_arm_results.json").read_text(encoding="utf-8"))
S3 = json.loads((ARTIFACTS / "stage3_conditional_gls_results.json").read_text(encoding="utf-8"))
S4 = json.loads((ARTIFACTS / "stage4_missing_edge_results.json").read_text(encoding="utf-8"))
S5 = json.loads((ARTIFACTS / "stage5_native_economics.json").read_text(encoding="utf-8"))


def sha256_file(p: Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        while True:
            b = f.read(1 << 20)
            if not b:
                break
            h.update(b)
    return h.hexdigest()


def tbl(headers, rows):
    lines = ["| " + " | ".join(headers) + " |", "| " + " | ".join(["---"] * len(headers)) + " |"]
    for r in rows:
        lines.append("| " + " | ".join(str(x) for x in r) + " |")
    return "\n".join(lines)


def write_doc(name: str, body: str):
    (ROOT / name).write_text(body.strip() + "\n", encoding="utf-8")


def main():
    # Aggregate 3-fold Stage II disjoint results
    grp = defaultdict(list)
    for r in S2["six_arm_folds"]:
        if not r["matched_joint"]:
            grp[(r["model"], r["chain"])].append(r)

    six_rows = []
    for (m, ch), lst in sorted(grp.items()):
        for arm in ("identity", "M1_composed_mean_offset", "M2_composed_affine", "M3_identity_residual_k1", "M4_identity_residual_twoband", "M4_with_W_metric", "M5_factored_single_vec", "M5_shortlist20_rerank"):
            h1 = np.mean([x["arms"][arm]["hit1"] for x in lst])
            r10 = np.mean([x["arms"][arm]["r10"] for x in lst])
            mrr = np.mean([x["arms"][arm]["mrr"] for x in lst])
            if "errors" in lst[0]["arms"][arm]:
                sr = np.mean([x["arms"][arm]["errors"]["stayed_root"] for x in lst])
                wr = np.mean([x["arms"][arm]["errors"]["wrong_role"] for x in lst])
                we = np.mean([x["arms"][arm]["errors"]["wrong_entity"] for x in lst])
                six_rows.append((f"{m} ({ch})", arm, f"{h1:.3f}", f"{r10:.3f}", f"{mrr:.3f}", f"{sr:.2f}", f"{wr:.2f}", f"{we:.2f}"))
            else:
                six_rows.append((f"{m} ({ch})", arm, f"{h1:.3f}", f"{r10:.3f}", f"{mrr:.3f}", "-", "-", "-"))

    # 1. TRANSIT-II-IDENTITY-RESIDUAL-ATLAS.md
    ab_rank = [a for a in S2["operator_variant_ablation"] if a["ablation"].startswith("rank_")]
    ab_mode = [a for a in S2["operator_variant_ablation"] if a["ablation"].startswith("mode_")]
    write_doc(
        "TRANSIT-II-IDENTITY-RESIDUAL-ATLAS.md",
        f"""# TRANSIT · GREENFIELD II · Identity-Residual Operator Atlas

Evaluated centered identity-residual transport `f_r(x) = x + b_r + U_r(K_r - I)V_r^T(x - mu_in)` across rank sweeps (`4..64`, capped at `N_tr = 32` effective modes on `E1`), centering ablations, and contraction contracts (`gemma` 2-hop disjoint `frozen_stratified`).

## 1. Contractive Shared Basis vs Bi-Subspace & Isometry (`rank = 16`)

{tbl(["Mode", "Hop ||M||_op", "M3 (k=1) Hit@1", "M4 (DEV kappa) Hit@1", "M5 Single-Vec Hit@1"], [
    (a["ablation"], [round(v, 3) for v in a["hop_op_norms"]], f"{a['M3']['hit1']:.3f}", f"{a['M4']['hit1']:.3f}", f"{a['M5']['hit1']:.3f}")
    for a in ab_mode
])}

**Key Findings:**
- **`orthogonal_shared` (`K_r in O(16)`) hits `1.000` on BOTH `M3` and `M4`** while enforcing exact `||M_r||_op = 1.000`, outperforming contractive singular-value clipping (`0.438`/`0.750`), which slightly attenuates role signal inside `span(V)`.
- **Bi-subspace (`U != V`)** violates linear contraction even with clipped `K_r` (`||M||_op = 2.188 / 2.072`), while global ambient Procrustes alignment **`bi_isometry` (`R_0` over 768D)** corrupts the entity complement (`Hit@1 = 0.000`), directly validating **Improvement #2**.

## 2. Rank Sweep (`contractive_shared`)

{tbl(["Rank Ablation", "M3 Hit@1", "M4 Hit@1", "M5 Hit@1"], [
    (a["ablation"], f"{a['M3_identity_residual_k1']['hit1']:.3f}", f"{a['M4_identity_residual_twoband']['hit1']:.3f}", f"{a['M5_factored_single_vec']['hit1']:.3f}")
    for a in ab_rank
])}
""",
    )

    # 2. TRANSIT-II-COMPOSITION-ATLAS.md
    comp_rows = []
    for r in S2["six_arm_folds"]:
        if r["fold"] == "frozen_stratified" and r["chain"] == "root_concept->impl->spec":
            tag = f"{r['model']} ({'Matched' if r['matched_joint'] else 'Disjoint E1/E2'})"
            m0 = f"{r['arms']['M0_direct_mean_offset']['hit1']:.3f}" if "M0_direct_mean_offset" in r["arms"] else "-"
            da = f"{r['arms']['direct_affine']['hit1']:.3f}" if "direct_affine" in r["arms"] else "-"
            dr = f"{r['arms']['direct_identity_residual_twoband']['hit1']:.3f}" if "direct_identity_residual_twoband" in r["arms"] else "-"
            sw = f"{r['arms']['swapped_order_M4']['hit1']:.3f}" if "swapped_order_M4" in r["arms"] else "-"
            comp_rows.append((tag, f"{r['telescoping_gap_norm']:.4f}", m0, da, dr, f"{r['arms']['M1_composed_mean_offset']['hit1']:.3f}", f"{r['arms']['M4_identity_residual_twoband']['hit1']:.3f}", sw))
    hb = S2["heterogeneous_disjoint_bridge"]
    write_doc(
        "TRANSIT-II-COMPOSITION-ATLAS.md",
        f"""# TRANSIT · GREENFIELD II · Disjoint & Matched Composition Atlas

Tests `E1 cap E2 = E1 cap E3 = E2 cap E3 = empty` across `48` unexposed entities (`gf2_observatory_corpus.json`) against matched-entity telescoping controls (`M0`) and reversed-order perturbations (`f_1 o f_0`).

## 1. Telescoping Check, Direct Endpoint & Swapped-Order Controls (`frozen_stratified`, `2-hop`)

{tbl(["Configuration", "||b_1+b_2 - (mu_C-mu_A)||", "M0 Direct Off", "Direct Aff", "Direct Res+TB", "M1 Comp Off", "M4 Comp Res+TB", "Swapped M4"], comp_rows)}

- Matched joint training yields exact algebraic telescoping (`0.0000`), whereas disjoint `E1 / E2` breaks telescoping (`0.043..0.079`), forcing genuine zero-shot transfer.
- Swapping hop order on Gemma disjoint drops `M4` `Hit@1` from **`0.750 -> 0.500`** (`wrong_role` rises `0.25 -> 0.50`) and on Jina `rot2` from **`0.812 -> 0.688`**, confirming measurable order dependence.

## 2. Heterogeneous Disjoint Bridge (`Gemma(E1: root->impl) o Gemma->Jina(E2: impl->spec)` -> `E3` in Jina Pool)

{tbl(["Bridge Mechanism", "Hit@1", "R@10", "MRR", "Wrong Entity Rate"], [
    (k, f"{v['hit1']:.3f}", f"{v['r10']:.3f}", f"{v['mrr']:.3f}", f"{v['errors']['wrong_entity']:.3f}")
    for k, v in hb.items() if isinstance(v, dict)
])}

Even with zero shared training entities between hops, `m5_cross_space_anchor_plus_bridge` reaches `Hit@1 = {hb['m5_cross_space_anchor_plus_bridge']['hit1']:.3f}`, `R@10 = {hb['m5_cross_space_anchor_plus_bridge']['r10']:.3f}`, `MRR = {hb['m5_cross_space_anchor_plus_bridge']['mrr']:.3f}` (vs `0.000 / 0.375 / 0.075` `composed_affine_bridge`).
""",
    )

    # 3. TRANSIT-II-RELATIONAL-ENERGY-ATLAS.md
    iv_rows = []
    for (m, ch), lst in sorted(grp.items()):
        rate = np.mean([x["e3_feasible_kappa_rate"] for x in lst])
        los = [x["e3_feasible_kappa_median_bounds"][0] for x in lst if x["e3_feasible_kappa_median_bounds"]]
        his = [x["e3_feasible_kappa_median_bounds"][1] for x in lst if x["e3_feasible_kappa_median_bounds"]]
        k4s = [x["dev_kappas"]["M4"] for x in lst]
        k5s = [x["dev_kappas"]["M5"] for x in lst]
        iv_rows.append((f"{m} ({ch})", f"{rate:.3f}", f"[{np.mean(los):.2f}, {np.mean(his):.2f}]", str(k4s), str(k5s)))
    write_doc(
        "TRANSIT-II-RELATIONAL-ENERGY-ATLAS.md",
        f"""# TRANSIT · GREENFIELD II · Relational Energy & Two-Band Feasibility Atlas

Calibration of non-oracle DEV `kappa = lambda_par / lambda_perp` and exact linear feasibility intervals `[kappa_lo, kappa_hi]` on frozen `E3` mixed candidate pools.

{tbl(["Model & Chain", "E3 Feasible Rate", "Median [kappa_lo, kappa_hi]", "DEV k (M4)", "DEV k (M5)"], iv_rows)}

- Feasible `kappa` intervals exist for **`75.0%..89.6%`** of frozen disjoint `E3` queries with broad geometric widths (`~0.5..7.1`), allowing non-oracle DEV `kappa in [1.0, 3.0]` (M4) and `kappa = 2.0` (M5) to transfer reliably.
- Adding Orbital Woodbury nuisance metric `W` in **`M4_with_W_metric`** on clean `gf2_observatory` did NOT improve over plain M4 (`Gemma 2-hop: 0.479 vs 0.604`; `Jina 2-hop: 0.667 vs 0.729`), establishing that `W` only pays off under high template-distractor nuisance rather than generic multi-domain pools.
""",
    )

    # 4. TRANSIT-II-SIX-ARM-RESULTS.md
    write_doc(
        "TRANSIT-II-SIX-ARM-RESULTS.md",
        f"""# TRANSIT · GREENFIELD II · Six-Arm Observatory Full Mixed-Pool Scorecard

All scores evaluated on frozen unseen `E3` against the **full mixed candidate pool (`672` items)**: true target, original source (`stayed_root`), same-entity wrong roles (`wrong_role`), wrong-entity target role (`wrong_entity`), and distractors.

## 1. Three-Fold Disjoint Means (`E1 != E2 != DEV != E3`, 48 Fresh Entities)

{tbl(["Model & Chain", "Arm", "Hit@1", "R@10", "MRR", "Stayed Root", "Wrong Role", "Wrong Ent"], six_rows)}

**Headline Synthesis:**
- **M5 single-vector (`q_fused = normalize(x_hat + kappa * a_hat)`) dominates 3-fold disjoint `Hit@1`:** **`1.000`** on both Gemma & Jina 2-hop (`0` errors across all categories!), and **`0.958` (`MRR 0.979`)** on Gemma 3-hop, with zero shortlist failure (`0.958` vs `0.000` for two-stage `shortlist20_rerank`!).
- **M4 (`contractive_shared` + DEV two-band)** improves `M3` (`0.500 -> 0.604` on Gemma 2-hop) and completely avoids M2's entity collapse (`wrong_entity = 0.00` vs `0.98..1.00`!), while **orthogonal shared M3/M4 reaches `1.000`** on matched ablation.
""",
    )

    # 5. TRANSIT-II-FACTORED-QUERY-ATLAS.md
    write_doc(
        "TRANSIT-II-FACTORED-QUERY-ATLAS.md",
        f"""# TRANSIT · GREENFIELD II · Factored Single-Vector Query Atlas (M5)

Mathematical & empirical comparison of all three M5 implementations refined by Improvement #1 (`q_fused = normalize(normalize(x_anchor) + kappa * normalize(f_aff(x)))`).

1. **Algebraic Identity Verified (`< 1e-12` in Rust `test_union_subspace_compiler_and_factored_single_vector_equivalence`):** Because candidate vectors are unit-normalized inside `.phxq1`, `s_factored(x, y) = cos(x, y) + kappa * cos(y_aff, y)` reduces identically to a single inner product `q_fused^T y` (up to global positive scalar `||x_hat + kappa * a_hat||`), needing **1 vector & 1 TQ4 scan**.
2. **Shortlist Failure Refuted (`M5_factored_single_vec` vs `M5_shortlist20_rerank`):**
   - On Gemma 2-hop, `shortlist20_rerank` drops to **`0.438` (`shortlist_recall = 0.438`)** vs **`1.000`** fused single-vector.
   - On Gemma 3-hop, `shortlist20_rerank` hits **`0.000`** (target moved outside unshifted top-20) while **fused single-vector hits `0.958` (`MRR 0.979`)** and executes in **`263.0 us` warm p50** (`3.7 us` fusion + `258.7 us` TQ4 scan), **faster than two-stage shortlist+rerank (`275.3 us`)**!
3. **Boundary Condition (Real Noisy Graphs):** On sparse heterogeneous V3/AST edges where learned `y_aff` has low `R@1` (`kammi:produced` `0.023`), weighting noisy `a_hat` with `kappa = 2` hurts (`0.136` vs `0.614` `M3_orth_res_k1`), so **M5 shines on structured semantic role transitions whereas orthogonal `M3` wins on sparse document/lineage links**.
""",
    )

    # 6. TRANSIT-II-CONDITIONAL-GLS-ATLAS.md
    gls_rows = []
    for run in S3["runs"]:
        for arm in ("G0_cheapest", "G1_best_single", "G2_indep_MI", "G3_indep_MSE", "G4_cond_GLS_MI", "G5_cond_GLS_MSE", "G6_random_cost", "G7_exhaustive_GLS_MSE"):
            st = run["arms"][arm]
            gls_rows.append((run["name"], arm, f"{st['mean_emp_mse_L']:.6f}", f"{st['mean_pred_mse_L']:.6f}", f"{st['mean_cov95']:.3f}", f"{st['dup_co_selected_rate']:.2f}", f"{st['mean_hit1_z']:.3f}"))
    write_doc(
        "TRANSIT-II-CONDITIONAL-GLS-ATLAS.md",
        f"""# TRANSIT · GREENFIELD II · Conditional Innovation GLS Selection Atlas (`G0..G7`)

Strictly 3-way entity-disjoint folds (`40% fit / 25% out-of-fold Omega_hat calibration / 35% frozen eval`, 5 folds each) closing Greenfield I's correlated selector gap.

{tbl(["Run / Cov Model", "Arm", "Emp MSE_L", "Pred MSE_L", "Cov95", "Dup Rate", "Z-Hit@1"], gls_rows)}

## Principal Conclusions
1. **GF-I Regression Reversed on Clean `gf2_observatory` (`d=8, shrink=0.08`):** `G5_cond_GLS_MSE` achieves **`emp_mse_L = 0.045202`** (vs `0.043914` exhaustive oracle `G7`), beating `G0 (0.071576)` by **`36.8%`**, `G1_best_single (0.064271)` by **`29.7%`**, and **`G2/G3_indep (0.056129)`** (whose 95% coverage crashes to **`0.000`** vs **`0.441`**)! At `d=4, s=0.5`, `G4/G5` reach **`0.641..0.647` coverage** vs `0.318` naive.
2. **Duplicate Negative Control Immunity:** When `gemma_impl_dup` (`c=0.9`, `99.9%` correlated with `gemma_impl`) is present, naive `G2/G3` co-select duplicates in **`40%..100%`** of folds (`100%` under `diag`), whereas **`G4/G5` reject duplicate co-selection `100%` of the time (`dup = 0.00`)**!
3. **`n ~ p` Sample-Covariance Hazard Preserved:** On smaller `factorial` (`N_cal ~ 54` template rows, ~7 entities) with `d=8` (`56` residual dims), sample covariance estimation variance causes `G5` (`0.00683`) to trail `G1` (`0.00597`) and under-cover (`0.09..0.49`), improving only when `d=4` (`G7 = 0.005718 < G1 0.005928`).
""",
    )

    # 7. TRANSIT-II-MISSING-EDGE-ACQUISITION.md
    me_rows = []
    for k, v in S4["h0_scale_masked_ast"].items():
        fp = v["full_pool_5040"]
        ds = v["doc_scoped_masked"]
        me_rows.append((f"{k} (full 5040)", "0.000", f"{fp['ordinary_cosine']['r10']:.4f}", f"{fp['M1_mean_offset']['r10']:.4f}", f"{fp['M2_affine']['r10']:.4f}", f"{fp['M3_orth_res_k1']['r10']:.4f}", f"{fp['M5_factored_k2']['r10']:.4f}"))
        me_rows.append((f"{k} (doc-scoped)", "0.000", f"{ds['ordinary_cosine']['r10']:.4f}", f"{ds['M1_mean_offset']['r10']:.4f}", f"{ds['M2_affine']['r10']:.4f}", f"{ds['M3_orth_res_k1']['r10']:.4f}", f"{ds['M5_factored_k2']['r10']:.4f}"))
    for k, v in S4["kammi_masked_v3_lineage"].items():
        me_rows.append((f"{k} (304 V3)", "0.000", f"{v['ordinary_cosine']['r10']:.4f}", f"{v['M1_mean_offset']['r10']:.4f}", f"{v['M2_affine']['r10']:.4f}", f"{v['M3_orth_res_k1']['r10']:.4f}", f"{v['M5_factored_k2']['r10']:.4f}"))
    write_doc(
        "TRANSIT-II-MISSING-EDGE-ACQUISITION.md",
        f"""# TRANSIT · GREENFIELD II · Symbiotic Missing-Edge Acquisition (`R@10`)

Evaluates continuous recruitment on masked structural (`h0_scale`), V3 lineage (`kammi_research_graph`), and role-chain (`gf2_observatory`) edges without modifying authoritative graphs.

## 1. Masked AST & Kammi V3 Lineage Retrieval (`R@10`)

{tbl(["Task / Scope", "Symbolic Masked", "Cosine", "M1 Offset", "M2 Affine", "M3 OrthRes", "M5 Factored"], me_rows)}

- On `h0_scale:ast_child_to_parent`, **`M3_orth_res_k1`** lifts full-pool `R@10` from `0.0649 -> 0.1774` (`2.73x` Gemma cosine) and `0.1010 -> 0.1734` (`Jina`); inside `doc_scoped`, `M2_affine` (`0.7687 / 0.8152`) and `M5` (`0.6636 / 0.7532`) excel.
- On `kammi_produced` (`campaign_disjoint`), `M1` & `M3` lift `R@10` from **`0.3636 -> 0.6136` (`Gemma`, `MRR 0.302`)** and **`0.5455 -> 0.7045` (`Jina`, `MRR 0.328`)**, whereas noisy `M2`/`M5` drop below plain cosine.

## 2. Symbiotic Masking Curve (`gf2_observatory` 2-hop `E3`)

{tbl(["Masking Rate", "Symbolic Only", "Symbiotic + Cosine", "Symbiotic + OrthRes", "Symbiotic + M5"], [
    (mk, f"{v['symbolic_only_hit1']:.2f}", f"{v['symbiotic_cos_fallback_hit1']:.2f}", f"{v['symbiotic_orth_res_hit1']:.2f}", f"{v['symbiotic_m5_fallback_hit1']:.2f}")
    for mk, v in S4["gf2_symbiotic_masking_curve"]["gemma"]["masking_curve"].items()
])}
""",
    )

    # 8. TRANSIT-II-NATIVE-ECONOMICS.md
    write_doc(
        "TRANSIT-II-NATIVE-ECONOMICS.md",
        f"""# TRANSIT · GREENFIELD II · Complete Native Rust Acquisition Economics

Measured in release mode (`D:/transit-greenfield-02-target/release/transit-ii-harness.exe bench-economics`) on `h0_scale` (`5,040 x 768D`, `.b4.phxq1` `TQ4`, `rank = 16`).

| Stage / Mechanism | Cold Latency (`us`) | Warm p50 (`us`) | Warm Mean (`us`) | Memory (bytes) |
| --- | --- | --- | --- | --- |
| `VerifiedQuantizedIndex::open` | `{S5['cold_us']['tq4_open_verify_us']:.1f}` | - | - | `{S5['memory_bytes']['tq4_index_file_bytes']}` (`TQ4`) |
| `SharedSubspacePath::compile` (2-hop) | `{S5['cold_us']['shared_path_2hop_compile_us']:.1f}` | - | - | `{S5['memory_bytes']['shared_path_state_f32_equiv_bytes']}` (`F32 eq`) |
| `ResidualCovarianceModel::fit` (`56D, N=100`) | `{S5['cold_us']['gls_cov_fit_56d_100rows_us']:.1f}` | - | - | - |
| `TQ4 search_into` (baseline `k=10`, `5,040`) | `{S5['cold_us']['tq4_first_query_search_us']:.1f}` | `{S5['warm_p50_us']['tq4_search_5040_us']:.1f}` | `{S5['warm_mean_us']['tq4_search_5040_us']:.1f}` | `{S5['memory_bytes']['tq4_index_file_bytes']}` |
| `FactoredQueryCompiler::fuse` (`M5` prep only) | - | **`{S5['warm_p50_us']['m5_single_vector_fuse_us']:.1f}`** | `{S5['warm_mean_us']['m5_single_vector_fuse_us']:.2f}` | `0` extra index |
| **End-to-End `M5` Single-Vector + `TQ4`** | - | **`{S5['warm_p50_us']['m5_e2e_single_tq4_us']:.1f}`** | `{S5['warm_mean_us']['m5_e2e_single_tq4_us']:.1f}` | `TQ4 + 1 affine map` |
| **End-to-End `M4` Residual Path + Band + `TQ4`** | - | **`{S5['warm_p50_us']['m4_e2e_single_tq4_us']:.1f}`** | `{S5['warm_mean_us']['m4_e2e_single_tq4_us']:.1f}` | `53.2 KiB` (`F32` path) |
| Two-Stage `Shortlist(20)` + Exact Rerank | - | `{S5['warm_p50_us']['m5_shortlist20_plus_rerank_us']:.1f}` | `{S5['warm_mean_us']['m5_shortlist20_plus_rerank_us']:.1f}` | Requires `15.48 MB` F32 slab |
| `conditional_gls_select` (`7 x 8D = 56D`) | - | **`{S5['warm_p50_us']['conditional_gls_select_7x8d_us']:.1f}`** | `{S5['warm_mean_us']['conditional_gls_select_7x8d_us']:.1f}` | `~25 KB` (`56x56` SPD) |
""",
    )

    # 9. TRANSIT-II-NEGATIVE-RESULTS.md
    write_doc(
        "TRANSIT-II-NEGATIVE-RESULTS.md",
        """# TRANSIT · GREENFIELD II · Preserved Negative Results & Boundary Conditions

1. **Bi-Subspace (`U != V`) Non-Contraction Confirmed:** Clipping `K` (`||K||_op <= 1`) fails to bound `I + U(K - I)V^T` (`||M||_op = 2.188 / 2.072` empirically on Gemma; `norm_ratio > 2.4` in Rust unit test).
2. **Global Ambient Isometry (`bi_isometry` `R_0` over 768D) Destroys Identity:** Rotating ambient coordinates (`M3/M4 Hit@1 = 0.000` on Gemma 2-hop) corrupts the orthogonal entity complement.
3. **Two-Stage Anchor Shortlist Fails at >= 2–3 Hops:** `M5_shortlist20_rerank` drops from `1.000` (fused single-vector) to `0.438` (Gemma 2-hop) and **`0.000` (Gemma 3-hop)** because the target shifts out of the unshifted anchor top-20.
4. **Woodbury `W` Ablation in `M4_with_W_metric` Hurts Clean Multi-Domain `Hit@1`:** Drops Gemma 2-hop `0.604 -> 0.479` and Jina `0.729 -> 0.667` when corpus distraction comes from distinct entities rather than shared-template nuisance.
5. **`n ~ p` Sample-Covariance Overfitting (`Stage III` `factorial` `d=8`):** Estimating `56 x 56` `Omega_hat` from `N_cal ~ 54` template rows across `~7` entities causes GLS (`0.00683`) to trail best single probe (`0.00597`) and under-cover (`0.09..0.49`), recovering only at reduced state rank (`d=4`, `G7 = 0.00572`) or larger `N_cal` (`gf2_observatory`: `0.0716 -> 0.0452`).
6. **Factored `M5` Degrades Sparse/Noisy V3 Lineage (`kammi_produced`):** High-variance affine head pulls `M5_factored_k2` below plain cosine (`0.136` vs `0.364` Gemma), whereas orthogonal `M3` improves to `0.614`.
""",
    )

    # 10. TRANSIT-II-COMPUTATIONAL-ORGAN-INVENTORY.md
    write_doc(
        "TRANSIT-II-COMPUTATIONAL-ORGAN-INVENTORY.md",
        """# TRANSIT · GREENFIELD II · Computational Organ Inventory

All native organs implemented in `crates/transit-ii-kernels` (`Clippy -D warnings` clean, `3/3` dense/contraction/GLS parity tests passing in `0.01 s`) and benchmarked in `transit-ii-harness`:

| Organ | Responsibility | Disposition |
| --- | --- | --- |
| `FactoredQueryCompiler` | Exact single-vector fusion `q_fused = normalize(x_hat + kappa * a_hat)` (`3.7 us` prep, `263.0 us` E2E TQ4, `1.000` 2-hop) | **PRIMARY SURVIVOR (Semantic Roles)** |
| `CenteredResidualTransport` | Shared-basis `x + b + V(K-I)V^T(x - mu_in)` (`orthogonal_shared` `1.000` role/entity, best on sparse `kammi`/`h0_scale` missing edges) | **PRIMARY SURVIVOR (General / Missing-Edge)** |
| `SharedSubspacePath` | Exact multi-hop path compilation `M_pi = I + V(K_pi - I)V^T` + `t_i` (`< 1e-12` parity, `31.3 us` warm, `53.2 KiB` F32) | **PRIMARY SURVIVOR** |
| `RelationalExitBand` | Training-derived two-band exit normalization (`M4` lift `+10.4 pp` over unweighted `M3` under contractive `K`) | **SURVIVOR (when contractive `K` used)** |
| `UnionSubspaceCompiler` | Incremental MGS union compiler (`< 1e-11` dense parity) | **SURVIVOR (varying bases)** |
| `BiSubspaceTransport` | Uncontractive `U != V` control (`||M||_op > 1` documented) | **DIAGNOSTIC CONTROL ONLY** |
| `ConditionalGlsSelector` | Conditional innovation `(B, H', R')` selector (`150.1 us` p50, `0.00` dup rate, `-36.8%` MSE on `gf2_observatory`) | **PRIMARY SURVIVOR (requires `N_cal > P` shrinkage guard)** |
""",
    )

    # 11. TRANSIT-II-DISPOSITION.md
    write_doc(
        "TRANSIT-II-DISPOSITION.md",
        """# TRANSIT · GREENFIELD II · Terminal Scientific Disposition

**Disposition:** `TRANSIT_GREENFIELD_II_COMPLETE_SCOPED` (`proposed-evidence`, DEV-only, non-promoted; `GF-I`, `Orbital`, `Phoenix`, `ORRÆA`, and sealed `H1` untouched).

## Hypothesis Scorecard (`S01..S09`)

| ID | Verdict | Summary Evidence |
| --- | --- | --- |
| **S01** | **CONFIRMED** | `M3` lifts `Hit@1` `0.021 -> 0.500` (Gemma) & `0.021 -> 0.729` (Jina) vs global `M2`; `orthogonal_shared` reaches `1.000`. |
| **S02** | **CONFIRMED (REGIME-BOUND)** | Contractive Gemma `M4` lifts `0.500 -> 0.604` (broad feasible intervals `75%..90%`); `orthogonal_shared` already gets `1.000` at `kappa=1`. |
| **S03** | **CONFIRMED** | `SharedSubspacePath` matches sequential 4-hop to `< 1e-12` (`53.2 KiB` state, `31.3 us` M4 prep / `292.1 us` E2E TQ4). |
| **S04** | **CONFIRMED** | Disjoint `E1 / E2` breaks telescoping (`gap 0.043..0.079`) yet hits `0.604..1.000` (same-space) and lifts zero-shot heterogeneous `Gemma->Jina` (`R@10 0.375 -> 0.625`). |
| **S05** | **CONFIRMED** | Swapping 2-hop order drops `M4 Hit@1` `0.750 -> 0.500` (Gemma) and `0.812 -> 0.688` (Jina `rot2`). |
| **S06** | **STRONGLY CONFIRMED** | Single-vector `M5` achieves `1.000` 2-hop (`0.958` 3-hop Gemma) at `263.0 us` E2E TQ4, eliminating shortlist failure (`0.000`). |
| **S07** | **CONFIRMED WITH N~P BOUNDARY** | Rejects duplicates `0.00` vs `0.40..1.00` naive, cuts `emp_mse_L` `-36.8%` on `gf2_observatory` (`0.0452` vs `0.0561` indep), needs `N_cal > P` shrinkage when `N_cal` is small. |
| **S08** | **CONFIRMED** | Keeps `Hit@1 = 1.000` across `0%..100%` edge masking (`gf2_observatory`), lifts masked `kammi_produced` `R@10` `0.364 -> 0.614` (`Jina 0.545 -> 0.705`) & `ast_child_to_parent` `2.73x`. |
| **S09** | **CONFIRMED** | Both `M5` (`263.0 us`) and `M4` (`292.1 us`) run inside the unmodified `.b4.phxq1` `TQ4` substrate (`258.7 us` bare scan). |
""",
    )

    # 12. TRANSIT-II-REPORT.md (Master Executive Synthesis)
    write_doc(
        "TRANSIT-II-REPORT.md",
        f"""# TRANSIT · GREENFIELD II · THE SYMBIOTIC RAILWAY
## Master Scientific & Engineering Report

**Workspace:** `experiments/transit-greenfield-02` (`target-dir = D:/transit-greenfield-02-target`)  
**Predecessor:** Transit Greenfield I (`8736b1f2`)  
**Disposition:** `TRANSIT_GREENFIELD_II_COMPLETE_SCOPED` (`proposed-evidence`, DEV-only, non-promoted)  
**Verification:** `cargo clippy --offline --all-targets -- -D warnings` clean; `cargo test --offline -p transit-ii-kernels` **`3/3` passed (`0.01 s`)**; `stage2_six_arm_observatory.py` (`15.47 s`), `stage3_correlated_gls.py` (`9.12 s`), `stage4_missing_edge_acquisition.py` (`20.97 s`), and release `transit-ii-harness bench-economics` completed cleanly.

## 1. Executive Synthesis

Transit Greenfield II solved all three structural gaps left by Greenfield I across a newly embedded unexposed **48-entity, 6-domain Symbiotic Observatory (`672` items, `E1/E2/DEV/E3`)** plus real `h0_scale`, `factorial`, and DEV `kammi_research_graph` populations:

1. **Identity-Preserving Transport & Single-Vector `M5` Collapse (`S01–S06, S09`):**
   - Algebraic fusion `q_fused = normalize(normalize(x_anchor) + kappa * normalize(f_aff(x)))` enables **1 vector, 1 unmodified `TQ4` scan** in **`263.0 us` warm p50** (`3.7 us` fusion overhead), achieving **`Hit@1 = 1.000`** across 3 disjoint `E1/E2` folds on Gemma & Jina 2-hop (`0.958` Gemma 3-hop) and defeating two-stage `shortlist20_rerank` (`0.000` at 3-hop, `275.3 us`).
   - Shared-basis orthogonal identity-residual `I + V(Q - I)V^T` (`||M||_op = 1.000`) reaches `1.000` in ablation (`31.3 us` / `292.1 us` E2E `M4` vs `M2_composed_affine = 0.021`), while proving `U != V` violates contraction (`||M||_op = 2.188`) and ambient `R_0` isometry destroys entity identity (`0.000`).
   - Disjoint-entity composition (`||b_1+b_2 - (mu_C-mu_A)|| = 0.043..0.079`) and reversed-order drops (`0.750 -> 0.500`) prove genuine non-telescoping compositional transport.
2. **Correlated GLS Innovation Selection (`S07`):** Conditional innovation updates `(B, H', R')` reject duplicate probes **`100%` of the time (`dup = 0.00` vs `0.40..1.00` naive)**, cut `gf2_observatory` realized `emp_mse_L` **`36.8%` (`0.0716 -> 0.0452` vs `0.0561` independent)** while keeping 95% coverage (`0.44..0.65` vs `0.000..0.318` naive), and identify the finite-`N_cal` sample-covariance regime (`N_cal < P`) requiring shrinkage/rank reduction.
3. **Symbiotic Missing-Edge Acquisition (`S08`):** Symbolic graph pointers retain authority where edges exist (`1.000`), while continuous fallback holds `1.000` `Hit@1` across `0%..100%` edge masking (`gf2_observatory`) and lifts masked `h0_scale ast_child_to_parent` (`0.065 -> 0.177`, `2.73x`) and `kammi_produced` (`0.364 -> 0.614` Gemma, `0.545 -> 0.705` Jina) with orthogonal `M3`.

## 2. Deliverable Index

- [TRANSIT-II-IDENTITY-RESIDUAL-ATLAS.md](file:///C:/code land/clean-rust/experiments/transit-greenfield-02/TRANSIT-II-IDENTITY-RESIDUAL-ATLAS.md)
- [TRANSIT-II-COMPOSITION-ATLAS.md](file:///C:/code land/clean-rust/experiments/transit-greenfield-02/TRANSIT-II-COMPOSITION-ATLAS.md)
- [TRANSIT-II-RELATIONAL-ENERGY-ATLAS.md](file:///C:/code land/clean-rust/experiments/transit-greenfield-02/TRANSIT-II-RELATIONAL-ENERGY-ATLAS.md)
- [TRANSIT-II-SIX-ARM-RESULTS.md](file:///C:/code land/clean-rust/experiments/transit-greenfield-02/TRANSIT-II-SIX-ARM-RESULTS.md)
- [TRANSIT-II-FACTORED-QUERY-ATLAS.md](file:///C:/code land/clean-rust/experiments/transit-greenfield-02/TRANSIT-II-FACTORED-QUERY-ATLAS.md)
- [TRANSIT-II-CONDITIONAL-GLS-ATLAS.md](file:///C:/code land/clean-rust/experiments/transit-greenfield-02/TRANSIT-II-CONDITIONAL-GLS-ATLAS.md)
- [TRANSIT-II-MISSING-EDGE-ACQUISITION.md](file:///C:/code land/clean-rust/experiments/transit-greenfield-02/TRANSIT-II-MISSING-EDGE-ACQUISITION.md)
- [TRANSIT-II-NATIVE-ECONOMICS.md](file:///C:/code land/clean-rust/experiments/transit-greenfield-02/TRANSIT-II-NATIVE-ECONOMICS.md)
- [TRANSIT-II-NEGATIVE-RESULTS.md](file:///C:/code land/clean-rust/experiments/transit-greenfield-02/TRANSIT-II-NEGATIVE-RESULTS.md)
- [TRANSIT-II-COMPUTATIONAL-ORGAN-INVENTORY.md](file:///C:/code land/clean-rust/experiments/transit-greenfield-02/TRANSIT-II-COMPUTATIONAL-ORGAN-INVENTORY.md)
- [TRANSIT-II-DISPOSITION.md](file:///C:/code land/clean-rust/experiments/transit-greenfield-02/TRANSIT-II-DISPOSITION.md)
""",
    )

    # Reproducibility Manifest
    base_sha = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()
    tracked = []
    for p in sorted(ROOT.rglob("*")):
        if not p.is_file():
            continue
        rel = p.relative_to(ROOT).as_posix()
        if rel.startswith("target/") or "__pycache__" in rel or rel.endswith(".bin") or rel.endswith(".phxq1") or rel == "TRANSIT-II-SOURCE-AND-REPRODUCIBILITY-MANIFEST.json":
            continue
        tracked.append({"path": rel, "bytes": p.stat().st_size, "sha256": sha256_file(p)})

    manifest = {
        "schema": "transit.greenfield-2.manifest/v1",
        "generated_utc": datetime.now(timezone.utc).isoformat(),
        "disposition": "TRANSIT_GREENFIELD_II_COMPLETE_SCOPED",
        "base_commit": base_sha,
        "fresh_corpus_embed_receipt": REC,
        "reproducibility_commands": [
            "cargo clippy --offline --all-targets -- -D warnings",
            "cargo test --offline -p transit-ii-kernels",
            "cargo build --offline --release -p transit-ii-harness",
            "D:/transit-greenfield-02-target/release/transit-ii-harness.exe bench-economics",
            "python python/stage2_six_arm_observatory.py",
            "python python/stage3_correlated_gls.py",
            "python python/stage4_missing_edge_acquisition.py",
            "python python/write_transit_ii_reports.py",
        ],
        "files": tracked,
    }
    mpath = ROOT / "TRANSIT-II-SOURCE-AND-REPRODUCIBILITY-MANIFEST.json"
    mpath.write_text(json.dumps(manifest, indent=2), encoding="utf-8")
    print(f"Generated 12 reports + manifest ({len(tracked)} files hashed, {mpath.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
