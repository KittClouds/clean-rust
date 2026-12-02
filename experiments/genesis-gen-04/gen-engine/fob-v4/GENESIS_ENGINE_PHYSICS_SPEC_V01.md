# GENESIS Engine Physics Spec (V01)

**Classification:** DESIGN_ONLY. This document specifies contracts. It authorizes no implementation, no operator and no run. Each source statement is bound to the isolated tree `gen-engine-fob-v4/` (verified equal to canonical at FOB-0A) and to the V4-02G equation manifest E01–E26. New equations here are numbered E27 onward and do not replace E01–E26.

**Source identity used for binding:** `direct_runtime.rs` 51138eb2…, `pipeline.rs` 0e5ffdeb…, `acq_v01.rs` 1d5430ca…, `v3_math.rs` 1fbf4e00…, `engine.rs` 6a207132…, `pack_eval.rs` 80a9e12c…, `telemetry.rs` 80f71d58…. Historical lock records for direct_runtime and pipeline do not match current bytes (FOB-0A §3.1); bindings below are to current bytes, which are behaviourally verified against registered outputs.

---

## 1. Contract 1 — Posting representation

**Existing (VERIFIED, direct_runtime.rs 102–105):** `DensePosting { doc: u32, impact: f32 }` (8 bytes), one list per lexical, alias, morph, stem, compound and fragment key. A document appears at most once per list. Token positions are stored separately as `DensePos { field: u16, pos: u32, seg: u32 }` (direct_runtime.rs 107–112) and are read through `find_pos_slice` in the coherence loop.

**Index-time quantities:** `impact` (per posting), `df` (per list), positions, field and segment identity.
**Query-time quantities:** query groups, winner identity per (document, group), quality per key, rarity `ln(1 + (N − df + ½)/(df + ½))` (E03), visibility of each group.

**Proposed, not present:** per-list maximum impact `M_e` (corpus-derived) and optional block-max metadata. Both are index-time additions. V4-01B must not depend on block skipping: the candidate bound in the bound derivation (D4) needs no posting blocks.

## 2. Contract 2 — Candidate workspace

**Existing dense storage (VERIFIED, direct_runtime.rs 236–238):** `winners_score: Vec<f32>`, `winners_qual: Vec<f32>`, `winners_kind: Vec<WinnerKind>`, each of length `N × MAX_GROUPS`. `WinnerKind` has `u32` payloads (direct_runtime.rs 217–228), so its size is 8 bytes. Slot size is therefore 4 + 4 + 8 = 16 bytes.

**Dense model (DERIVED):** `M_dense = 16 × N × MAX_GROUPS`. MAX_GROUPS is the array capacity (32 in the cap-32 reference), not the per-query group count.

**Measured (SINGLE_HOST_DESCRIPTIVE, SCALE-DEV):** at N = 100,000 the retained workspace is 54,722,792 bytes (`S2_docs100k_len64_mixed_g8.json`). Dense winner storage predicts 16 × 32 × 100,000 = 51,200,000 bytes, which is 93.6 percent of the measured workspace. The remainder (about 3.5 MB) is per-document scalars and per-query scratch.

**Proposed touched-only storage (DESIGN):** `M_winner = O(T G)`, where T is the number of touched documents and G the query group count, plus document-to-slot mapping, reset/generation bookkeeping and indirection. Account for each term separately; do not claim total workspace complexity drops to O(T G) unless every remaining contribution supports it.

**Measured touched fractions (SINGLE_HOST_DESCRIPTIVE, SCALE-DEV, N = 10,000, 8 groups):** rare regime 1.08 percent; moderate 26.1 percent; mixed 84.3 percent; ubiquitous 99.98 percent. A touched-only design therefore reduces winner storage in rare regimes and offers little in ubiquitous or mixed regimes. Dense storage stays as a legitimate comparison arm.

**Deterministic accumulation:** any sparse design must reproduce the dense accumulation order, the winner tie rule (`cand_sc > prev_sc`, first-seen kind kept), and the f32 arithmetic.

## 3. Contract 3 — Score envelopes

Each envelope declares: covered operators, required observations, numerical assumptions, index dependencies, validity conditions and unsupported cases.

| Envelope | Covered operators | Required observations | Index dependency | Status |
|---|---|---|---|---|
| Lexical (corpus-derived) | E04, E05, E06/E07 weights | per-list max impact M_e | new field (index-time corpus pass) | DERIVED, not implemented |
| Coverage | E09, E10 | per-group weights | none beyond existing | DERIVED (C ≤ 1 by clip) |
| Pre-structural key | E11–E15, E13 continuous | lexical bound, C bound | M_e | DERIVED |
| Structural | E20–E22 | coherence components ≤ 1 | none | DERIVED: S ≤ 2·cs (bound derivation D3) |
| Query-level | existing `score_bound` | none new | none | VERIFIED in source (direct_runtime 3504–3506) |

**Unsupported cases:** entropy additive arms (E3a, E3b, E4; direct_runtime 2176–2186); NaN and infinite scores; negative weights (treated as zero by `coherence_multiplier_bound`).

## 4. Contract 4 — Structural evaluation

A stable interface returns the exact active structural score (E20–E22) for one candidate, with optional M1 observations (FOB-0B sink), and preserves existing arithmetic and tie semantics. Current implementation is the loop at direct_runtime.rs 1903–2195. The interface must not change `f_cov` (count-based), the coherence weights or the field loop order (fields 0 and 1, best over fields).

## 5. Contract 5 — Evaluation scheduler (design only)

```
FixedDepth { depth }                       // current behaviour: first K_R of the ordered inventory
Exhaustive                                 // evaluate all eligible candidates
CompetitiveBound { k, tie_rule }           // D6 of the bound derivation
```

`FixedDepth` is the historical policy (V3-A K_R 10, V3-AB K_R 24). `Exhaustive` is the reference for the competitive arm. `CompetitiveBound` terminates only when the next unevaluated envelope cannot change the exact top-k under the active tie rule. Not implemented.

## 6. Contract 6 — Diagnostic sink

Bound to FOB-0B (`fob_obs.rs`). Default `None`; the workspace owns the sink. Measured cost (SINGLE_HOST_DESCRIPTIVE, R23 T1 warm p50): sink disabled +6.35 percent over the reference clone; sink enabled +24.21 percent. Steady-state acquire allocation is identical across the three configurations; the enabled sink adds per-query copies in the menu and pack stages. Identity of outputs under sink on and off is verified (fob_verify: full equality, including f64 score bits).

## 7. Contract 7 — Resource accounting

Common units:

- Index construction: wall time (ms) and retained bytes, plus peak bytes during build (counting allocator).
- Posting traversal: postings visited (`obs_scanned` in T2a; counted separately from wall time).
- Candidate accumulation: touched documents and slots touched.
- Structural evaluation: structural evaluations (pool entries) and coherence rows.
- Ranking and evidence selection: menu and delivered counts.
- Packing: packed items, bytes and tokens (budgets 24 / 32,768 / 1,500).
- Diagnostic collection: sink bytes and copies.

Algorithmic counts are kept separate from wall-clock times. Allocation is reported per public stage (acquire, select_menu, pack); the internal split inside acquire is UNCOMPUTED.

## 8. Equation extension (E27 onward)

- **E27 Lexical envelope (corpus-derived):** `U_lex(q) = Σ_g U_g`, `U_g = max_e q_e M_e` for max-pooled groups, `Σ_e q_e M_e` for additive groups (bound D1). DERIVED; requires M_e.
- **E28 Coverage envelope:** `C(d) ≤ min(1, Σ_g max_w q_w r_g)`; C ≤ 1 by clip (E10). DERIVED.
- **E29 Pre-structural envelope:** `cs(d) ≤ U_lex(q) × 1` for the quadratic key and `U_lex(q) × 1` for the continuous key (γ + (1−γ) C² ≤ 1). DERIVED.
- **E30 Structural envelope:** `S(d) ≤ cs(d) × (1 + coh_max)`, `coh_max = 1.0` (weights sum to 1; D2). DERIVED; empirical maximum ratio 1.7 on the recorded populations.
- **E31 Candidate envelope:** `U_i = cs_i × (1 + coh_max)` with `cs_i` exact (available before positional work). DERIVED.
- **E32 Numerical envelope:** `U_i' = U_i × (1 + ε_f32)` with `ε_f32` fixed by the accumulation-chain analysis (D5). UNCOMPUTED constants.
- **E33 Competitive termination:** stop when the next unevaluated `U_i'` is below the k-th exact score (tie rule in D6). DESIGN.

## 9. Architecture boundaries

- Canonical source: unchanged by this step (hash check in the FOB-0 receipt).
- Experimental trees: `gen-engine-fob-v4/` (instrumented, sink hooks), `gen-engine-fob-v4-ref/` (reference clone for parity). Other experimental capabilities (V4-01A capacity, T2a observation, atomic packing, V4-07 tooling) are separate extensions and are not merged into this tree.
- No new retrieval operator is specified as authorized.

## 10. Open questions for Scientist review

1. Whether M_e is worth an index-time corpus pass (cost against tightness gain).
2. Whether candidate-specific coherence ceilings (D4) can be computed cheaply enough to beat the global 2·cs envelope on the recorded populations (observed maximum ratio 1.7).
3. The numerical constants of E32.
4. The impact of the rare-versus-mixed regime split on the sparse workspace decision (§2).
