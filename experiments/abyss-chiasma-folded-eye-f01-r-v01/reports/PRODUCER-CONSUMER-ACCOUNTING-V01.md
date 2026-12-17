# Producer, consumer and checker accounting

## Measured native comparison

A warm-resident Rust kernel benchmark used 48 frozen rows per population, 24 paired and counterbalanced rounds, and 1,152 observations per arm. The exact direct arm recomputed a current dot; the incremental arm began from an exact anchor, applied sorted sparse edits, and held a 72-byte accumulator. Exact output parity is established separately by the Fraction checker.

| Population | Direct p50 / p95 | Incremental p50 / p95 | Products per update, direct / incremental | Initial exact acquisition p50 |
|---|---:|---:|---:|---:|
| DEV | 300 / 1,200 ns | 500 / 1,000 ns | 14 / 9 | 300 ns |
| SELECT | 900 / 1,300 ns | 900 / 1,400 ns | 20 / 13 | 1,000 ns |
| STRESS | 700 / 18,600 ns | 600 / 1,100 ns | 202 / 12 | 700 ns |

The medians are sub-microsecond warm-kernel observations and are sensitive to host scheduling. DEV is slower incrementally; SELECT ties at p50; STRESS shows a promising p50 and p95 result. No general winner or complete break-even claim follows.

## Logical arithmetic identities

On all 144 rows, independent Fraction arithmetic verified `Q*X-q*x = (Q-q)*x + Q*(X-x)` coordinate-wise and at the score level. Product counts for replacement versus signed-delta forms were: DEV 434 vs 282; SELECT 658 vs 391; STRESS 584 vs 340. These are logical arithmetic counts, not a benchmark of a second native kernel.

## Cost boundary

Charged and measured: initial exact score acquisition, fixed accumulator bytes, source-row bytes, timed warm update kernels, test/checker CPU and RSS, resource ceilings and failure attempts. Not measured: producer admission, shared-source amortization, receipt/provenance checks, serialization, hashing, authentication, cold/file-backed I/O, actual disk traffic, evidence delivery, permission revocation, persistent summary construction/invalidation, recovery and lifecycle mutation.

No SIMD or external performance crates were added: the candidate is std-only and offline, and the exact integer carry chain is dependent across limbs. No mmap arm ran because this comparison was explicitly warm-resident.
