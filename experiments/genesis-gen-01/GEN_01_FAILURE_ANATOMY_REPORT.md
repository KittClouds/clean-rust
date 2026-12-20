# GEN-01 · Empirical Failure Anatomy Report (`GEN-00 Tier 1 Calibration v02`) (`DESIGN_ONLY`)

**Report ID:** `GEN-01-FAILURE-ANATOMY-V01`  
**Status:** `DESIGN_ONLY` (`execution_authorized: false`)  
**Bound Ancestor Receipt:** `research:genesis-gen-00-tier1-calibration-v02` (`art_fc344156029acc49`, `sha256=f93a1e75dc2850fd398cc4b2158d1951527fb234fe2d88658f6242473eadd543`)  
**Method:** Strictly read-only trace over frozen QPS V2.01 source + existing `GEN-00` `v02` per-query receipts (`n=416` observable generalization + `n=40` unobservable/insufficient diagnostics). Zero candidate execution.

---

## Summary Ledger Across All Seven Priority Surfaces

| Surface | Observed Scope (`GEN-00 v02`) | Outcome Under Frozen QPS V2.01 | Primary Mechanical Root Cause |
| :--- | :--- | :--- | :--- |
| **A. Complementary Witness Selection** | `G3` (`40`), `G2_MULTI` (`16`), `G5_FLOOD` (`24`) | `G3 Comp@B=0.000` (`40/40 P3`), `G2_MULTI/G5 Comp@B=0.000` on `40` `P5` cases | `pool_cset=100%` (`96/96`), **but** `cov^2` (`G3`: `0.16` vs `0.64`) truncates complementary halves at `pool->menu` (`24`), while greedy packing starves `40` rank-2 halves behind `>1,050`-tok foils |
| **B. Coverage Geometry** | `c_floor=0.20`, `p=2.0` across `n=416` | `0/416` `c_floor` deaths; `16/16` `G5_LEN` wins | `p=2.0` crushes low-coverage short foils (`16x` factor), NOT `c_floor`; conversely `p=2.0` starves split complementary witnesses on `G3` |
| **C. Field Dominance** | `BM25F_FULL` vs `BM25_SINGLE_FIELD` (`56` divergent queries) | `+16` `BM25F` wins (`G5_LEN`), **`-24` `BM25F` losses (`G5_FLOOD`)** | `title w=2.0, b=0.75` preserves short-title anchors over `~730`-tok bodies (`G5_LEN`), yet bypasses body-length damping when huge foils duplicate title terms (`G5_FLOOD`) |
| **D. Structural Sensitivity** | `40` `true_bag_identical` minimal pairs | `32/40` (`0.800`) overall; **`0/8` (`0.000`) passive voice** | `ordered_fraction` (`order_weight=0.15`) resolves `32/32` active/mod/cond/neg pairs, **yet actively inverts** (`rank 1 foil vs rank 2 witness`, `MRR=0.50`) all `8` passive constructions |
| **E. Representation Mismatch** | `G1_COMPOUND_AND_MORPH` (`40` q in `TX`/`G-E`) | `16` `P2a` compound fails + `24` `P3` morph/bridge cutoffs | `tokenize.rs` keeps `_` while splitting `-` and fusing `CamelCase`; non-compound bridge tokens route distractors ahead of target when inflected verbs miss exact match |
| **F. Temporal Compatibility** | `G6_EXPLICIT` (`32` q) vs `G6_IMPLICIT` (`24` q) | `Comp@B=1.000` (`56/56`), **`StaleExcl=0.000` (`56/56`)**, `G6_IMPLICIT nDCG@10=0.500` | Explicit markers (`revision_2`, `as_of_3000`) rank #1 (`32/32`), while implicit queries lose #1 (`0/24`) to drafts triggered by spurious `phrase=1.0` (`2.0x` multiplier!) |
| **G. Insufficiency** | `16` `A2` partial-overlap vs `24` `P1` zero-overlap | `AUC=0.9776` (zero-overlap) vs **`AUC=0.6442` (`A2` insufficient)** | Uncalibrated scores (`mean=16.15`, `0%` zeros on `A2`); uniform single-template `A2` cohort unsuitable for fitting abstention thresholds |

---

## Surface A · Complementary Witness Selection (`H-QPS-SET-COVERAGE-01` Evaluation)

Inspecting `pool_complete_set_acquired` vs `complete_witness_set_acquired@24` vs `pack.complete@B` across the `136` failed observable queries (`416 - 280`):

| Subset | Queries Failed | `pool@256` Has Complete Set | `menu@24` Has Complete Set | Individual Witness `Rec@24` | Primary Status Breakdown |
| :--- | :---: | :---: | :---: | :---: | :--- |
| `G1_COMPOUND_AND_MORPH` (pure split) | `16` | `0 / 16` | `0 / 16` | `0.00` | `16 P2RepresentationOrTokenizationFailure` |
| `G1_COMPOUND_AND_MORPH` (morph + bridge) | `24` | `24 / 24` | `0 / 24` | `0.00` | `24 P3AcquisitionOrCandidateRecallFailure` |
| `G3_CROSS_AXIS_COMPOSITIONS` | `40` | **`40 / 40`** | **`0 / 40`** | `0.00` (`17`), `0.50` (`23`) | `40 P3AcquisitionOrCandidateRecallFailure` |
| `G2_MULTI_OBLIGATION_PACKING` | `16` | `16 / 16` | **`16 / 16`** | `1.00` | `16 P5PackingFailure` (`cf_rank=16, cf_pack=16`) |
| `G5_FEASIBLE_FLOOD_PRESSURE` (cleanroom flood) | `24` | `24 / 24` | **`24 / 24`** | `1.00` | `24 P5PackingFailure` (`cf_rank=24, cf_pack=24`) |
| `G5_FEASIBLE_FLOOD_PRESSURE` (28-foil flood) | `16` | `16 / 16` | **`0 / 16`** | `0.00` | `16 P3AcquisitionOrCandidateRecallFailure` |

**Exact Per-Query Trace (`fam_v2_g3_comp_tx_0_q0`):**
- Query (`5` groups): `CtrlRoute0N0 ingress quarantine egress verification` (`CtrlRoute0N0` -> compound split, zero posting hits).
- `Witness A` (`30312`, `{ingress, quarantine}`): $C = 2/5 = 0.40 \Rightarrow C^2 = 0.16$, $L = 7.2821$, $\text{mult} = 1.70 \Rightarrow \mathbf{1.9807}$.
- `Witness B` (`30313`, `{egress, verification}`): $C = 2/5 = 0.40 \Rightarrow C^2 = 0.16$, $L = 8.1852$, $\text{mult} = 1.70 \Rightarrow \mathbf{2.2264}$.
- `Stale Foils` (`30314..`, `{ctrl, route, ingress, egress}`): **4 stale drafts per item (`32+` total)** cover $4/5 = 0.80 \Rightarrow C^2 = 0.64$, $L = 14.5641$, $\text{mult} = 1.6125 \Rightarrow \mathbf{15.0302}$ (`7.6×` higher!).
- **Hypothesis Verdict on `H-QPS-SET-COVERAGE-01` (`note_b1bea6a906034b3e`):** Empirical anatomy **refines and localizes** Scientist 1's hypothesis:
  1. `coverage_floor = 0.2` did NOT drop any `G3` witness (`S_coverage_floor_death = 0 / 416`); `100%` (`40/40`) of `G3` complete witness sets ARE in QPS's `internal_pool` (`256`)!
  2. Loss occurs strictly at **`internal_pool -> returned_menu@24`** because document-local additive relevance + `C^2` packs ranks `1..24` with redundant `0.8`-coverage stale drafts (`S_menu_depth_cutoff = 40/40`), starving complementary `0.4`-coverage pairs!
  3. Downstream **`returned_menu@24 -> packed@B`** causes an additional `40` failures (`16` `G2_MULTI` + `24` `G5_FLOOD`) where both halves ARE in `menu@24` (`ind_rec = 1.00`), yet greedy size-blind packing consumes `1,050–1,120`-tok partial echoes ahead of the second witness (`cf_pack_rescue = 40/40`). Therefore GEN-01 MUST decompose `M01` into pool-to-menu selection vs packing-only vs combined interventions!

---

## Surface B · Coverage Geometry (`coverage_floor = 0.2`, `coverage_exponent = 2.0`)
- **`coverage_floor = 0.2`:** Triggered **`0 / 416`** observable queries (only `2/2` sentinels `P3A` at $1/7 = 0.143 < 0.2$). Observable `v02` menu failures did NOT originate from `coverage_floor`.
- **`coverage_exponent = 2.0`:**
  - *Benefit (`G5_BOILERPLATE_LENGTH_SHIFT`)*: On `fam_v2_g5_len_ord_0_q0`, witness `10264` ($C=1.0, L=6.8894 \Rightarrow 11.5265$) crushes short 1-word foils ($C=0.25, L=6.7715 \Rightarrow 0.7195$, $16\times$ margin).
  - *Cost (`G3`)*: Quadratic exponent amplifies $0.8/0.4$ gap from $2\times$ ($p=1$) to $4\times$ ($p=2$), allowing multiple redundant partial drafts to push split witnesses past cutoff `24`. Simply setting $p=0$ or $p=1$ risks regressing `G5_BOILERPLATE_LENGTH_SHIFT` unless combined with distractor/IDF discipline or set-level selection!

---

## Surface C · Field Dominance (`BM25F_FULL` vs `BM25_SINGLE_FIELD`)
All `56` divergences between `BM25F_FULL` and `BM25_SINGLE_FIELD` occurred strictly inside `G5` (`Comp@B` flipped symmetrically in opposite directions):
1. **`G5_BOILERPLATE_LENGTH_SHIFT` (`16` q: `BM25F = 16/16` vs `BM25S = 0/16`):** Witness `10264` has `title_len = 2`, `body_len = 728`. Concatenating `title + body` (`730` tok) inflates single-field length norm (`bm25_single = 2.0332` < short decoy `6.8270`), dropping `10264` past depth `24`. Independent `title` (`w=2.0, b=0.75`) preserves `lex_bm25f = 6.8894 > 6.7715` (`Complete`).
2. **`G5_FEASIBLE_FLOOD_PRESSURE` (`24` q: `BM25F = 0/24` vs `BM25S = 24/24`):** Cleanroom `80288`/`80289` (`body_len = 405`) compete against `1,055`-tok duplicate echoes `80290..80293` that copy rare anchor `ge2_anch_0_0` into their `2`-token title and repeat it $3\times$ in the body. Under `BM25F`, `title` boost narrows witness vs foil (`6.9610` vs `7.0969`), letting oversized foils pack first (`P5`); under `BM25_SINGLE_FIELD`, whole-doc length norm (`1,057` vs `407`) penalizes duplicates (`4.9662` < `5.3208`), rescuing **`24/24`**!

---

## Surface D · Structural Sensitivity & All `8` Passive-Voice Failures
Exact mathematical decomposition across the `40` `true_bag_identical` pairs (`MRR` and component vectors identical in both directions):

| Ladder Rung (`pair` count) | `lex_bm25f` (W vs F) | `cov` / `prox` / `phrase` / `seg` (W vs F) | `ordered_fraction` (W vs F) | QPS Score (W vs F) | `QPS_V201` Result |
| :--- | :---: | :---: | :---: | :---: | :---: |
| `adjacent_reversal_control` (`8`) | Identical (`39.6518`) | Identical (`1.0 / 0.923 / 0.0 / 1.0`) | **`1.000` vs `0.600`** | `66.3406` vs `63.9615` | **`8/8` Top-1** |
| `nonadj_mod` (`8`) | Identical (`31.2210`) | Identical (`1.0 / 0.706 / 0.0 / 1.0`) | **`1.000` vs `0.500`** | `49.8617` vs `47.5202` | **`8/8` Top-1** |
| `clause_cond` (`8`) | Identical (`47.6042`) | Identical (`1.0 / 0.857 / 0.0 / 0.667`) | **`1.000` vs `0.667`** | `75.3733` vs `72.9931` | **`8/8` Top-1** |
| `negation_scope` (`8`) | Identical (`44.4720`) | Identical (`1.0 / 0.857 / 0.0 / 1.0`) | **`1.000` vs `0.833`** | `73.3787` vs `72.2669` | **`8/8` Top-1** |
| `passive_voice_active_query` (`8`) | Identical (`31.7361`) | Identical (`1.0 / 0.800 / 0.0 / 1.0`) | **`0.500` vs `1.000`** | `49.3497` vs **`51.7299`** | **`0/8` Inverted (`MRR=0.50`)** |

**Causal Localization:** Every `bag_collision` across all `40` pairs holds identically in `lex_bm25f`, `cov`, `prox`, `phrase`, and `seg` (zero `FullRepCollision`). `ordered_fraction` (`order_weight = 0.15`) produces **100% of the 32/40 wins AND 100% of the 8/8 passive-voice strict ranking inversions (`order_foil = 1.0 > order_witness = 0.5`)** because active SVO query order aligns literally with the reversed-role passive foil (`agent is approved by target`) rather than passive agent-demotion morphology (`is <V-ed> by`). Reducing `order_weight` is NOT a valid fix (it breaks the `32/40` active/negation/conditional wins).

---

## Surface E · Representation Mismatch (`16` `P2a` + `24` Morph/Compound Under Competition)
1. **`16` Pure `P2a` Failures** (`fam_v2_g1_comp_pure_tx` `8` + `fam_v2_ge_comp_pure` `8`): Single-group queries `mesh_relay_z*` / `subsea_cable_r*` fail completely (`lex_obs=False`, `0` hits) against `mesh-relay-z*` / `subsea-cable-r*` because `tokenize.rs:24` retains `_` while splitting `-`.
2. **`24` Compound + Morphology Failures** (`fam_v2_g1_morph_tx_1/2` `16` + `fam_v2_ge_morph_bridge` `8`): Queries like `"scheduler synchronizing BridgeGateV2F1N0 epoch"` achieve `lex_obs=True` via shared `"scheduler"` and `"epoch"`, so `C6` correctly attributes failure to `P3` (`menu_depth_cutoff`), NOT `P2`. However, **both** `"synchronizing" -> "synchronized"` and `"BridgeGateV2F1N0" -> "bridge-gate-v2-f1-n0"` missed exact matching, dropping target coverage from `1.0` to `0.5` behind `10–12` foils that matched `"scheduler normalizing/synchronizing epoch"` at higher `coverage`.

---

## Surface F · Temporal Compatibility (`G6_EXPLICIT` `32` vs `G6_IMPLICIT` `24`)
- **All `56/56` `G6` queries:** `correct_witness_retrieval_rate = 1.000` (fits inside budget of `24`), **yet `stale_evidence_exclusion_rate = 0.000`** (`584` total stale passages packed across `G6`!).
- **Why `G6_IMPLICIT_CURRENT_VS_DRAFTS` drops to `nDCG@10 = 0.500` (`0/24` rank-1):** Look at `fam_v2_g6_imp_tx_0_q0` (`policy_imp_tx_0_0 quorum retry delay interval`):
  - Superseded drafts (`30920`, `30921`): `"Superseded draft for policy_imp_tx_0_0 quorum retry delay interval ..."` put `"policy_imp_tx_0_0 quorum retry delay interval"` contiguously -> `exact_phrase = 1.0`, multiplier = **`2.0000`**, score = **`58.0082`**!
  - Current record (`30922`): `"Adopted specification for policy_imp_tx_0_0 sets quorum retry delay interval..."` has `"sets"` inserted between `policy_imp_tx_0_0` and `quorum` -> `exact_phrase = 0.0`, multiplier = `1.6731`, score = **`48.0265` (rank 3 behind BOTH stale drafts!)**.
  - Lexical/positional similarity cannot determine validity intervals (`validity_from_ms / validity_to_ms`) or `"Superseded"` provenance without an explicit `L2` temporal validity / supersession boundary!

---

## Surface G · Partial-Overlap Insufficiency (`A2`, `16` q)
- Uniform `16`-query `A2` score = `16.15098` (`0%` zero scores, `AUC = 0.6442` vs `n=416` observable mean `31.3902`), contrasting starkly with `0.9776` AUC against `24` zero-overlap controls. Per Section `3.G`, **no threshold is calibrated here**; broader heterogeneous-insufficiency corpora are deferred unless insufficiency becomes an active campaign target.
