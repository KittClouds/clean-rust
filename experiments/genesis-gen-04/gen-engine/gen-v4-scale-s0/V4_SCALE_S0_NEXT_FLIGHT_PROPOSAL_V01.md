# GEN-V4-SCALE: next-flight proposal (for Scientist 1 and Scientist 2 review)

**Status:** proposal only. Not authorized. The operator does not execute it automatically (directive §11, §14).
**Basis:** `V4_SCALE_S0_FINDINGS_V01.md` and `V4_SCALE_S0_OPPORTUNITY_MATRIX_V01.json`.

## Order of experiments

### S1a. Ordinal reconstruction shadow (first, cheapest, falsifiable)

- **Question:** does the reconstruction lemma (non-additive groups, max path) hold bit-exactly on every slot of every query?
- **Method:** shadow the 5-byte ordinal representation next to the full representation in a diagnostic build. Compare decoded `kind`, `qual` and `score` against the full arrays, for every slot written, on R23 (179 replacements), SCALE mixed and SCALE ubiquitous, and S01.
- **Fail-closed test:** force an additive group in a synthetic case and check that the fallback engages.
- **Attribution:** winner-state representation only. No retrieval change.
- **Output:** exact-equality counts, fallback trigger count, memory counted with the counting allocator (expected 19.5 MB at 100K, derived).
- **No speed claim.**

### S1b. Sub-stage metrology (prerequisite for prioritizing everything else)

- **Question:** what fraction of acquisition time is posting traversal, accumulation, eligibility, structural scoring and the sort?
- **Method:** timers at the stage boundaries of `search_into_impl` and `v3_build_pool`, outside the per-posting path. Build a timers-off reference and a timers-on build; compare outputs bit-exactly and report overhead.
- **Why first:** without it the Q1/Q2, singleton and windowed priorities rest on work counts only.
- **Hardware counters:** attempt only if access is authorized; otherwise record NOT_MEASURED.

### S2a. Partial selection equivalence (Q1) on the scale regimes

- **Question:** does exact partial selection followed by survivor sorting reproduce the pool order bit-exactly on SCALE mixed (`A/E` = 0.12) and ubiquitous (`A/E` = 0.02)?
- **Method:** shadow comparison first, then timed build only if S1b shows the sort is material.
- **Conditions:** full-inventory metadata; separate contract for ranks beyond `K_A`.

### S2b. Singleton fast-path shadow

- **Question:** do the fast-path conditions hold on every singleton, non-additive slot, including the `cand_sc > 0` guard?
- **Method:** shadow equality on R23 (39 % by count, 75 % by work), SCALE mixed and ubiquitous. Timed build after S1b.

### S2c. Min-df fold shadow

- **Question:** does the group-completion fold equal the post-hoc minimum on every query?
- **Method:** shadow integer equality. Cheap.

### Deferred

- **W2 / W3 (touched-only):** low yield in the tested regimes (`T/N` ≥ 0.84). Revisit only with a measured sparse 1M regime.
- **Windowed traversal:** requires the Tier-2 two-stream proof and the `rev_max` pre-pass. Largest proof burden. Residency unmeasured.
- **Future lossless index:** index retains 249.84 MB at 100K (82 % of total retained). Not assessed in S0. Its measurement is a separate question and should be scoped as its own experiment.

## What this proposal does not authorize

- Any implementation of W1–W3, O1, O2, GAM, singleton, min-df fold, Q1/Q2 or windowed traversal in canonical source.
- Any qualification claim. Every mechanism is NOT TESTED.
- Use of gate4 original, G0-T2, sealed populations, or any fresh qualification population.
- Phase II.

## Open items to resolve before S1a

1. Scientist 1 and Scientist 2 disposition of the S0 findings.
2. Scope of the 1M regime (analytical or resource-conditional) and whether any sparse regime is authorized.
3. Whether hardware counters are authorized on this host.
4. Whether S01 and LONGPROSE should be included in the S1a shadow set.
