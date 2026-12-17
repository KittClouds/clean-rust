# F01-R A003 Optimization Status V03

Attempt: `phase-h-a003-a003`  
Campaign: `abyss-chiasma-folded-eye-f01-r-v01`  
Disposition: `F01_R_PHASE_H_PARTIAL__EXPLICIT_BLOCKER`  
Qualification: `HOLD`

## Implementation and correctness

This append-only A003 successor implements the six proposed code-level changes in an isolated copy of A002. A002, the Foundry checkout, and all earlier attempts remain unchanged.

- `Fixed<20>` stores ten `u64` limbs, inserts products locally, uses positive/negative carry-save recomputation, extracts RN32 at word granularity, and checks subtraction overflow.
- Receipt production computes changed-coordinate lists once and derives the exact endpoint scores in the same traversal.
- Certified Eye consumption borrows shared immutable endpoint vectors and applies sparse updates without cloning either full vector or constructing temporary edit vectors. Producer certification binds the exact score, identity, generation, and raw endpoint bits.
- E1's scalar path bound scans only the edited-coordinate union.
- Rectangular support folds across boundaries and retains the event-replay reference; it falls back to that reference where reordering could change checked-overflow behavior.
- The harness reuses receipt frames, keeps small collections inline, and removes the throwaway identity map and per-Eye JSON formatting from the hot path.
- The runner, dependencies, and staged inputs are isolated to this attempt. Release artifacts target `D:\abyss-chiasma-folded-eye-f01-r-target`; G: was not written.

Verification receipts:

- Core release suite: 23 passed, 0 failed.
- Receipt/observer release suite: 6 passed, 0 failed.
- Inherited A003 controls: malformed receipt refusal, signed-zero preservation, invalidation, conflicting-commit refusal, stale-summary prevention, anchor revocation/readmission, and checkpoint recovery passed.
- Independent Python `Fraction`/RN32 parity: 6 frozen population/stratum cells, 288 rows per cell, 1,728 total, 0 mismatches. The checker also validated exact fixed-score encodings, RN32 output bits, identities, and reconstructed receipt digests against binary SHA-256 `424a44003c0fac6de620b2ba10451a8bb6a281bd8d20c3193e80c629cf60142d`.

## Economic result and blocker

No timing or speedup result is admitted. Matched timing attempts were stopped by the required quiet-host gate before the benchmark child launched:

| Attempt | Result | Host CPU samples | Child launched |
| --- | --- | --- | --- |
| A002, DEV, warm, M=8 | `ABORTED_QUIET_HOST` | 22.85–25.57% | No |
| A002, DEV, warm, M=4 | `ABORTED_QUIET_HOST` | 14.07%, 26.00%, 25.71% | No |
| A003, DEV, warm, M=4 | `ABORTED_QUIET_HOST` | 49.34%, 43.68%, 39.57% | No |

The 15% maximum was not relaxed. The three refusals remain in the shared resource run journal and are included in cumulative charges. At stop, A003 had 130.179 CPU seconds and 324.631 wall seconds left; the campaign had 2,371.267 CPU seconds and 4,979.283 wall seconds left. Missing timing evidence is not zero cost.

Consequently, allocation and latency improvements remain structural hypotheses, and warm/cold crossover and lifecycle economics remain unavailable evidence. The six optimization changes have not been validated as faster by native benchmark measurements.

## Remaining scientific limitations

- E2 does not have an admitted latent anchor for this frozen binary32 score contract; it refuses the enclosure and uses exact E0 fallback.
- E4 lacks admitted multianchor lineage and uses exact fallback.
- E5 retains the prior operation-count selector; this work does not establish an economical adaptive policy.
- Evidence delivery remains an in-process bounded channel. Cross-process transport and cold-storage savings were not measured.
- The A002 integrated HG5 matrix remains incomplete; A003 does not close A002 HG5 or HG6.

Terminal status: `F01_R_PHASE_H_PARTIAL__EXPLICIT_BLOCKER`. This work is ready for scientific review as correctness-verified exploratory evidence, with economics pending a separately admitted quiet-host window. Qualification remains `HOLD`; no promotion or F02 execution is authorized.
