# GEN-01 · Controlled Causal Ablation Protocol (`DESIGN_ONLY`)

**Protocol ID:** `GEN-01-CAUSAL-ABLATION-V01`  
**Status:** `DESIGN_ONLY` (`execution_authorized: false`)  
**Bound Ancestor:** `research:genesis-gen-00-tier1-calibration-v02` (`art_fc344156029acc49`)  
**Rule:** Isolate single mathematical operators BEFORE evaluating any composed transformation. Keep candidate caps ($K_{\text{pool}} \le 256$), returned menu depths ($k \in \{10, 24, 32\}$), and packing budgets (`item=24`, `bytes=32,768`, `tokens=1,500`) matched across every arm unless explicitly varying an isolated parameter.

---

## 1. Block A — Complementary Witness Selection Causal Ladder (`M01` + `M02`)

Designed explicitly to test Scientist 1 hypothesis `H-QPS-SET-COVERAGE-01` (`note_b1bea6a906034b3e`) without confounding acquisition depth, set selection, and packing rescue:

| Arm ID | Scoring / Pool Acquisition | `pool -> menu` (`k`) | Packing (`menu -> packet`) | Causal Question Isolated |
| :--- | :--- | :--- | :--- | :--- |
| **`A0_INCUMBENT`** | Frozen `QPS_V201_NAKED` (`doc-local C^2`, $K_{\text{pool}}\le 256$) | Top-`k` by `V2.01` score | Greedy order-first | Frozen developmental baseline (`0/40` `G3`, `0/16` `G2_MULTI`, `0/24` cleanroom `G5_FLOOD`) |
| **`A1_POOL_RELAX_ONLY`** | Internal pool retains coverage exponent $p \in \{0.5, 1.0\}$ (or `M02.1` IDF weight) | Top-`k` still ranked by **frozen `V2.01`** | Greedy order-first | Does lowering pool dominance or IDF weighting alone promote `G3` without changing menu selection? |
| **`A2_SET_MENU_ONLY`** | Frozen `QPS_V201` `internal_pool` (`K<=256` identical docs & `GroupStrengthBatch`) | **`M01.1` submodular marginal group coverage** | Greedy order-first | Isolates pure `pool -> menu` complementary promotion on `G3` (`menu_cset: 0 -> ?`) without altering packing! |
| **`A3_PACK_ONLY`** | Frozen `QPS_V201` `internal_pool` | Frozen `QPS_V201` `returned_menu` (identical top-`k`) | **`M01.2` coverage-density packing** | Isolates pure `P5` packing starvation rescue on `G2_MULTI` (`16`) & cleanroom `G5_FLOOD` (`24`) with fixed ranks! |
| **`A4_SET_MENU_AND_PACK`** | Frozen `QPS_V201` `internal_pool` (`K<=256`) | **`M01.1` marginal group menu** | **`M01.2` coverage-density packing** (`M01.3`) | Measures synergy vs interference of joint set-menu + density-packing on the exact same internal pool! |
| **`A5_POOL_EXH_ORACLE_DEPTH`** | Full `search_exhaustive_into` (`K_pool = N`, unbounded pool check) | Top-`k` with/without `M01.1` | `M01.2` | Diagnostic upper bound separating true `256`-cap loss (`S_pool_cap_truncation`) from `pool->menu` cutoff |

**Required Reporting on Block A:**
1. Separate `MenuRecall@k` (individual witness fraction) from `CompleteWitnessSetAcquired@k` at `k in {10, 24, 32}`.
2. Verify `G5_BOILERPLATE_LENGTH_SHIFT` (`16/16`) and `G2` `nDCG@10` do NOT collapse when $\lambda$ in `M01.1` or $\beta$ in `M01.2` increase.
3. Explicitly confirm causal attribution: gain counted as `pool -> menu` ONLY where `A2_SET_MENU_ONLY` strictly exceeds `A0_INCUMBENT` AND `A3_PACK_ONLY`; gain counted as `packing-only` ONLY where `A3_PACK_ONLY` resolves `P5` starvation over identical `returned_menu`.

---

## 2. Block B — Independent Field Balance & Coverage Sweeps (`M02`, `M03`)

Vary **one factor at a time** before combining:
1. **`M03` Title-Weight & Document-Length Damping Sweep:**
   - Grid: `w_title in {1.0, 1.25, 1.5, 2.0}` × global total-length damping $\alpha \in \{0.0, 0.25, 0.50\}$ (`min(1, avg_total / doc_total)^alpha`), keeping coherence & coverage fixed.
   - Contrast targets: `G5_BOILERPLATE_LENGTH_SHIFT` (`BM25F` `16/16` advantage) vs cleanroom `G5_FEASIBLE_FLOOD_PRESSURE` (`BM25F` `0/24` title-copying failure vs `BM25S` `24/24`).
2. **`M02` Coverage Geometry Sweep:**
   - Grid: `coverage_exponent in {0.5, 1.0, 1.5, 2.0}` and `M02.1` IDF-weighted vs uniform $1/G$ coverage, evaluated with `M01` OFF first, then with `M01.1` ON.
   - Sentinel gate: must still reject `SENTINEL_P3A_COVERAGE_FLOOR_DEATH` (`1/7` overlap) when $c_{\text{floor}} = 0.2$ is retained.

---

## 3. Block C — Positional Coherence & Structural Correspondence Ablations (`M05`)

To avoid conflating passive-voice syntax with order-weight tuning (`GEN-01 §3.D`):
1. **`C0_ORDER_WEIGHT_ZERO` (`w_order = 0.0`):** Single-parameter ablation confirming whether passive failure disappears ONLY by collapsing `32/40` `true_bag_identical` sensitivity (`0/40` expected tie).
2. **`C1_COHERENCE_LEAVE_ONE_OUT`:** Zero each of `{proximity, order, phrase, segment}` individually on `GEN-00 v02` to measure unique marginal contribution to `G2` (`32/40` pairs), `G5` (`nDCG@10`), and `G6_IMPLICIT` (`exact_phrase=1.0` draft boost!).
3. **`C2_SEGMENT_LOCAL_ORDER` (`M05.1`):** Isolated change swapping global greedy order for within-segment/clause bounded window order (`+0` index overhead).
4. **`C3_PASSIVE_VOICE_CORRESPONDENCE` (`M05.2`, `L2`):** Isolated activation of deterministic passive auxiliary `(is|was|are|were|be|been) <V> by <Agent>` role correspondence over `C2`/`A0`, checking BOTH:
   - Gain on `passive_voice_active_query` + `cleanroom_passive_voice` (`0/8 -> target >= 6/8` or `8/8`)
   - Strict `0` regression on all `32/32` non-passive `true_bag_identical` pairs and `0` spurious triggers on `G4`/`G5`!

---

## 4. Block D — Deterministic Lexical Representation Ablations (`M04`)

Evaluate `L1` representation changes strictly on exact `IndexBytes` + sensitivity impact:
1. **`R1_COMPOUND_ONLY` (`M04.1`):** Split `_`, `-`, `CamelCase` with exact token $q=1.0$ and split/fused expansion $q \in \{0.65, 0.80\}$ inside existing `QueryGroup` pooling; measure `P2a` resolution (`16/16` target) AND verify `0` false collisions across `cfg_alpha` vs `cfg_beta` (`G1_CASE_MORPH_SYNTAX`).
2. **`R2_MORPH_ONLY` (`M04.2`):** Rule-based inflection canonicalization ($q=0.70$) WITHOUT compound splitting; test on `G1_COMPOUND_AND_MORPH` (`24` q) + `G2` negation/modality checks.
3. **`R3_COMPOUND_PLUS_MORPH` (`M04.1 + M04.2`):** Joint `L1` representation arm testing compound + inflection synergy (`G1_COMPOUND_AND_MORPH` `40` q + `G3` `CtrlRoute0N0`), verifying `IndexBytes <= 2.0x` and `p95 <= 3.0x`.

---

## 5. Block E — Temporal Compatibility Separation (`M06` Boundary Contract)

1. **`T0_TEXT_ONLY_PROVENANCE` (`M06.2`, `L2`):** Restricted strictly to document text (no structured validity fields); measures text-only stale draft suppression alongside false-positive checks when text merely *discusses* supersession rules.
2. **`T1_OBSERVABILITY_EXTENDED_VALIDITY` (`M06.1`, `L2 + Extension`):** Explicitly flagged as **`OBSERVABILITY_BOUNDARY_EXTENSION`** consuming `validity_from_ms`, `validity_to_ms`, `revision_group`, and query `t_ref`. MUST be reported alongside — never disguised inside — metadata-free lexical rankings, verifying BOTH `correct_witness_retrieval_rate` AND `stale_evidence_exclusion_rate` independently on `G6_EXPLICIT` (`as_of_3000` historical correctness!), `G6_IMPLICIT` (`0.000 -> ~1.000`), and `G3`!

---

## 6. Sequence & Epistemic Hygiene Rules
- Run Blocks `A`–`E` ONLY on **fresh `GEN-01` / authorized DEV packets** or **post-review `GEN-00 v02` DEV splits** as specifically authorized by a future `GEN-02 GO` — NEVER consume `PROSPECTIVE_QUAL_FROZEN`, `H1-QUAL-v04`, or `Custody V02`.
- Keep all mechanism ablations strictly independent of Tier 2 (`G-F`) human adjudication until Tier 2 is frozen and adjudicated independently.
