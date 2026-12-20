# FIREFLY V · SBP-03 · The Authority of Change

- **Program:** FIREFLY (`Camp II · Ridge of Selective Stability`)
- **Campaign:** `sbp-03-authority-of-change-v01`
- **Science Lead:** Scientist 1 | **Operator:** Hildi
- **Disposition:** `INDEPENDENT_EXPLORATORY_RESEARCH` | **Qualification:** `HOLD`
- **Execution:** CPU-only (`CUDA_VISIBLE_DEVICES="-1"`, `<= 2` CPU threads, Windows `BELOW_NORMAL_PRIORITY_CLASS` `0x4000`)

## Parent Reference
- `SBP-02R`: `research:run:sbp-02r:firefly4:20261202T0007Z` (`proposed`, preserved read-only)

## Gated Research Stages
- **Stage 0 (`src/stage0_integrity.py`):** Mandatory regression checks (immutable event streams, independent initial state copies, reversed arm evaluation order, forbidden hidden-label tests, zero-vector tiebreak/undef conditional risk guards) + `HISTORICAL-SCIENTIFIC-ADDENDUM.md`.
- **Stage A (`src/stage_a_validity.py`):** Field-specific validity vs packet-level freshness across identity/relation/temporal/reassignment crossings (`V00..V07`).
- **Stage B (`src/stage_b_evidence.py`):** Likelihood-odds chain math, relevance vs coherence, dependency & provenance regimes, late defeaters, and matched mechanism bank (`H03`).
- **Stage C (`src/stage_c_arbitration.py`):** `I / V / F` chain separation vs matched calibrated unified policy (`H07`), binary Bayes commit utility (`B, C`), finite evidence acquisition, crossed `I&V x Feasibility`, and proposal TOCTOU invalidation (`C5`).
- **Stage D (`src/stage_d_supersession.py`):** Bounded two-tier supersession-integrity microstudy (`H12`), write-through/back/flush/watermark/tombstone/unknown controls, authority-metadata starvation lower bound (`2^N -> N bits`).
- **Closeout (`src/build_sbp03_deliverables.py`):** Compiles full receipts, registries, ledgers, 23 handoff answers (`SCIENTIST-HANDOFF.md`), and registers `proposed` in Kammi.
