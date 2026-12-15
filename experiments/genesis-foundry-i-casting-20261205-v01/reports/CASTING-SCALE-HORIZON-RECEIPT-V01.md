# CASTING-SCALE-HORIZON-RECEIPT-V01

Stage C-07 (The Giant) · Attempt `genesis-foundry-i-casting-20261205-v01`

Directive status: **C-07 not executed.** The 1,000,000-document persistent generation was not built, persisted, verified or activated in this attempt. This receipt records what was measured at the larger scales, the reasons the 1M run was not executed, and the one projection used to support that decision. The projection is labelled and is not a measurement.

## 1. Populations

| Population | Identity | Status in this attempt |
|---|---|---|
| S01 (150 docs) | Golden population | Measured (required) |
| LONGPROSE (101 docs) | Positional and variable-length | Measured (required) |
| Historical SCALE100K (100,000 docs) | `scale100k-mixed-seed102`, population SHA-256 `76e1c56f…` | Measured (required), verification comparison-only |
| Slipstream synthetic 100K | `slipstream-synthetic-100000` (inherited SHA-256 `99b2b2e5…`) | **Not executed** (recommended) |
| Slipstream synthetic 1M | `slipstream-synthetic-1000000-v1`, SHA-256 `59ba37e5…cebe2f` | **Not executed** (conditional) |

The historical SCALE100K and the Slipstream synthetic populations are different identities and are not combined in any measurement.

## 2. SCALE100K results (the largest measured scale)

| Measure | v1 | v2 | Note |
|---|---:|---:|---|
| Persisted bytes | 282,103,911 | 148,063,221 | −47.5% |
| Artifact SHA-256 | `d18490bd…` | `48a69520…` | Byte-identical to the historical artifact for v1 |
| Fresh-process activation, read + open | 2,681 ms (earlier) / 2,045 ms (staging) | 914 ms / 1,043 ms | Atlas and activation anatomy |
| Query-result digest | `de376b99…` | `de376b99…` | Identical |
| Canonical state, independent comparison | `6b6dabb1…` | `6b6dabb1…` | Comparison-only |
| Full independent validation | Not completed | Not completed | Timed out at 901 s; see verifier receipts |

## 3. Why the 1M run was not executed (C-07 decision)

Three independent conditions each prevented a safe 1M run:

1. **Scale-level independent verification is incomplete at 100K.** The full-validation decoder timed out at 901 s, two comparison attempts failed with an unexplained exit code, and only a comparison-only run passed. A 1M persistence claim would rest on a verification that has not been completed at 100K. See `CASTING-INDEPENDENT-VERIFIER-RECEIPTS-V01.md` §3.
2. **Resource projection.** The byte-anatomy run at 100K reached a 6.08 GiB process-group commit. Extrapolated linearly to 10× the population, that would be roughly 61 GiB, against the 16 GiB hard ceiling. This is a projection, not a measurement. It is used only to decide whether to attempt the run, and it is not presented as a baseline (directive §14).
3. **Supervised budget.** The ledger's cumulative supervised execution is 2,445.9 s of the 5,400 s allowance. About 2,954 s remain. A safe 1M run would need the Python verifier as well as the Rust build and write. The Python verifier alone timed out at 100K after 901 s, so it could not complete at 1M in the remaining allowance.

Under the directive's stop conditions (§15.3), the affected treatment was narrowed to the persisted 100K results. The partial result is preserved, and no comparator was invented.

## 4. What the 1M population would have tested, and the state of each item

| Item (directive §14) | Status |
|---|---|
| Actual v2 artifact size | Not measured |
| Detailed binary section anatomy | Not measured |
| Artifact writing time | Not measured |
| Verification and activation time | Not measured |
| Activation and serialization staging | Not measured |
| Fresh-process compiled-reopen results | Not measured |
| Dense and Slipstream execution after activation | Not measured |
| Matched GNRF v1 comparator | Not produced. No v1 artifact was written. No projection from SCALE100K is presented as a measured baseline. |

## 5. Explicit scale limitations

- The largest persisted population measured is 100,000 documents, with comparison-only independent verification.
- No measured result exists above 100K for either format.
- No conclusion about persistence at the million-document frontier is supported by this attempt. Answer 12 of the closeout records this as unresolved.
