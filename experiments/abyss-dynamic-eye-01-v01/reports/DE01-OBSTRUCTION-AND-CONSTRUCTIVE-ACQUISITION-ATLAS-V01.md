# DE-01 Obstruction and Constructive Acquisition Atlas

The bounded exact finite-field arm tests row-space sufficiency `row(T) ⊆ row(O)+row(B)` and exhaustive minimum-cost subsets from a frozen admitted row menu. A source-read boundary returns only selected admitted candidate rows; the candidate is not given raw-world access.

| Control | Result | Selected rows | Candidate evaluations | Cost units |
|---|---|---:|---:|---:|
| construct-row-missing-v1 | SUFFICIENT_ADMITTED_SYNTHESIS | [1] | 8 | 1 |
| construct-already-sufficient-v1 | SUFFICIENT_ADMITTED_SYNTHESIS | [] | 4 | 0 |
| construct-unauthorized-direction-v1 | OBSTRUCTION_NO_ADMITTED_SET | [] | 2 | 0 |
| construct-costly-synthesis-v1 | SUFFICIENT_ADMITTED_SYNTHESIS | [0, 1, 2, 3] | 16 | 4 |

The controls include missing direction, already sufficient observation, no admitted separating set, and a deliberately costly synthesis. These establish bounded linear behavior and a no-admitted-set refusal for the supplied menu. They do not establish universal impossibility when a menu is incomplete.

**Unavailable:** a general obstruction-pair compiler over arbitrary finite worlds, the frozen nonlinear expression grammar, CEGIS/search-exhaustion studies, sparse-vs-dense source arithmetic accounting, continuation to future task mutations, and an independent general-purpose trusted evaluator. No general code generation claim is made.
