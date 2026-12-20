# TR01-R02-DEPENDENCY-AND-ECONOMICS-V01 · Invalidation, deferred observation and break-even

Campaign: thist-tr01-gf-03-moving-forest-v01 (Greenfield III, The Moving Forest). Scientific base: f307b8d4e780568a1b9c48a97723da12ff8633cf.

Status: measured; definitions stated. Lifecycle: proposed. Qualification: HOLD. Review: AI-only exploratory evidence, not human-adjudicated, not independently verified.


## Dependency rule
A pair's distance depends on the edges of its path. Relocating subtree(s) changes edge(s) only, so a pair can change only if exactly one endpoint lies in subtree(s). Measured: changed ⊆ dependent in every case; no violation.

## Crossing census (exact, full tree)
- Pairs in the tree: 36,018,828.
- Sum over non-root nodes s of s·(N − s) = 255413078.
- Largest single node: 1,094,767 crossing pairs.

These are our definitions. The scientist's reported invalidator counts (17,982,636; 18,036,192; 6,485,511; 29,533,317) are **not reproduced**; their definition depends on the archive, which was not admitted.

## Deferred observation cost (observer queries only, wall-clock, one machine)
- Lazy relative observer: 812.0 ns per query.
- Eager: materialize absolute positions 6.417 ms per move; stable-formula lookup 453.3 ns per query.
- Break-even: 17,889 queries per move before eager materialization pays for itself.

Interpretation: lazy evaluation is the default for this tree size; eager materialization pays only for very many queries per relocation. Single-machine numbers, not a benchmark.
