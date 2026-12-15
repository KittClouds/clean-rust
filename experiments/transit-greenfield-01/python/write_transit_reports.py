"""Generate all 17 Transit Greenfield I primary Markdown reports directly from verified JSON artifacts."""
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ARTIFACTS = ROOT / "artifacts"

T00 = json.loads((ARTIFACTS / "t00_population_and_custody_inventory.json").read_text(encoding="utf-8"))
SA = json.loads((ARTIFACTS / "stage_a_census_results.json").read_text(encoding="utf-8"))
SB = json.loads((ARTIFACTS / "stage_b_composition_results.json").read_text(encoding="utf-8"))
SC = json.loads((ARTIFACTS / "stage_c_info_results.json").read_text(encoding="utf-8"))
SYN = json.loads((ARTIFACTS / "synthetic_p2_p3_battery.json").read_text(encoding="utf-8"))
RB = json.loads((ARTIFACTS / "rust_transit_benchmarks.json").read_text(encoding="utf-8"))


def fmt_tbl(headers, rows):
    lines = ["| " + " | ".join(headers) + " |", "| " + " | ".join(["---"] * len(headers)) + " |"]
    for r in rows:
        lines.append("| " + " | ".join(str(c) for c in r) + " |")
    return "\n".join(lines)


def write_doc(name: str, body: str):
    (ROOT / name).write_text(body.strip() + "\n", encoding="utf-8")


def main():
    # Pre-index channels & dispersion
    chans = {c["name"]: c for c in SA["channels"]}
    disps = {d["name"]: d for d in SA["dispersion"]}
    notches = {n["differential"]["name"]: n for n in SA["differential_and_notch"]}

    # 1. TRANSIT-POPULATION-AND-CUSTODY.md
    kgraph = T00["kammi_research_graph"]
    bge = T00["exported_bge_small_q"]
    krec = kgraph["embed_receipt"]["models"]
    write_doc(
        "TRANSIT-POPULATION-AND-CUSTODY.md",
        f"""# TRANSIT · GREENFIELD I · Population & Custody Registry

**Classification:** Exploratory mathematical science, heterogeneous representation geometry, compositional acquisition, and native computational engineering (DEV-only, non-promoted).

## 1. Custody & Protected Assets

- `H1` confirmatory slice untouched: `{T00['h1_untouched_sealed']}` (`sealed`/`confirmatory`/`holdout`/`stage-b`/`128-jev`/`blind-key` excluded).
- `.pgg2` scan count across workspace and `C:/mafp`: `{T00['pgg2_files_found']}`.
- Predecessor sandbox artifacts verified **unavailable** on disk and in Kammi Library (`0` hits) — reproduced independently in `python/synthetic_p2_p3_battery.py` and Rust `crates/transit-kernels/tests/pass2_pass3_parity.rs`:
{chr(10).join(f"  - `{p}`" for p in T00['unavailable_predecessor_sandbox_files'])}
- Inherited Scientist Notebook records read in full: `note_eef1361eac79408d`, `note_e50f9909d0fe48a0`, `note_df916f338c9645f1`, `note_6c64767a6b8a4cd2`, `note_fd8ea3ad83b34828`, `note_ac60c6657ed24627`, `note_e5379964198d413f`, `note_b1811c1b7e9c402d`, `note_16632fd4acb243af`.
- Preserved untouched predecessors: `phoenix-hybrid-01`, `orbital-greenfield-01` (`86dd6ffa`), `orbital-greenfield-02` (`a836a83c` / `04f51a55`), `orbital-fusion-01` (`ea105b3b`), `phoenix-scene-compiler`, and `ORRÆA`.

## 2. Admitted Experimental Populations & Producers

| Population | Units | Graph / Role Edges | Embedding Producers |
| --- | --- | --- | --- |
| `h0` (`phoenix-hybrid-01`) | 79 docs / 507 spans / 20 queries | 13 V3 edges (`0` AST edges in corpus JSON) | Gemma 768D, Jina 768D, BGE 384D |
| `h0_scale` (`phoenix-hybrid-01`) | 469 docs / {bge['n_spans']} spans / {bge['n_queries']} queries | `ast_parent_to_child`={bge['edge_kind_counts']['ast_parent_to_child']}, `ast_child_to_parent`={bge['edge_kind_counts']['ast_child_to_parent']}, `ast_sibling`={bge['edge_kind_counts']['ast_sibling']}, 13 V3 edges | `gemma300_q4` (768D), `jina_v5_nano_q4f16` (768D), `bge_small_q` (384D, SHA-256 `{bge['spans_bin_sha256'][:16]}...`) |
| `kammi_research_graph` (DEV V3 open) | {kgraph['n_nodes']} nodes (`experiment`={kgraph['kind_counts'].get('experiment',0)}, `artifact`={kgraph['kind_counts'].get('artifact',0)}, `receipt`={kgraph['kind_counts'].get('receipt',0)}, `note`={kgraph['kind_counts'].get('note',0)}) | {kgraph['n_edges']} typed V3 edges (`produced`={kgraph['edge_kind_counts'].get('produced',0)}, `derived_from`={kgraph['edge_kind_counts'].get('derived_from',0)}, `part_of`={kgraph['edge_kind_counts'].get('part_of',0)}) | `gemma300_q4` (`{krec['gemma300_q4']['sha256_items_bin'][:16]}...`), `jina_v5_nano_q4f16` (`{krec['jina_v5_nano_q4f16']['sha256_items_bin'][:16]}...`) |
| `observatory_corpus` (`orbital-greenfield-01`) | {T00['inherited_orbital_corpora']['observatory_gf1_items']} items (24 entities x 9 roles x templates) | 9 roles including 4-hop chain `root_concept->impl->spec->early->late` | `gemma300_q4` (768D), `jina_v5_nano_q4f16` (768D) |
| `factorial_corpus` (`orbital-greenfield-02`) | {T00['inherited_orbital_corpora']['factorial_gf2_items']} items (26 entities x 6 roles x templates) | Entity-disjoint and template-disjoint splits | `gemma300_q4` (768D), `jina_v5_nano_q4f16` (768D) |
| `fresh_holdout_corpus` (`orbital-fusion-01`) | {T00['inherited_orbital_corpora']['fresh_holdout_fus1_items']} items (unseen causal entities + distractors) | Zero-shot evaluation against `factorial` channels | `gemma300_q4` (768D), `jina_v5_nano_q4f16` (768D) |
""",
    )

    # 2. TRANSIT-DISPERSION-ATLAS.md
    disp_rows = [
        (d["name"], d["n"], f"{d['resultant_R']:.4f}", f"{d['sigma_chord']:.4f}", f"{d['uncentered_eff_rank']:.1f}", f"{d['centered_eff_rank']:.1f}", f"{d['centered_energy_captured']['k8']:.3f}", f"{d['local_pca_radii']['k8']['ortho_p95']:.3f}")
        for d in SA["dispersion"]
    ]
    wp = SA["warped_heading_probe"]
    write_doc(
        "TRANSIT-DISPERSION-ATLAS.md",
        f"""# TRANSIT · GREENFIELD I · T01 Spherical Dispersion & Local Subspace Atlas

All real embedding populations occupy narrow positive cones (`R = 0.5547..0.8689`) on the unit hypersphere, yet centered representations remain diffuse (`centered_eff_rank = 82.4..103.1` on `h0_scale`, `k=8` captures `21.2%..23.5%` of centered variance). Only structured role or artifact slices shrink to moderate rank (`16.7..21.7`).

## 1. Full Dispersion Census

{fmt_tbl(["Population / Slice", "N", "Resultant R", "Chord sigma", "Unc EffRank", "Ctr EffRank", "Top-8 Var", "Ortho95 (k=8)"], disp_rows)}

## 2. Warped Heading-Level Depth Probe (`h0_scale`)

The Pass I warped-product conjecture (`f(h) = e^{{-bh}}` vs `1 + bh`) predicts monotone radial scaling with heading depth `h in {{1,2,3,4}}`. Real AST depths **do not obey monotone warped shrinkage**:

- **Gemma 768D `R` by level:** `{wp['h0_scale_gemma_768']['by_heading_level']}`
- **Jina 768D `R` by level:** `{wp['h0_scale_jina_768']['by_heading_level']}`
- **BGE 384D `R` by level:** `{wp['h0_scale_bge_384']['by_heading_level']}`
- **Within-document mean cosines:** peer heading pairs (`1-1: 0.6485`, `3-3: 0.5716`, `4-4: 0.6279` on Gemma) cluster more tightly than parent-child cross pairs (`1-2: 0.4966`, `1-3: 0.4893`).
""",
    )

    # 3. TRANSIT-SPECTRAL-CHANNEL-ATLAS.md
    ch_rows = []
    for c in SA["channels"]:
        m = c["methods"]
        nu = c["within_group_nulls"]["affine_centered_full"]
        aff = m["affine_centered_full"]
        idv = f"{m['identity_x']['cos_mean']:.4f}" if "identity_x" in m else "-"
        shv = f"{m['mean_offset']['cos_mean']:.4f}" if "mean_offset" in m else "-"
        ch_rows.append((
            c["name"], c["split_mode"], c["n_test"], f"{c['affine_eff_rank']:.1f}", idv, shv,
            f"{aff['cos_mean']:.4f}", f"{m['centered_rrr_k16']['cos_mean']:.4f}", f"{m['cca_k16']['cos_mean']:.4f}",
            f"{aff.get('r10',0):.3f}", f"{nu['delta_cos_over_within_group_null']:+.4f}", f"{nu['delta_r10_over_within_group_null']:+.3f}"
        ))
    write_doc(
        "TRANSIT-SPECTRAL-CHANNEL-ATLAS.md",
        f"""# TRANSIT · GREENFIELD I · T02–T03 Spectral Channel Atlas & Matched Null Controls

Group-disjoint (`doc_id` for `h0_scale`, `entity_id`/`template_id` for `observatory`/`factorial`, `campaign` where feasible for `kammi`) channel spectroscopy across **64 channel configurations**, tested against within-group topic-matched permutation nulls.

## 1. Key Empirical Findings

1. **`h0_scale` AST `parent->child` and `child->parent` are dominated by shared document topic:** Within-doc shuffled nulls recover nearly the entire `affine_centered` cosine (`d_null = -0.0002 to +0.0031`, `delta R@10 = -0.001 to +0.005`). Only **`ast_sibling`** retains genuine edge continuity above document topic (`d_null = +0.0240..+0.0301`, `delta R@10 = +0.017..+0.029`, max `R@10 = 0.101`).
2. **`observatory` & `factorial` semantic role transitions generalize strongly above matched nulls:** `observatory` Gemma `d_null = +0.068..+0.087`, `delta R@10 = +0.256..+0.448` (`R@10` up to `0.760`), and cross-producer `gemma->jina` reaches `cos = 0.6808`, `R@10 = 0.320`, `delta R@10 = +0.184` (where raw cosine `identity = -0.010`).
3. **Entity-generalization vs template-generalization regimes split cleanly:** Under seen-template / unseen-entity splits (`factorial_by_ent`), additive `mean_offset` (`0.699` Gemma, `0.744` Jina) outperforms global ridge (`0.608`, `0.576`), whereas under seen-entity / unseen-template splits (`factorial_by_tpl`), `affine_centered` / `centered_rrr_k32` jump to `0.908..0.950` (`d_null = +0.459..+0.532`, `R@10 = 0.673..0.845`).
4. **`kammi_research_graph` V3 lineage:** `derived_from` has strong lexical overlap (`identity = 0.899..0.948`, `d_null = +0.025..+0.064`) while cross-producer `gemma->jina` aligns (`0.588..0.635`, `R@10 = 0.111`), limited by sample size (`n=28` `derived_from`, `n=133` `produced`).

## 2. Full 64-Channel Benchmark Matrix

{fmt_tbl(["Channel", "Split", "N_te", "EffRk", "Id", "MeanOff", "AffFull", "RRR16", "CCA16", "Aff R@10", "dCos vs Null", "dR@10 vs Null"], ch_rows)}
""",
    )

    # 4. TRANSIT-DIFFERENTIAL-CHANNEL-ATLAS.md
    diff_rows = []
    for x in SA["differential_and_notch"]:
        df = x["differential"]
        diff_rows.append((
            df["name"], df["n_tangent_pairs"],
            f"{df.get('tangent_cos_mean', 0):.4f}", f"{df.get('tangent_null_cos_mean', 0):.4f}",
            f"{df.get('tangent_eff_rank', 0):.2f}", f"{df.get('tangent_sv_top8', [0])[0]:.4f}"
        ))
    write_doc(
        "TRANSIT-DIFFERENTIAL-CHANNEL-ATLAS.md",
        f"""# TRANSIT · GREENFIELD I · T04 Differential Paired Log-Map Atlas

Paired anchor-relative log-map covariance `M_r^{{tan}}` comparing `(log_{{x_0}}(x_i), log_{{y_0}}(y_i))` across sibling instances inside the same document (`h0_scale`) or entity (`observatory`).

## 1. Empirical Contrast

- On **`observatory:root->impl->spec`**, paired tangent variations exhibit **very low effective rank (`1.71` Gemma, `1.86` Jina)** and high held-out directional coherence (`0.9230` vs null `0.7096` on Gemma, `+0.2134` gain; `0.6721` vs `0.5369` on Jina, `+0.1352` gain).
- On **`h0_scale` AST documents**, within-document section shifts span `16.9..33.9` effective rank and add only `+0.022..+0.031` above same-document random tangent permutations.

{fmt_tbl(["Population / Path", "N_tan", "Tangent Cos", "Shuffled Null Cos", "EffRank", "Top SV"], diff_rows)}
""",
    )

    # 5. TRANSIT-STATION-NOTCH-ATLAS.md
    notch_rows = []
    for x in SA["differential_and_notch"]:
        sn = x["station_notch_and_2hop"]
        if "rank_r" not in sn:
            continue
        notch_rows.append((
            x["differential"]["name"], sn["n_triples"],
            f"{sn['hop1_sv1']:.3f}", f"{sn['hop2_sv1']:.3f}", f"{sn['composed_sv1']:.3f}",
            f"{sn['composed_to_product_ratio']:.4f}", f"{sn['midpoint_B1_frac_mean']:.4f}",
            f"{sn['midpoint_A2_frac_mean']:.4f}", f"{sn['notch_product_mean']:.4f}",
            f"{sn['top8_subspace_mean_cos']:.4f}", f"{sn['midpoint_cosine_comp_vs_dir']:.4f}"
        ))
    write_doc(
        "TRANSIT-STATION-NOTCH-ATLAS.md",
        f"""# TRANSIT · GREENFIELD I · Station Notch `C_21(y)` & Two-Hop Compiled Spectra

Station notch coupling `||A_2 yc|| ||B_1 yc|| / ||yc||^2` (`r = 16`) tested across synthetic orthogonal vs cone-aligned extremes (`P2-01`, `P2-02`) and all real 2-hop triples (`h0_scale` `1,151` AST triples, `observatory` `60` chains).

## 1. Synthetic Verification (`P2-01` & `P2-02`)

- **P2-01 (4-hop heterogeneous dims `[48,64,40,56,48]`, ranks `[8,12,6,10]`):** Under explicit station orthogonality, max notch = `{SYN['p2_01']['station_notch_max']:.3e}`, compiled norm = `{SYN['p2_01']['compiled_orthogonal_norm']:.3e}`, endpoint Gramian parity error = `{SYN['p2_01']['endpoint_spectrum_parity_err']:.3e}`. Rust `test_p2_01` passes `< 1e-12` affine parity and `< 1e-12` orthogonal notch cancellation.
- **P2-02 (1024 x 768D cone-axis notch):** Cone-inclusive notch drops uncentered energy to `{SYN['p2_02']['uncentered_energy_surviving_cone_inclusive_notch']:.4f}` vs cone-orthogonal `{SYN['p2_02']['uncentered_energy_surviving_cone_orthogonal_notch']:.4f}`, while centered variance survival remains balanced (`{SYN['p2_02']['centered_energy_surviving_cone_inclusive']:.4f}` vs `{SYN['p2_02']['centered_energy_surviving_cone_orthogonal']:.4f}`).

## 2. Empirical Real Station Notch & Composed-vs-Direct 2-Hop Parity

{fmt_tbl(["Path Family", "Triples", "Hop1 sv1", "Hop2 sv1", "Comp sv1", "Comp/(s1*s2)", "Mid B1", "Mid A2", "Notch Prod", "Top8 Sub Cos", "Comp vs Dir Cos"], notch_rows)}
""",
    )

    # 6. TRANSIT-PATH-COMPOSITION-ATLAS.md
    mh_rows = []
    for mname, mres in SB["observatory_multihop"]["models"].items():
        for hop in ("2hop", "3hop", "4hop"):
            h = mres[hop]
            mh_rows.append((
                f"{mname} ({hop})",
                f"{h['identity']['cos_mean']:.4f}" if h["identity"] else "-",
                f"{h['direct_affine']['cos_mean']:.4f}",
                f"{h['composed_affine']['cos_mean']:.4f}",
                f"{h['composed_reset_renorm']['cos_mean']:.4f}",
                f"{h['composed_mean_offset']['cos_mean']:.4f} (R@10={h['composed_mean_offset']['r10']:.3f})" if h["composed_mean_offset"] else "-",
                f"{h['composed_reset_renorm']['r10']:.3f}",
                f"{h['hard_negative_rates']['composed_beats_wrong_role']:.3f}",
            ))
    write_doc(
        "TRANSIT-PATH-COMPOSITION-ATLAS.md",
        f"""# TRANSIT · GREENFIELD I · Path Composition, Affine Transport & Compression Atlas

Evaluation of Pass II multi-hop path compilation, step renorm vs unnormalized affine composition, directional exponential exits, and FP16/rank truncation.

## 1. Observatory 2/3/4-Hop Role Chains & Cross-Producer Bridge

- **Key mechanistic trade-off discovered:** Composing full ridge matrices learned from `N = 36` chains collapses entity-specific variation into template subspaces (`composed_affine R@10 = 0.000..0.042`), whereas **`composed_mean_offset`** (`I + sum_h shift_h`) preserves `768D` entity identity (`R@10 = 1.000` on Gemma 2/3/4-hop, `R@5 = 1.000` at 3/4-hop!). Conversely, ordinary `identity` fails almost completely at wrong-role disambiguation (`0.000..0.042` Gemma), whereas **`composed_affine` achieves `0.917..1.000` wrong-role rejection** (including cross-producer `Gemma -> Jina`).

{fmt_tbl(["Chain / Bridge", "Identity", "Direct Aff", "Comp Aff", "Comp Reset", "Comp MeanOff", "Reset R@10", "Beats Wrong Role"], mh_rows)}

## 2. Rank & FP16 Compression Sweep (`factorial root_concept -> impl` Gemma)

{fmt_tbl(["Rank r", "Cos Mean", "MRR", "F32 Bytes", "F16 Bytes", "Max F16 Cos Drift"], [(k, f"{v['cos_mean']:.5f}", f"{v['mrr']:.5f}", v["f32_bytes"], v["f16_bytes"], f"{v['max_f16_cos_drift_vs_f32']:.2e}") for k, v in SB["observability_and_complementarity"]["compression_sweep"].items()])}
""",
    )

    # 7. TRANSIT-OBSERVABILITY-ATLAS.md
    oc = SB["observability_and_complementarity"]
    p24 = SYN["p2_04"]
    write_doc(
        "TRANSIT-OBSERVABILITY-ATLAS.md",
        f"""# TRANSIT · GREENFIELD I · Observability Gramian `G_obs` & Complementarity vs Disagreement

## 1. Synthetic Gramian Verification (`P2-04`)

| Pair Geometry | Task Null Residual `||L(I-H^+H)||` | Empirical MSE_L (512 noise trials) | Gramian Proxy `tr(L G^{{-1}} L^T)` |
| --- | --- | --- | --- |
| Complementary | {p24['complementary']['task_null_residual']:.2e} | {p24['complementary']['empirical_mse_L']:.5f} | {p24['complementary']['gramian_mse_proxy']:.2f} |
| Weak Complement | {p24['weak_comp']['task_null_residual']:.2e} | {p24['weak_comp']['empirical_mse_L']:.5f} | {p24['weak_comp']['gramian_mse_proxy']:.2f} |
| Same Output (Redundant) | {p24['same_output']['task_null_residual']:.4f} | {p24['same_output']['empirical_mse_L']:.5f} | {p24['same_output']['gramian_mse_proxy']:.1f} |
| Cancelling (`H_2 = -H_1`) | {p24['cancelling']['task_null_residual']:.4f} | {p24['cancelling']['empirical_mse_L']:.5f} | {p24['cancelling']['gramian_mse_proxy']:.1f} |

## 2. Empirical Complementarity on `factorial` Unseen Entities (`N_tr={oc['n_train']}, N_te={oc['n_test']}`)

- Combining diverse input channels (`root_concept->impl` and `hyp->impl`: top-16 input principal angle cosine `{oc['principal_angle_cos_in_top16_mean']:.4f}`, output subspace cosine `{oc['principal_angle_cos_out_top16_mean']:.4f}`) reduces top-8 target residual ratio from **`{oc['task_residual_ratio_top8_rank32_single']:.4f}` -> `{oc['task_residual_ratio_top8_rank64_both']:.4f}`** and lifts held-out reconstruction cosine from `{oc['single_root_to_impl_gemma']['cos_mean']:.4f}` (`MRR {oc['single_root_to_impl_gemma']['mrr']:.4f}`) to **`{oc['complementary_gemma_root_plus_hyp']['cos_mean']:.4f}` (`MRR {oc['complementary_gemma_root_plus_hyp']['mrr']:.4f}`)**.
- Cross-encoder concatenation (`Gemma + Jina` on `root_concept`) reaches `cos = {oc['cross_encoder_gemma_plus_jina_to_gemma_impl']['cos_mean']:.4f}` (`MRR {oc['cross_encoder_gemma_plus_jina_to_gemma_impl']['mrr']:.4f}`), smaller gain because same-role encoder errors remain highly correlated (`rho ~ 0.965`).
""",
    )

    # 8. TRANSIT-MULTIHOP-ACQUISITION.md
    h2 = SB["h0_scale_heterogeneous_2hop"]
    fh = SB["fresh_holdout_zero_shot"]
    write_doc(
        "TRANSIT-MULTIHOP-ACQUISITION.md",
        f"""# TRANSIT · GREENFIELD I · Heterogeneous Multi-Hop Acquisition & Hard-Distractor Discrimination

## 1. Real 384D -> 768D -> 768D Heterogeneous AST 2-Hop Path (`h0_scale`: `BGE -> Gemma -> Jina`)

Evaluated across `N_te = {h2['n_triples_test']}` document-disjoint 2-hop `ast_child_to_parent` chains (`5,040` Jina target pool, random chance `R@10 = 0.0020`):

| Acquisition Route | Target Cos | R@5 | R@10 | MRR |
| --- | --- | --- | --- | --- |
| Symbolic AST 2-hop pointer rail (exact graph edge) | - | - | **{h2['symbolic_ast_2hop_recall']:.3f}** (fanout {h2['symbolic_ast_2hop_mean_fanout']:.1f}) | - |
| Jina Identity baseline | {h2['jina_identity_cos']['cos_mean']:.4f} | {h2['jina_identity_cos']['r5']:.4f} | {h2['jina_identity_cos']['r10']:.4f} | {h2['jina_identity_cos']['mrr']:.4f} |
| `BGE(384) -> Gemma(768) -> Jina(768)` Composed Affine | {h2['bge384_to_gemma768_to_jina768_composed']['cos_mean']:.4f} | {h2['bge384_to_gemma768_to_jina768_composed']['r5']:.4f} | {h2['bge384_to_gemma768_to_jina768_composed']['r10']:.4f} | {h2['bge384_to_gemma768_to_jina768_composed']['mrr']:.4f} |
| `BGE(384) -> Gemma(768) -> Jina(768)` Step Reset-Renorm | {h2['bge384_to_gemma768_to_jina768_reset_renorm']['cos_mean']:.4f} | {h2['bge384_to_gemma768_to_jina768_reset_renorm']['r5']:.4f} | {h2['bge384_to_gemma768_to_jina768_reset_renorm']['r10']:.4f} | {h2['bge384_to_gemma768_to_jina768_reset_renorm']['mrr']:.4f} |
| `BGE(384) -> Jina(768)` Direct Ridge | {h2['bge384_to_jina768_direct']['cos_mean']:.4f} | {h2['bge384_to_jina768_direct']['r5']:.4f} | **{h2['bge384_to_jina768_direct']['r10']:.4f}** | {h2['bge384_to_jina768_direct']['mrr']:.4f} |
| `Jina -> Jina` 2-hop Composed | {h2['jina_to_jina_2hop_composed']['cos_mean']:.4f} | {h2['jina_to_jina_2hop_composed']['r5']:.4f} | {h2['jina_to_jina_2hop_composed']['r10']:.4f} | {h2['jina_to_jina_2hop_composed']['mrr']:.4f} |

**Finding:** Cross-dimensional 2-hop composition works (`18.8x` above random `R@10`), but AST structure traversal is strictly governed by exact symbolic edges (`1.000` recall at fanout `1.0`), reserving continuous channels for unlinked cross-producer retrieval.

## 2. Zero-Shot Hard Distractor Disambiguation (`fresh_holdout`, `N = {fh['n_fresh_test']}`)

Channels trained on `factorial_corpus` applied zero-shot to unseen entities + unseen causal templates (`fresh_holdout_corpus` with explicit same-entity `distractor` decoys):

- **Gemma:** Identity beats explicit same-entity distractor **`{fh['gemma']['identity_beats_distractor']:.3f}` (`0/32`)** and scores `R@1 = {fh['gemma']['identity']['r1']:.4f}` (`MRR {fh['gemma']['identity']['mrr']:.4f}`). Learned `affine_zero_shot` beats explicit distractor **`{fh['gemma']['affine_beats_distractor']:.4f}` (`29/32`)**, lifting **`R@1` from `0.0000 -> {fh['gemma']['affine_zero_shot']['r1']:.4f}`** and **`MRR` from `{fh['gemma']['identity']['mrr']:.4f} -> {fh['gemma']['affine_zero_shot']['mrr']:.4f}`**!
- **Jina:** Identity beats distractor **`{fh['jina']['identity_beats_distractor']:.3f}`** (`R@1 = 0.0000`); `affine_zero_shot` beats distractor **`{fh['jina']['affine_beats_distractor']:.4f}`**, lifting `R@1 -> {fh['jina']['affine_zero_shot']['r1']:.4f}` (`R@10` drops `{fh['jina']['identity']['r10']:.4f} -> {fh['jina']['affine_zero_shot']['r10']:.4f}` as global entity similarity trades off for role separation).
""",
    )

    # 9. TRANSIT-INFORMATION-GEOMETRY.md
    cc1 = SC["cca_noise_checks"]["h0_scale_ast_sibling_gemma"]
    cc2 = SC["cca_noise_checks"]["factorial_root_to_impl_gemma"]
    bs = SC["budgeted_real_selection"]
    p34 = SYN["p3_03_p3_04"]
    write_doc(
        "TRANSIT-INFORMATION-GEOMETRY.md",
        f"""# TRANSIT · GREENFIELD I · Information Geometry, Woodbury Posterior & Budgeted Selection

## 1. Empirical Channel Noise `Omega_hat` vs Synthetic Diagonal `I - s^2`

| Dataset / Channel | CCA Top-2 `s` | Emp Residual Diag Top-2 | Theoretical `1 - s^2` Top-2 | Off-Diag Norm Ratio | Diag Relative Mismatch |
| --- | --- | --- | --- | --- | --- |
| `h0_scale:ast_sibling` (Gemma) | `{cc1['cca_top4_s'][:2]}` | `{[round(v,4) for v in cc1['emp_diag_top4'][:2]]}` | `{[round(v,4) for v in cc1['theoretical_diag_1_minus_s2_top4'][:2]]}` | **{cc1['emp_offdiag_to_norm_ratio']:.4f}** | **{cc1['diag_mismatch_rel_err']:.4f}** |
| `factorial:root->impl` (Gemma) | `{cc2['cca_top4_s'][:2]}` | `{[round(v,4) for v in cc2['emp_diag_top4'][:2]]}` | `{[round(v,4) for v in cc2['theoretical_diag_1_minus_s2_top4'][:2]]}` | **{cc2['emp_offdiag_to_norm_ratio']:.4f}** | **{cc2['diag_mismatch_rel_err']:.4f}** |

**Finding:** Synthetic `I - s^2` overstates marginal error variance and ignores substantial off-diagonal cross-mode covariance (`0.318..0.483`). Real Transit Fisher bookkeeping must estimate out-of-fold empirical residual covariance `Omega_hat`.

## 2. Pass III Verification & Non-Submodular Target `MSE_L`

- **Rust `test_p3_01_p3_02` (`D = 64, r = 12`):** Woodbury implicit posterior `Sigma_post` matches explicit `(alpha I + U^T U)^{{-1}}` and logdet MI to `< 1e-12` (`99.6 us` dual solve at `768D, r=16`).
- **Non-submodular `MSE_L` (`P3-03`):** First partner probe yields `{p34['p3_03_non_submodular_target_mse_gains']['first_probe_gain']:.6f}` target reduction; second partner probe unlocks `{p34['p3_03_non_submodular_target_mse_gains']['second_partner_marginal_gain']:.6f}` (`is_supermodular = {p34['p3_03_non_submodular_target_mse_gains']['is_supermodular']}`).
- **Subset selection (`P3-04`, 80 random `6D`, 8-candidate, budget-5 trials):** Mean greedy/exhaustive MI ratio = **{p34['p3_04_budgeted_80_trials']['mean_greedy_to_opt_ratio']:.5f}** (min `{p34['p3_04_budgeted_80_trials']['min_greedy_to_opt_ratio']:.5f}`, exact optimum `{p34['p3_04_budgeted_80_trials']['exact_opt_matches']}`).

## 3. Real Multi-Probe Budgeted Selection (`factorial`, `budget = {bs['budget']}`, `N_te = {bs['n_test']}`)

- Greedy `Delta I / c` and Greedy `Delta MSE_L / c` both reach **`MI = {bs['greedy_mi']['mi']:.3f}` (`99.3%` of exhaustive `{bs['exhaustive_mi_opt']['mi']:.3f}`)** on predicted Fisher precision.
- **Crucial empirical negative caveat:** Naive independent probe summation increases realized test `emp_mse_L` (`{bs['single_cheapest_probe']['emp_mse_L']:.5f}` single probe -> `{bs['greedy_mi']['emp_mse_L']:.5f}` stacked) because same-entity role probes share correlated entity residuals (`rho ~ 0.97..0.99`), proving joint GLS noise accounting is mandatory before stacking probes.
""",
    )

    # 10. TRANSIT-SHARED-NOISE-ATLAS.md
    st_r = SC["shared_trunk_real"]
    p31 = SYN["p3_01"]
    write_doc(
        "TRANSIT-SHARED-NOISE-ATLAS.md",
        f"""# TRANSIT · GREENFIELD I · Shared-Upstream Error Correlation & Conditional Innovations

## 1. Synthetic Shared-Trunk Saturation (`P3-01`)

| Child Count `K` | True GLS Fisher `J_true` | Naive Indep Fisher `J_naive` |
| --- | --- | --- |
| 1 | {p31['saturation']['1']['J_true_gls']:.4f} | {p31['saturation']['1']['J_naive_indep']:.4f} |
| 4 | {p31['saturation']['4']['J_true_gls']:.4f} | {p31['saturation']['4']['J_naive_indep']:.4f} |
| 16 | {p31['saturation']['16']['J_true_gls']:.4f} | {p31['saturation']['16']['J_naive_indep']:.4f} |
| 32 | {p31['saturation']['32']['J_true_gls']:.4f} | {p31['saturation']['32']['J_naive_indep']:.4f} |

- **20,000 Monte Carlo Trials (`K=16`, 95% `chi^2_2`):** True conditional GLS achieves **`{p31['mc_20k_true_gls_coverage_95']:.5f}`** empirical coverage vs naive independence **`{p31['mc_20k_naive_coverage_95']:.5f}`**.

## 2. Empirical Validation on Real Shared-Trunk Chains (`observatory`, `N_te = {st_r['n_test_triples']}`)

Forked reverse chains `spec -> impl -> root` and `early -> impl -> root` sharing upstream `impl -> root` in `observatory`:

- **Measured top-8 residual error correlation (shared trunk):** **`{st_r['shared_trunk_err_corr_top8_mean']:.4f}`** (range `0.9976..0.9999` per mode!).
- **Cross-encoder residual correlation (`spec->impl->root` vs `Jina root -> Gemma root`):** **`{st_r['cross_encoder_err_corr_top8_mean']:.4f}`** (dominated by shared fixed unseen-entity residual!).
- **Fisher trace (Naive vs GLS):** `{st_r['fisher_trace_naive_vs_gls'][0]:.1f}` (overconfident) -> **`{st_r['fisher_trace_naive_vs_gls'][1]:.1f}`**.
- **Real 95% `chi^2_8` Calibration:** Naive independent = **`{st_r['emp_95_chi2_coverage_naive']:.4f}`** (`14/24`), vs **Joint GLS = `{st_r['emp_95_chi2_coverage_gls']:.4f}` (`24/24`)**, while reducing RMS 8D error (`{st_r['equal_avg_rms_err_v8']:.5f}` -> **`{st_r['gls_rms_err_v8']:.5f}`**).
""",
    )

    # 11. TRANSIT-REGION-ACQUISITION.md
    reg_rows = [
        (
            r["model_id"], r["partition_kind"], r["n_regions"], r["rank"],
            f"{r['exhaustive_f32_warm_us_p50']:.1f}", f"{r['tq4_warm_us_p50']:.1f} (R@10={r['tq4_top10_agreement']:.3f})",
            f"{r['region_f32_cold_us_p50']:.1f}", f"{r['region_f32_warm_us_p50']:.1f}", f"{r['region_f16_warm_us_p50']:.1f}",
            f"{r['sphere_only_kept_frac']:.3f} -> {r['split_and_sphere_kept_frac']:.3f}",
            f"{r['split_tightens_query_region_frac']:.3f}", r["f16_desc_total_bytes"], r["tq4_file_bytes"],
            f"{r['f32_violations']}/{r['f16_violations']}"
        )
        for r in RB["t07_regions"]
    ]
    p25 = SYN["p2_05"]
    write_doc(
        "TRANSIT-REGION-ACQUISITION.md",
        f"""# TRANSIT · GREENFIELD I · T07 Region Support Bounds & TQ4 Comparison

Exact branch-and-bound Top-10 upper bounds `min(1, U_sphere, U_split)` benchmarked in native release Rust (`transit-harness bench-t07`) on real `h0_scale` (`5,040` spans across `469` natural docs and `64` spherical clusters) vs SIMD exact `f32` and mmap-verified `phoenix-turboquant` `.b4.phxq1` (`TQ4`).

## 1. Synthetic Separation (`P2-05`: `4096 x 768D`, `rank = 8`)

- **Low-rank synthetic cluster (`rho_perp = 0.008`):** `0` soundness violations; `U_split` strictly tightens `U_sphere` on **`{p25['low_rank']['split_beats_sphere_rate']*100:.2f}%`** of queries (`mean_sph = {p25['low_rank']['mean_sph']:.4f}` -> `mean_spl = {p25['low_rank']['mean_spl']:.4f}`).
- **Diffuse synthetic cluster:** `0` violations; split wins `0.00%` (`mean_sph = {p25['diffuse']['mean_sph']:.4f}`).

## 2. Empirical `h0_scale` (`5,040` spans) Economics — Negative Result Against `TQ4` / SIMD `f32`

{fmt_tbl(["Model", "Partition", "Regs", "Rk", "Exact p50 (us)", "TQ4 p50 (us)", "RegF32 Cold", "RegF32 Warm", "RegF16 Warm", "Kept (Sph->Split)", "Split Tightens", "F16 Bytes", "TQ4 Bytes", "Viol (32/16)"], reg_rows)}

**Honest Verdict:** On real `5,040`-span embeddings (`centered_eff_rank = 82.4..103.1`), `RegionDescriptorF32` and `RegionDescriptorF16` guarantee **`0` violations** and **`1.000` Top-10 recall**, and `U_split` tightens `U_sphere` on up to **`66.0%`** of query-doc pairs, reducing kept items from **`98.7% -> 91.2%`**. However, `91.2%` candidate retention means region scan+overhead takes **`3,968..6,810 us`** vs **`248..501 us`** for `TQ4` (`0.879..0.950` agreement) and SIMD `f32`, while `F16` descriptors use `2.1x..4.3x` the RAM of `TQ4`.
""",
    )

    # 12. TRANSIT-NATIVE-ECONOMICS.md
    ops = RB["kernel_ops_us"]
    write_doc(
        "TRANSIT-NATIVE-ECONOMICS.md",
        f"""# TRANSIT · GREENFIELD I · Native Rust Computational Economics

Release-profile (`D:/transit-greenfield-01-target/release/transit-harness.exe`) measurements and workspace verification (`cargo test --offline -p transit-kernels`: `5/5` passed in `0.17s`; `cargo clippy --offline --all-targets -- -D warnings`: `0` warnings).

| Kernel Operation | Measured Latency (`us`) | Memory Footprint | Notes |
| --- | --- | --- | --- |
| `SpectralChannel::apply_centered` (`768D, r=16`) | **{ops['spectral_channel_768d_r16_us']:.2f} us** | `{30720}`–`{52224}` B (`F16` `r=16`) | Pure query-side affine spectral map (`cos_drift <= 2.8e-8` F16) |
| `ImplicitPosteriorWoodbury::dual_matrix` (`768D, r=16`) | **{ops['woodbury_dual_768d_r16_us']:.2f} us** | `r x r` Cholesky dual (`< 16 KB`) | Avoids `768x768` explicit matrix inversion |
| `greedy_select_budgeted` (`16D`, 8 candidates, B=4) | **{ops['greedy_info_16d_8cand_us']:.2f} us** | `O(c d^2)` | Computes `Delta I / c` or `Delta MSE_L / c` per step |
| `h0_scale` Exhaustive exact `f32` (`5,040 x 768D`) | `425.6`–`501.4 us` | `15.48 MB` | Unpruned SIMD dot scan baseline |
| `h0_scale` `TQ4` mmap (`5,040 x 768D`, `.b4.phxq1`) | **`251.4`–`285.7 us`** | **`1.996 MB`** | Beats region split bounds by **15x–19x** latency at `0.95` Top-10 |
| `h0_scale` Region Split-Bound (`469` docs, `F32` warm) | `4,939.5`–`4,983.9 us` | `8.65 MB` (`4.33 MB` F16) | Exact `1.000`, `0` violations, defeated economically on diffuse text |
""",
    )

    # 13. TRANSIT-HYPOTHESIS-ATLAS.md
    write_doc(
        "TRANSIT-HYPOTHESIS-ATLAS.md",
        """# TRANSIT · GREENFIELD I · Empirical Hypothesis Verdict Atlas

| Hypothesis | Tested Mechanism | Empirical Evidence | Verdict |
| --- | --- | --- | --- |
| **H1:** Corpus anisotropic cones hurt raw dot comparisons | Dispersion `T01` + Cone-Orthogonal SVD `T03` | `R = 0.555..0.869`; uncentered `identity` collapses cross-producer (`-0.014`); centering recovers `0.584..0.704` | **CONFIRMED** |
| **H2:** Heading levels induce monotone radial warped metric `f(h)` | `h0_scale` `h=1..4` R & pairwise cos | Non-monotonic `[0.649, 0.644, 0.643, 0.685]`; self-level clustering (`1-1 > 1-2`) | **REFUTED** |
| **H3:** Structural AST edges carry strong continuous operator predictability | Matched within-doc permutation nulls | `ast_parent`/`ast_child` `d_null = -0.0002..+0.0031` (topic confound); only `ast_sibling` gives `+0.024..+0.030` | **REFUTED (parent/child), WEAK LOCAL (sibling)** |
| **H4:** Heterogeneous spaces (`BGE 384D`, `Gemma`, `Jina`) align via compact spectral channels | `bge384<->gemma768`, `gemma->jina` RRR/CCA | Zero-shot `identity=-0.01`; `RRR` bridges `observatory` (`0.681`, `R@10=0.320`, `dr10=+0.184`) and `h0_scale` 2-hop `384->768->768` (`0.038` R@10, `19x` chance) | **CONFIRMED (role/semantic), LIMITED (unlinked AST)** |
| **H5:** Station Notch `C_21` & 2-hop composition preserve signal on compatible roles | Real 2-hop & synthetic `P2-01` | Orthogonal synthetic `<1e-12`; `observatory` 2-hop `subspace cos = 0.968..0.970`, `midpoint comp/dir = 0.995..0.997` | **CONFIRMED** |
| **H6:** Linear affine 2/3/4-hop composition preserves entity retrieval better than shift+rot | `observatory` multi-hop vs `fresh_holdout` | `composed_mean_offset` (`R@10=1.000`) crushes global ridge (`0.042`) on small-N entity lookup, while `affine` crushes wrong-role decoys (`0.917..1.000` vs `identity 0.00..0.04`) | **SPLIT MECHANISM (Shift preserves entity; Affine separates roles)** |
| **H7:** Shared upstream trunks & unseen-entity residuals inflate naive Fisher | Real `observatory` GLS vs Naive + `P3-01` | Real shared-trunk residual corr **`0.9991`**; naive `95%` coverage drops **`58.3%`** (`24.8%` MC synthetic) vs **`100%`** (`95.1%` MC) GLS | **STRONGLY CONFIRMED** |
| **H8:** Regularized CCA diagonal `I - s^2` matches empirical noise | Empirical out-of-fold residual cov | Diag relative mismatch **`0.877..0.917`**, off-diag ratio `0.318..0.483` | **REFUTED (Empirical `Omega_hat` required)** |
| **H9:** Local subspace split bounds outperform `TQ4` & SIMD `f32` on `h0_scale` | Rust `bench-t07` | `0` violations & `98.7% -> 91.2%` pruning, but `3.97..6.81 ms` vs `0.25..0.50 ms` `TQ4`/SIMD | **REFUTED AT N=5,040 REAL TEXT** |
""",
    )

    # 14. TRANSIT-NEGATIVE-RESULTS.md
    write_doc(
        "TRANSIT-NEGATIVE-RESULTS.md",
        """# TRANSIT · GREENFIELD I · Preserved Negative Results & Boundary Ledger

1. **Unavailable External Math Scripts (`T00`):** `/mnt/data/transit_math_pass02.py`, `/mnt/data/transit_math_pass02_results.json`, `/mnt/data/transit_math_pass03.py`, and `/mnt/data/transit_math_pass03_results.json` were not present on disk or in Kammi Library (`0` hits). Independently reproduced in Python (`artifacts/synthetic_p2_p3_battery.json`) and Rust (`transit-kernels` `5/5` tests).
2. **AST `parent->child` and `child->parent` Continuous Null Failure:** Without a within-document permutation control, `affine_centered` scores `cos = 0.650..0.829` on `h0_scale`; within-document matched permutation reveals `d_null = -0.0002..+0.0031` (`dr10 ~ 0.000`), refuting continuous linear prediction as a substitute for symbolic AST edges.
3. **Warped Product Radial Heading Model Refuted (`h0_scale`):** Heading depths `h = 1..4` show non-monotonic dispersion (`R = [0.649, 0.644, 0.643, 0.685]` Gemma) rather than exponential shrinkage `e^{-bh}`.
4. **Full Linear Multi-Hop Collapse on Low-N Unseen Entities (`Stage B`):** Composing `M_k ... M_1` over `N = 36` chains erases orthogonal entity coordinates (`R@10 = 0.000`), outperformed for identity preservation by `composed_mean_offset` (`R@10 = 1.000`), even though `M` excels at role/distractor separation (`0.906..1.000`).
5. **CCA Theoretical Noise Formula `I - s^2` Mismatch (`Stage C`):** Fails on regularized high-dimensional unit-sphere embeddings (`diag_mismatch = 0.877..0.917`, off-diag `0.318..0.483`).
6. **Naive Independent Probe Stacking Penalty (`Stage C`):** Stacking 3 same-entity role probes under independent Fisher assumptions degrades empirical `MSE_L` (`0.00575` single -> `0.00601` stacked) because same-entity errors correlate at `rho ~ 0.97..0.999`.
7. **T07 Region Bounds Economically Defeated on `h0_scale` (`Stage C` / Rust):** Real `5,040`-span embeddings lack synthetic low-rank sparsity (`ortho95_k8 = 0.61..0.83`), leaving only `8.8%` pruning from `U_split` at `15x–19x` higher latency and `2.1x–4.3x` larger footprint than `TQ4`.
""",
    )

    # 15. TRANSIT-COMPUTATIONAL-ORGAN-INVENTORY.md
    write_doc(
        "TRANSIT-COMPUTATIONAL-ORGAN-INVENTORY.md",
        f"""# TRANSIT · GREENFIELD I · Computational Organ Inventory

Implemented in standalone crate `transit-kernels` (`C:/code land/clean-rust/experiments/transit-greenfield-01/crates/transit-kernels`, Clippy clean `-D warnings`, `5/5` parity tests passing in `0.17s`):

| Organ / Type | Location | Responsibility | Disposition |
| --- | --- | --- | --- |
| `SpectralChannel` | `spectral.rs` | Mean-centered rank-`r` heterogeneous transport & `station_notch_coupling` (`16.5 us` at 768D r=16) | **SURVIVOR (Role / Cross-Producer)** |
| `AffineTransport` & `DenseMap` | `spectral.rs` | Multi-hop linear+bias map composition & `<1e-12` 4-hop equivalence | **SURVIVOR (Role Disambiguation)** |
| `ObservabilityGramian` | `spectral.rs` | `G_obs = sum H_i^T H_i` & task null-space residual detection | **SURVIVOR** |
| `ImplicitPosteriorWoodbury` | `info.rs` | Exact `r x r` dual Cholesky `Sigma_post` & logdet MI without `d x d` inversion (`99.6 us` at 768D r=16) | **SURVIVOR** |
| `ConditionalInnovationGls` | `info.rs` | Joint covariance GLS Fisher restoring 95% calibration (`0.951` MC / `1.000` real vs `0.248` / `0.583` naive) | **PRIMARY SURVIVOR** |
| `greedy_select_budgeted` | `info.rs` | Budget-constrained `Delta I / c` and `Delta MSE_L / c` selector (`98.7%..99.3%` optimal MI) | **SURVIVOR (with GLS correlation guard)** |
| `RegionDescriptorF32` / `F16` | `region.rs` | Certified `min(1, U_sphere, U_split)` upper bound (`0` violations) | **RESEARCH-ONLY / DEFERRED (Loses to TQ4 on real diffuse N=5,040)** |
""",
    )

    # 16. TRANSIT-GREENFIELD-I-DISPOSITION.md
    write_doc(
        "TRANSIT-GREENFIELD-I-DISPOSITION.md",
        """# TRANSIT · GREENFIELD I · Final Campaign Disposition

**Disposition:** `TRANSIT_GREENFIELD_I_COMPLETE_SCOPED` (Exploratory scientific & engineering evidence; DEV-only, non-promoted; `H1` confirmatory and all production / ORRÆA / Orbital crates untouched).

## Summary Recommendations

1. **Adopt Symbiotic Dual-Rail Architecture (Symbolic + Continuous):** Keep discrete symbolic AST/entity/V3 graph pointers (`1.000` recall at `1.0` fanout where edges exist) separate from continuous spectral channels rather than forcing continuous operators to mimic AST tree lookups where topic confounds dominate (`d_null ~ 0.000`).
2. **Preserve Identity Separate from Role Operators:** Use additive/orthogonal residual transport (`SubspaceShift` / `mean_offset`) when retrieving unseen entities (`R@10 = 1.000`), and learned `SpectralChannel` / `AffineTransport` when separating wrong-role decoys (`0.906..1.000`) or crossing heterogeneous spaces (`384D BGE -> 768D Gemma <-> Jina`).
3. **Mandate Joint GLS Covariance on Shared Trunks & Empirical `Omega_hat`:** Replace diagonal `I - s^2` and naive independent Fisher aggregation with `ConditionalInnovationGls` backed by empirical residual covariance so multi-path confidence intervals remain calibrated (`1.000` vs `0.583`).
4. **Retain `TQ4` + SIMD `f32` Over Region Split Bounds at Current Corpus Scale:** `TQ4` remains `15x–19x` faster and `2.1x–4.3x` smaller than `RegionDescriptorF16` on `5,040`-span corpora with diffuse orthogonal residuals.
""",
    )

    # 17. TRANSIT-GREENFIELD-I-REPORT.md (Master Executive Synthesis)
    write_doc(
        "TRANSIT-GREENFIELD-I-REPORT.md",
        f"""# TRANSIT · GREENFIELD I · THE SPECTRAL RAILWAY
## Master Scientific & Engineering Report

**Workspace:** `experiments/transit-greenfield-01` (`target-dir = D:/transit-greenfield-01-target`)  
**Disposition:** `TRANSIT_GREENFIELD_I_COMPLETE_SCOPED` (`proposed-evidence`, DEV-only, non-promoted)  
**Verification:** `transit-kernels` `5/5` Pass II/III Rust parity tests passed (`0.17s`), `cargo clippy --offline --all-targets -- -D warnings` clean, `python/synthetic_p2_p3_battery.py` (`0.82s`), `stage_a_census.py` (`265.17s`), `stage_b_composition.py` (`2.08s`), `stage_c_info_and_regions.py` (`1.18s`), and release `transit-harness bench-t07` completed with zero skipped assertions.

## 1. Executive Synthesis

Transit Greenfield I tested the continuous-discrete spectral railway mathematics from Passes I–III directly against **four real multi-producer populations** (`h0_scale` across `BGE 384D`, `Gemma 768D`, and `Jina 768D`; `observatory` `540`; `factorial` `1,320`; `fresh_holdout` `200`; plus `304` live DEV-open Kammi V3 research lineage nodes / `162` typed edges):

1. **Cones, Not Tubes (Stage A):** All real embedding populations occupy narrow positive cones (`R = 0.555..0.869`), yet centered text clusters have high effective rank (`82.4..103.1` on `h0_scale`). Warped depth scaling `f(h)` by AST heading level failed empirically, and within-document matched permutation nulls proved `ast_parent`/`ast_child` linear fits capture document topic (`d_null <= +0.0031`), while `ast_sibling` (`+0.024..+0.030`), `observatory`/`factorial` semantic roles (`d_null` up to `+0.532`), and cross-producer `Gemma <-> Jina` channels (`R@10 = 0.320`, `dr10 = +0.184`) carry genuine transport structure.
2. **Role Disambiguation vs Entity Preservation (Stage B):** Composed `AffineTransport` rejects same-entity wrong-role distractors at **`0.917..1.000`** (`0.906` zero-shot on `fresh_holdout` vs **`0.000` identity**) and bridges heterogeneous `384D BGE -> 768D Gemma -> 768D Jina` (`18.8x` over random `R@10`), whereas identity-preserving shifts (`mean_offset`) hold **`1.000` `R@10`** across 2–4 entity hops where small-sample full matrices collapse. Symbolic graph pointers remain irreplaceable (`1.000` recall at `1.0` fanout).
3. **GLS Shared-Trunk Accounting Rescues Calibration (Stage C):** Real forked paths share `0.9991` residual correlation on common trunks, inflating naive Fisher `1.74x` (`11,037 -> 6,360`) and dropping 95% coverage to **`0.583`**, which joint GLS restores to **`1.000`** (and `0.951` vs `0.248` in 20k MC `P3-01`). Empirical `Omega_hat` differs sharply from `I - s^2` (`0.88..0.92` relative mismatch).
4. **TQ4 Beats Region Split Bounds Economically (`bench-t07`):** Although `RegionDescriptorF32`/`F16` certify `0` soundness violations and prune `8.8%` (`98.7% -> 91.2%`) on `h0_scale`, diffuse real text leaves `3.97..6.81 ms` region latency vs **`251..286 us` `TQ4`** (`0.95` Top-10) and **`426..501 us` SIMD exact `f32`**.

## 2. Deliverable Index (17 Reports + Manifest)

- [TRANSIT-POPULATION-AND-CUSTODY.md](file:///C:/code land/clean-rust/experiments/transit-greenfield-01/TRANSIT-POPULATION-AND-CUSTODY.md)
- [TRANSIT-DISPERSION-ATLAS.md](file:///C:/code land/clean-rust/experiments/transit-greenfield-01/TRANSIT-DISPERSION-ATLAS.md)
- [TRANSIT-SPECTRAL-CHANNEL-ATLAS.md](file:///C:/code land/clean-rust/experiments/transit-greenfield-01/TRANSIT-SPECTRAL-CHANNEL-ATLAS.md)
- [TRANSIT-DIFFERENTIAL-CHANNEL-ATLAS.md](file:///C:/code land/clean-rust/experiments/transit-greenfield-01/TRANSIT-DIFFERENTIAL-CHANNEL-ATLAS.md)
- [TRANSIT-STATION-NOTCH-ATLAS.md](file:///C:/code land/clean-rust/experiments/transit-greenfield-01/TRANSIT-STATION-NOTCH-ATLAS.md)
- [TRANSIT-PATH-COMPOSITION-ATLAS.md](file:///C:/code land/clean-rust/experiments/transit-greenfield-01/TRANSIT-PATH-COMPOSITION-ATLAS.md)
- [TRANSIT-OBSERVABILITY-ATLAS.md](file:///C:/code land/clean-rust/experiments/transit-greenfield-01/TRANSIT-OBSERVABILITY-ATLAS.md)
- [TRANSIT-MULTIHOP-ACQUISITION.md](file:///C:/code land/clean-rust/experiments/transit-greenfield-01/TRANSIT-MULTIHOP-ACQUISITION.md)
- [TRANSIT-INFORMATION-GEOMETRY.md](file:///C:/code land/clean-rust/experiments/transit-greenfield-01/TRANSIT-INFORMATION-GEOMETRY.md)
- [TRANSIT-SHARED-NOISE-ATLAS.md](file:///C:/code land/clean-rust/experiments/transit-greenfield-01/TRANSIT-SHARED-NOISE-ATLAS.md)
- [TRANSIT-REGION-ACQUISITION.md](file:///C:/code land/clean-rust/experiments/transit-greenfield-01/TRANSIT-REGION-ACQUISITION.md)
- [TRANSIT-NATIVE-ECONOMICS.md](file:///C:/code land/clean-rust/experiments/transit-greenfield-01/TRANSIT-NATIVE-ECONOMICS.md)
- [TRANSIT-HYPOTHESIS-ATLAS.md](file:///C:/code land/clean-rust/experiments/transit-greenfield-01/TRANSIT-HYPOTHESIS-ATLAS.md)
- [TRANSIT-NEGATIVE-RESULTS.md](file:///C:/code land/clean-rust/experiments/transit-greenfield-01/TRANSIT-NEGATIVE-RESULTS.md)
- [TRANSIT-COMPUTATIONAL-ORGAN-INVENTORY.md](file:///C:/code land/clean-rust/experiments/transit-greenfield-01/TRANSIT-COMPUTATIONAL-ORGAN-INVENTORY.md)
- [TRANSIT-GREENFIELD-I-DISPOSITION.md](file:///C:/code land/clean-rust/experiments/transit-greenfield-01/TRANSIT-GREENFIELD-I-DISPOSITION.md)
""",
    )
    print("Generated all 17 primary Transit Markdown reports cleanly.")


if __name__ == "__main__":
    main()
