# BANK-08 Stage 08B Contract v01 — Procedural Curriculum Factory

**Status:** frozen for an in-memory, development-only factory smoke.

## Purpose

Generate fresh finite rule-acquisition families whose support count and independent constraint rank are controlled separately. Expose only support examples and unlabeled query inputs on the public surface. Keep latent rules, query labels, split, seed, target rank, and case-purpose metadata evaluator-side.

The stage is an instrument-construction check. It does not measure a learned system, estimate human learning, or qualify a transfer claim.

## Fixed smoke matrix

The first smoke crosses:

- Splits: `TRAIN`, `DEV`, `TRANSFER` (disjoint deterministic seed ranges; not a protected or confirmatory split claim).
- Latent dimension: `d=8`.
- Target support rank: `r ∈ {2,4,6,8}`.
- Support count: `m ∈ {8,16}`.
- Representation: identity or an invertible coordinate permutation.
- Query count: 24 unique inputs, none equal to a support input.

This yields 48 deterministic families. Rows within a family, paired representations, and repeated world templates are not independent scientific units.

## Generation and witness rules

1. Choose exactly `r` independent support vectors, then fill to `m` with vectors in their span; labels are generated from one hidden linear rule.
2. Verify the realized support rank exactly equals the requested rank.
3. Generate unique queries disjoint from the support input set and derive labels only in the evaluator partition.
4. Coordinate permutation must transform support, queries, and hidden rule consistently; it cannot change exact posterior counts or query identifiability under the matching permutation.
5. Compare the production GF(2) eliminator against a separately implemented exhaustive coefficient enumerator for every smoke family/query.
6. Any generation inability, mismatch, or inconsistent truth fails the family; no retry may inspect a contender or prefer a successful outcome.

## Acceptance checks

- All 48 matrix cells generate deterministically with exact requested rank.
- Every public query is unique and absent from that family's support inputs.
- Evaluator labels agree with the hidden rule, and the support history is consistent.
- Exhaustive reference counts match the 08A solver for every generated query.
- Invertible coordinate permutations preserve family-level algebraic diagnostics.
- The smoke writes no corpus rows, queries no downstream model, and leaves all BANK-01–07 artifacts untouched.

## Scope limits

The dimension-8, four-rank smoke is deliberately small. Seed ranges are engineering split hygiene, not evidence of generalization. No model training, hyperparameter choice, architecture comparison, cross-domain claim, or performance promotion is authorized by this stage contract.
