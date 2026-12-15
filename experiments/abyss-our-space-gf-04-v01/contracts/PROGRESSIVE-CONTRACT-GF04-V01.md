# ABYSS GF-04 Progressive Computation Contract v01

## Scope and score target

This experiment ranks synthetic candidate vectors only. For the frozen integer-grid source and query, each coordinate is the exact integer multiplied by `2^-12`; the target score is the exact mathematical dot product, represented as an integer score multiplied by `2^-24`. Candidate IDs are the contiguous unsigned integers `0..n-1`. The deterministic ranking key is `(score descending, ID ascending)`.

The `i128` integer accumulator is exact for admitted dimensions and coordinate limits. The separate GF-01 binary64 left-fold reference remains a different contract. The cancellation control records exact dyadic score `1` and left-fold binary64 score `0` for the same finite inputs.

## Output contracts

The implementation treats these as separate requests:

- **Membership:** establish which IDs belong to the exact top-k set.
- **Ordering:** establish the key order among those IDs.
- **Exact scores:** return exact scores for requested IDs; this requires full exact evaluation or an equivalent proof of the score.
- **Evidence delivery:** return the IDs with source hash, generation, units, score contract, complete population scope, and verifier receipt.

An ordering key certificate does not imply exact score delivery. Inability to finish a requested contract within budget returns `Unresolved`; an authorized full exact scan is the mandatory fallback.

## A7a · Arbitrary decoder intervals

For stored decoder matrix `B`, coefficient vector `c`, source vector `x`, and query `q`, the exact identity is `q·x = q·(Bc) + q·(x-Bc)`. No orthogonality assumption is made. Each multiplication and addition is enclosed by outward adjacent binary64 values; residual and score intervals are propagated outward and checked to contain the GF-01 exact dyadic score of the stored query and source. Nonfinite inputs, overflow, dimension mismatch, or a failed containment check refuse the certificate.

The check accounts for the actual stored `B`, `c`, source, and the residual computed from them. The bounded controls include a nonorthogonal matrix and the amendment counterexample where the omitted Gram correction makes the old bound too small. This is not a general certificate for arbitrary upstream encoder arithmetic or untracked projection error.

## A7b · Coordinate blocks

Coordinates are partitioned into disjoint blocks of eight. For an acquired set, the partial score is exact. For each unseen block `j`, the absolute residual score is bounded by `ceil(sqrt(Eq_j * Ex_ij))`, where `Eq_j` and `Ex_ij` are exact integer squared norms. The sum of these ceilings is conservative. A candidate interval is the exact acquired partial score plus/minus the remaining bound.

The `BlockIndex` stores generation- and source-bound candidate block norms. Building it scans the full authoritative candidate population once; that scan, its storage, and its lifetime are charged. Schedules are fixed coordinate order, query-energy order, and candidate-residual decision order. Bounds are intersected only when source, generation, units, and score contract match.

## A7c · Progressive bitplanes

The synthetic coordinate domain is signed 13-bit integer data. The codec stores planes from most significant to least significant. After `p` planes, each coordinate has a conservative signed integer interval. A query-sign-directed dot of those coordinate intervals gives an exact integer score interval. At all 13 planes the decoded integer must equal the source coordinate.

The codec compares progressive key certification with direct full-width exact scoring and direct full decode of the compressed payload. The source remains authoritative and retained; codec construction and overlapping storage are charged. Logical plane bytes and packed storage bytes are not claims about physical disk reads.

## A7d · Shared center and differential form

Each contiguous group stores its first vector as an `i32` center and each member's exact difference from that center as an `i16` residual. A candidate score is the common center score plus its residual score. Pairwise comparisons within a group can cancel the common center, but this cancellation is not applied across different centers. No quadratic pair table is required. The atlas compares group sizes 4, 8, and 16, reports actual residual magnitudes, construction/query time, raw and factored bytes, and overlapping-generation peaks.

## A7e · Full population coverage

Each population is partitioned into contiguous object blocks. For each block, coordinate minima/maxima yield a sign-directed exact integer score interval. A block may be pruned only when its upper ranking key is strictly below the kth exact key already obtained. The coverage receipt verifies nonempty, disjoint ranges covering every candidate ID and binds them to the frozen source hash and generation. Missing, duplicate, stale, or mismatched coverage fails closed.

## A7f · Scheduling, stopping, and fallback

The kth lower key must strictly dominate every outside upper key for exact membership. Adjacent lower/upper keys must separate for exact top-k ordering. Deterministic ties use smaller candidate ID. Exact scores are requested and delivered separately. The bounded fallback control refuses on zero byte budget or when the fallback path is not permitted, and produces an exact result when the full source-scan budget and fallback authority are present.

## Admission boundary

The results apply only to the frozen synthetic `DEV`, `SELECT`, `SCALE-4096`, and `STRESS` populations, exact integer-grid score contract, and stated caps. They do not establish geometry, semantic relevance, graph reachability, real-corpus coverage, deployed storage behavior, or production admission. Scientific qualification remains **HOLD**.
