# F01-R A003 Optimization Status V02

Attempt: `phase-h-a003-a003`  
Campaign: `abyss-chiasma-folded-eye-f01-r-v01`  
Disposition: `IMPLEMENTED__CORRECTNESS_VERIFIED__ECONOMICS_PENDING`  
Qualification: `HOLD`

## Implemented and verified

- The exact score body uses native `u64` limbs with localized product insertion, carry-save recomputation, word-level RN32 extraction, and direct checked subtraction.
- The consumer has a score-only certified path. It reads shared immutable endpoints, checks identity and old raw bits, applies sparse products, and avoids endpoint-vector clones and temporary edit vectors.
- The producer builds a receipt and its exact endpoint scores in one traversal over the old vectors and sparse edits.
- E1 computes its absolute path bound over only the changed-coordinate union.
- Rectangular support uses an incremental boundary fold. Its original event-replay reference remains available; a conservative overflow-order guard falls back to that reference.
- The harness shares receipt frames without per-Eye byte copies, uses inline small collections, removes the throwaway identity map and per-Eye JSON, and emits one delivery record per result.
- A versioned resource runner separates timing admission from non-timing builds/tests. The timing gate remains ≤15% background CPU; one-core affinity, memory/process limits, D: target binding, and cumulative accounting apply to every launched child. The four V01 preflight refusals and all V02 smoke failures remain preserved.

## Verification evidence

- Core release tests: **23 passed, 0 failed**.
- Receipt/observer release tests: **6 passed, 0 failed**.
- Integrated A003 release binary built successfully to the approved D: target with no warnings after cleanup.
- The inherited controls passed: five malformed receipt refusals, signed-zero identity preserved, 20 invalidations, 10 sequence checks, five conflict refusals, zero stale-summary leaks, anchor refusals, readmission, and checkpoint round-trip.
- Independent Python Fraction/RN32 verification passed for DEV, SELECT, and STRESS under both warm mmap and cold file-backed input: **288/288 outputs per cell, 1,728/1,728 total, zero mismatches**. The checker also verified exact 640-bit score encodings, RN32 results, output identity, and independently reconstructed receipt digests against the A003 binary.

The tested binary SHA-256 is `424a44003c0fac6de620b2ba10451a8bb6a281bd8d20c3193e80c629cf60142d`.

## Economic limits and arm dispositions

No performance result is claimed. The first matched A002 warm DEV fanout-8 timing attempt was refused before launch when host background CPU measured 22.85–25.57%, above the required 15% ceiling. No noisy timing data were collected. At that point A003 had 154.379 CPU seconds and 399.831 wall seconds remaining in its admitted cap.

- E2 has no admitted latent anchor for the frozen binary32 score contract. It refuses the enclosure and is independently verified to select exact E0 fallback.
- E4 still lacks admitted multianchor lineage and uses exact fallback.
- E5 still uses the prior operation-count selector; it is not evidence of a generally economical adaptive policy.
- Receipt delivery remains an in-process bounded channel. No cross-process transport or cold-storage economic advantage is claimed.

The patch is correctness-verified within the frozen synthetic scope. The speed, allocation-reduction, warm/cold crossover, and lifecycle-economics hypotheses remain unmeasured until the matched timing gate can pass.
