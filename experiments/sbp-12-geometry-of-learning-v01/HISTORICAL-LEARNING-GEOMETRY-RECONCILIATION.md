# HISTORICAL LEARNING GEOMETRY RECONCILIATION (`Stage 0A–0B`)

## 1. Stage 0A: SBP-11 `binary_gf2_d6` Continuation (`K=8 -> 16`) Audit
- **Historical Evidence Check:** In immutable `sbp-11-anatomy-of-plasticity-v01`, `RESULTS.json` recorded `continued_frozen_at_8 = 0.52812` and `continued_updated_to_16 = 1.00000`, while `stage_e_grand_challenge` (E2 GF(2)) recorded `1.00000` by `K=16` (`6`-row basis built first). Inspection of `sbp-11/INTERVENTION-LEDGER.jsonl` confirms no explicit per-episode GF(2) rank-at-8 field was written to the Stage B summary ledger (`raw_rank_at_8_receipt_present_in_sbp11_ledger = false`), whereas `stage_b_interventions.py` explicitly generated a rank-3 subspace (`r3_vecs`) for indices `0..7` before completing rank-6 in `8..15`.
- **Historical Preservation Rule:** Original SBP-11 files remain strictly untouched and unmutated.
- **New Explicitly Labeled SBP-12 Stage 0A Paired Fixtures (same frozen GF(2) solver, DEV seed `3111`, `n=24` eps):**
  1. **`fixture_fullrank6_by_K6`** (full rank 6 in indices `0..5`): `BA(K=6) = 1.000000`, `BA(K=8) = 1.000000`, `BA(K=16) = 1.000000`.
  2. **`fixture_partial_rank3_through_K8_full_by_K16`** (rank `3..3` through `K=8`, completed by `K=16`): `BA(K=6) = 0.463085`, `BA(K=8) = 0.463085`, `BA(K=16) = 1.000000`.
- **Disposition:** Resolving `0.52812` vs `1.00000` is purely rank-schedule timing (`rank=3` at `K=8` vs `rank=6` by `K=6`), not a contradiction in the canonical GF(2) elimination solver.

## 2. Stage 0B: Algebra Mismatch, Conditioning vs Anisotropy, and Bilinear Symmetry
- **GF(2) vs Real-Linear Parity Mismatch (XIII E2):** Real-valued LMS/RLS (`0.4837` / `0.4659`) failed GF(2) parity in SBP-11 because XOR parity `(x . w) mod 2` is non-linear in $\mathbb{R}^d$; this algebra mismatch must not be conflated with Euclidean update-direction inefficiency.
- **Conditioning vs Spectrum:** SBP-11 Stage C `d8_K16_clean` (`RLS=0.0000`, `norm_LMS=0.1149`) & `E2` real regression established covariance conditioning gaps, evaluated directly in Stage B under exact diagonal vs rotated matched-spectrum pairings.
- **XIII Stage D Bilinear Symmetry (`D10 == D01`):** Direct correlation score and normalized plastic transform share identical algebraic equivalence for scalar bilinear matching — a single redundant algebraic role, not two independent mechanisms.

## 3. Stage 0C–0E Instrument & Preflight Verification
- **ABI Guarded Attributes:** `18` forbidden latent fields all raise `AttributeError` on get/set (`all_forbidden_blocked = True`).
- **Runtime Latent Tamper Invariance:** Mutating latent truths across seeds produces identical learner output (`1.249910720664 == 1.249910720664`).
- **Preflight Cap Enforcement (`8,192 B / 16,384 B`):** Direct cap exceedance raises `AllocationCapError = True`; `d=64 fp64 packed RLS` (`blocked=True`) and `d=64 fp32 packed RLS` (`blocked=True`) reject before allocation, whereas `d=64 fp64 DC-FD (r=4)` fits cleanly (`persist=5696 B`, `peak=14976 B`).
