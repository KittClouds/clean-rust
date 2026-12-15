# DE01 Independent Reference Contract · V01

Candidate policies and references are separate modules and receive different interfaces. References may inspect full synthetic worlds; executable policies receive only task contract, permitted history, admitted observations and declared costs. The exact oracle, realized winning set, hidden scores and future observation outcomes never enter policy selection.

## Reference instruments

1. **Finite worlds:** exhaustive enumeration of task-equivalence classes, fixed sufficient subsets/orders, exact adaptive dynamic programming over `(feasible_world_mask, activated_setup_mask)`, and independent cost replay. Positive rational/integer world weights only. State/transition caps fail closed.
2. **Authority:** exhaustive pairwise view-fiber checks and transcript comparison over all admitted worlds and operation IDs.
3. **Numerical top-k:** Python arbitrary-precision integer dot products, complete candidate sorting by `(score descending, canonical ID ascending)`, explicit scope filtering and witnesses.
4. **Decision fields:** exact integer/rational crossing comparison, open intervals and boundary-point ownership. Closed-region approximations are tested separately from true tie ownership.
5. **Mutation:** recompute the full task after complete changed-ID receipts; compare regional survival/repair against the exact result. Incomplete receipts refuse.
6. **Cooperation:** validate every source/generation/candidate/task/units/scope/evidence binding before interval intersection; independently verify exact outputs per recipient.
7. **Refinement:** enumerate all subsets for small interval instances and compare the weighted bipartite vertex-cover/min-cut construction; executable selectors see no realized scores or winning set.
8. **Construction:** finite-field rank/kernel checks use a separate elimination implementation; bounded expression candidates are evaluated against every world, not only sampled obstruction witnesses.
9. **Integrated trace:** recompute exact task output and evidence from source fixtures and compare every returned field, acquisition identity, and generation.

## Parity policy

All admitted populations have frozen source hashes, deterministic seeds, generation IDs and task contracts before candidate selection. DEV may shape policies; frozen SELECT and STRESS do not. Every mismatch, refusal, timeout, invalid certificate, resource refusal, retry and verifier correction is retained as separate evidence. No approximate result is accepted under an exact contract.

## Arithmetic and resource bounds

Scores use checked signed integer arithmetic under declared coordinate/dimension maxima. Rational geometric comparisons use checked cross-products; overflow refuses. Finite-world DP is capped at 100,000 states and 1,000,000 transitions. Constructive search is capped at 100,000 candidate evaluations, expression depth 4, 64 nodes, field dimension 32 and prime at most 257. No unbounded world enumeration or operator search is permitted.
