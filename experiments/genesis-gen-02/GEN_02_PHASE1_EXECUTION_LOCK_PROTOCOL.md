# GEN-02 · Phase 1 & Comparative Discovery Execution Lock (`DESIGN_ONLY`)

**Lock ID:** `GEN-02-EXECUTION-LOCK-V01`  
**Status:** `DESIGN_ONLY` (`execution_authorized: false`)  
**Target Disposition:** `GEN_02_PHASE_1_EXECUTION_LOCK_READY_FOR_OWNER_GO`  
**Preservation Guarantee:** Strictly append-only relative to canonical `phoenix-lexical-qps` (`4daf48d04c9930255f2df05139f97343cc0c0f04`), `GEN-00 v01`, `GEN-00 v02` (`research:genesis-gen-00-tier1-calibration-v02`, `art_fc344156029acc49`), and all `6` immutable `GEN-01` design artifacts under `experiments/genesis-gen-01/`.

---

## 1. Bounded Attribution & Accounting Reconciliations (`R1`, `P7`)

### 1.1 Passive-Voice `scorer_collision` vs. Strict Ranking Inversion (`R1`, `P7`)
- In `GEN-00 v02`, `attribution.observability.scorer_collision` encodes `f_score > 0.0 && f_score >= w_score` (both exact ties and strict reversals).
- On all `8/8` passive-voice pairs (`fam_v2_g2_passive_tx` & `fam_v2_ge_passive`), `BM25F_FULL`, `QPS_LEXICAL_POOL_ONLY`, and `BM25_SINGLE_FIELD` suffer exact ties (`31.7361 == 31.7361` in TX), **whereas `QPS_V201_NAKED` suffers strict ranking inversion**: `full_rep_collision = false`, `rank_inversion = true`, `order[0..2] = [foil, witness]`, `mrr_at_10 = 0.50`, `ndcg_at_10 = 0.6309`. Trace (`fam_v2_g2_passive_tx_q0_ab`): Foil `30241` scores `51.7299` (`ordered_fraction = 1.0`) vs Witness `30240` scoring `49.3497` (`ordered_fraction = 0.5`).
- All GEN-02 reporting separates `exact_score_tie_rate` (`|w - f| <= 1e-6`) from `strict_rank_inversion_rate` (`f > w + 1e-6`) alongside `full_rep_collision`, distinguishing structural component attribution from causal proof obtained via isolated intervention (`Block C`).

### 1.2 Field-Dominance Divergence Reconciliation (`BM25F_FULL` vs `BM25_SINGLE_FIELD`, `P7`)
The `56` metric divergences observed between `BM25F_FULL` and `BM25_SINGLE_FIELD` on `GEN-00 v02` (`n = 416` observable) decompose cleanly with zero discrepancy:
- **`40` `Comp@B` delivery flips:**
  - `+16` `BM25F_FULL` wins (`G5_BOILERPLATE_LENGTH_SHIFT`, `fam_v2_g5_len_ord_0/1`): `BM25F` `16/16` (`Comp@B = 1.0000`, `nDCG@10 = 0.5631`) vs `BM25_SINGLE_FIELD` `0/16` (`Comp@B = 0.0000`, `nDCG@10 = 0.0000`).
  - `-24` `BM25F_FULL` losses (`G5_FEASIBLE_FLOOD_PRESSURE`, cleanroom `fam_v2_ge_flood_0/1/2`): `BM25F` `0/24` (`Comp@B = 0.0000`, `nDCG@10 = 0.8316`) vs `BM25_SINGLE_FIELD` `24/24` (`Comp@B = 1.0000`, `nDCG@10 = 1.0000`).
- **`16` `nDCG@10`-only ranking divergences (`0` delivery flips):**
  - `16` (`G2_MULTI_OBLIGATION_PACKING`, `fam_v2_g2_multi_tx_0/1`): Both `BM25F_FULL` (`Comp@B = 0.0000`, `nDCG@10 = 0.6934`, `MRR = 0.5000`) and `BM25_SINGLE_FIELD` (`Comp@B = 0.0000`, `nDCG@10 = 0.9197`, `MRR = 1.0000`) fail delivery due to `P5` foil starvation, while single-field length normalization suppresses the `1,120`-tok foil's top-1 rank.

### 1.3 Pinned `G5` Length-Shift Anchor vs `G-B` Novelty Tier (`P7`)
Because `G-B` tier averages (`7` fams: `nDCG@10 = 0.8571`, `Comp@B = 0.8571`) mix `G1_CASE_MORPH` (`1.000`), `G5_BOILERPLATE_LENGTH_SHIFT` (`1.000`), and `G5_FLOOD_TX_0` (`0.000`), GEN-02 locks separate ancestral floors:
- **`G5_BOILERPLATE_LENGTH_SHIFT` (`2` fams, `16` q):** `QPS_V201_NAKED` anchor = **`nDCG@10 = 1.0000`, `Comp@B = 1.0000`** (`floor >= 0.9375 Comp@B`, `>= 0.90 nDCG@10`).
- **`G-B` Tier Macro (`7` fams, `56` q):** `QPS_V201_NAKED` = `0.8571` (`cvar_0p20 = 0.500`, `worst_family = 0.000`).

---

## 2. Two-Phase Experimental Staging & Pre-Execution Governance (`R6`, `P4`, `P5`)

1. **Phase 1 — Isolated Causal Ablations (Requires Explicit Owner `Phase 1 GO`):**
   - Evaluates Blocks `A`–`E` individually (single-operator interventions over fixed `GEN-00 v02` `internal_pool` / `returned_menu` / `passages`, preserving frozen `QPS_V201_NAKED` + `BM25F_FULL` + `BM25_SINGLE_FIELD` comparators).
   - **Pre-execution predictions (`P4`):** Immutable quantitative predictions by **Scientist 1** and **Scientist 2** for all `12` non-identity candidates are frozen in `GEN_02_SCIENTIST_PREDICTIONS_V01.json` **prior to Phase 1 execution**.
   - All Phase 1 outputs count strictly as **exposed developmental evidence** (`White Whale II` prediction calibration, NOT confirmatory proof).
2. **Phase 2 — Bounded Comparative Discovery (`OPT-DEV-ORD` vs `OPT-DEV-POOLED` vs `OPT-GEN`, Requires Completed Phase 1 + Separate `Phase 2 GO`):**
   - Final transformation vocabulary and parameter grids are frozen after Phase 1 before any Phase 2 trajectory runs.
   - No candidate edits or redesigns may occur in response to prospective evaluation results.
3. **Prospective Independence (`P5`):**
   - Prospective qualification uses **genuinely independent construction families and new generator implementations** (`0` shared templates or `v02` seed refreshes, `0` 5-gram query/passage overlap with `ORDINARY_DEV`, `TRANSFER_DEV`, or `GEN-00` diagnostic `G-E`).
   - Prospective environments remain strictly inaccessible to designers and optimization trajectories until terminal one-shot evaluation.
   - `GEN-00` Tier 2 diagnostic `G-F` (`tier2_gf_adjudication_pack_v02.json`) continues blinded human adjudication independently of prospective natural-prose `G-F` qualification.

---

## 3. Three-Arm Comparative Discovery Lock (`P1`, `R5`, `P7`)

### 3.1 Three Symmetric Arms
| Dimension | `OPT-DEV-ORD` | `OPT-DEV-POOLED` | `OPT-GEN` |
| :--- | :--- | :--- | :--- |
| **Permitted Labeled Splits** | `ORDINARY_DEV_V02` only | `ORDINARY_DEV_V02 ∪ TRANSFER_DEV_V02` | `ORDINARY_DEV_V02 ∪ TRANSFER_DEV_V02` |
| **Candidate Pool & Proposal Grid** | Identical locked `13`-candidate pool (`M00`..`M06`) | Identical locked `13`-candidate pool (`M00`..`M06`) | Identical locked `13`-candidate pool (`M00`..`M06`) |
| **Trajectory Horizon & Eval Budget** | Max $T = 5$ selection rounds; identical candidate evals/step | Identical | Identical |
| **Optimization Objective** | Ordinary `ORDINARY_DEV` macro mean `J_ORD` | Pooled `(ORDINARY ∪ TRANSFER)` uniform macro mean `J_POOLED` | Transfer-aware macro mean + tail/worst-gap penalty `J_GEN` |
| **Common Hard Floors** | Common competence preservation, `2x IndexBytes`, `3x p95`, `0` warm alloc | Identical | Identical |
| **Scientific Contrast Isolated** | Historical ordinary-only baseline (exposes supervision-diversity blindspots honestly!) | Isolates **policy** effect vs `OPT-GEN` under **identical** labeled data (`P1`)! | Isolates **generalization policy** over pooled empirical risk minimization |

### 3.2 Exact Missing-Endpoint Normalization (`P1`, `P7`)
- **`OPT-DEV-ORD` lacks `true_bag_identical` sensitivity pairs (`ORDINARY_DEV_V02` contains only `INVARIANCE` pairs and explicit `G6`).**
- **Mandatory Rule:** NEVER assign `0.0` to absent sensitivity endpoints! Define active-endpoint indicator $I_m \in \{0, 1\}$ per arm's selection split (`I_sens = 0` on `ORDINARY_DEV_V02`, `I_sens = 1` on `TRANSFER_DEV_V02`):
  $$J(c) = \frac{\sum_{m \in \{\text{comp, rank, sens, excl}\}} I_m w_m E_m(c)}{\sum_{m} I_m w_m} - P_{\text{gap}}(c) - P_{\text{cost}}(c)$$
  with base weights $(w_{\text{comp}} = 0.40,\; w_{\text{rank}} = 0.30,\; w_{\text{sens}} = 0.15,\; w_{\text{excl}} = 0.15)$ cleanly renormalized over available endpoints (`{comp, rank, excl} -> 0.40/0.85, 0.30/0.85, 0.15/0.85` on `ORDINARY_DEV_V02`), while `OPT-DEV-POOLED` and `OPT-GEN` compare directly over the exact same full-endpoint denominator `(0.40, 0.30, 0.15, 0.15)` and shared `OPT-GEN` transfer penalty `P_gap(c) = 0.30 * max_{T in {G-B,G-C,G-D}} max(0, M_rank(G-A) - M_rank(T)) + 0.15 * max(0, min_{fam} M_comp(p_{t-1}) - min_{fam} M_comp(c))` (`P_gap = 0` inside `J_POOLED`).

### 3.3 Complexity Accounting, Tie-Breaking, Parent Retention & Stopping Rules (`R5`, `P7`)
- **Degrees-of-Freedom Complexity Penalty (`P_cost`):**
  $$P_{\text{cost}}(c) = 0.004 \cdot \text{dof}(c) + 0.005 \cdot \mathbb{1}[\text{class}=L1] + 0.010 \cdot \mathbb{1}[\text{class}=L2]$$
  where actual operator parameter + specificity counts `dof(c)` are locked per candidate in `GEN_02_CANDIDATE_POOL_LOCK_V02.json` (`M00 = 0`, `M01.3` supersedes `M01.1+M01.2` with combined `dof = 3`, NOT inflated duplicate edit count!).
- **Hard Resource & Ancestor Floors (relative to frozen `QPS_V201_NAKED` on `GEN-00 v02`):**
  - Cumulative `IndexBytes <= 2.0 * ancestor_IndexBytes` (`266,200 B` ORD -> cap `532,400 B`; `656,940 B` TX -> cap `1,313,880 B`; `1,120,847 B` G-E -> cap `2,241,694 B`).
  - `p95 <= 3.0 * 29.6 us = 88.8 us`; `warm_allocations_grew_count == 0`.
  - Ancestor competence floors from `GEN_01_COMPETENCE_PRESERVATION_CONTRACT.md` (with `G5_BOILERPLATE_LENGTH_SHIFT` pinned specifically at `Comp@B >= 0.9375, nDCG@10 >= 0.90`!).
  - Parent non-collapse: $E_{\text{comp}}(c) \ge E_{\text{comp}}(p_{t-1}) - 0.015$ and $E_{\text{rank}}(c) \ge E_{\text{rank}}(p_{t-1}) - 0.015$ on `G-A` / `ORDINARY_DEV`.
- **Parent Retention & Early Stop:** If no admissible candidate achieves net $\Delta J \ge 0.005$ over retained parent $p_{t-1}$ (or all fail hard floors), retain current parent via `M00_IDENTITY_INCUMBENT` and terminate trajectory.
- **Deterministic Tie-Breaking:** Rank ties within `|ΔJ| <= 1e-7` resolve strictly by `(complete_witness_rate DESC, dof ASC, index_bytes ASC, p95_ns ASC, candidate_id ASC)`.

---

## 4. Intervention Class, Information Brackets & Intent Boundaries (`R4`, `P6`)

1. **`M05.1` vs `L1` Punctuation:** `M05.1` operates purely over frozen `segment` IDs already emitted by `tokenize.rs:30-32` (`L0`). Any future sub-sentence splitting on `;`, `,`, or `:` alters token metadata and MUST be registered as `L1`.
2. **`M05.2` (Passive Correspondence):** Explicit `L2` structural correspondence (`is|was|are|were|be|been <V> by <Agent>`) over top-$K_{\text{pool}}$ candidate positions.
3. **`M06.1` (Explicit Validity Precedence):** Declared `OBSERVABILITY_BOUNDARY_EXTENSION` (`L2`), ALWAYS evaluated in an isolated information-matched bracket separate from metadata-free arms (`M00..M05`, `M06.2`). Requires deterministic reference timestamp `t_ref` bound at packet level (`t_now = 10_000_000` for implicit current; parsed `as_of_<T>` mapped deterministically `as_of_3000 -> t_ref = 3000`) and explicitly stands down (preserving both intervals) when query intent is flagged comparative/historical-diff (`intent_class in {"historical_diff", "comparative_versions", "explicit_version_audit"}`).
4. **`M06.2` (Textual Stale Demotion):** Explicitly stands down (`multiplier = 1.0`) whenever query contains explicit historical, version-specific (`revision_1`, `v1`, `as_of`), comparative (`diff`, `compare`, `between`), or supersession-inquiry intents (`superseded`, `deprecated`, `obsolete`, `legacy`, `history`) so legitimate requests for superseded or comparative texts are never blinded!
5. **`M01.3` (Pure Composition `R3`, `P3`, `P6`):** Strictly `M01.1` composed with `M01.2`, with ZERO cosine/Jaccard damping added, explicitly encoded as superseding simultaneous `M01.1 + M01.2` (`replaces: ["M01.1", "M01.2"]`).
