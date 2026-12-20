# DE-01 Adaptive and Setup Planning Atlas

**Qualification:** HOLD. Planner results are finite-world exact reference costs in stipulated integer units, not native CPU or acquisition timings.

The six frozen controls contain 86 world instances across menus of one to six operations, with at most 64 worlds per fixture. Exact dynamic programming passed within admitted state/transition limits on the feasible cases. One impossible task returned `UNRESOLVED_NO_ADMITTED_PLAN`, not a vacuous success.

| Control | Worlds | Adaptive expected cost | Best fixed expected cost | Adaptive saving vs fixed | Status |
|---|---:|---:|---:|---:|---|
| fw-xor-complementarity-v1 | 4 | 2 | 2 | 0.0% | EXACT_PLAN |
| fw-addressing-2bit-v1 | 64 | 3 | 4.5 | 33.3% | EXACT_PLAN |
| fw-redundant-v1 | 4 | 1 | 1 | 0.0% | EXACT_PLAN |
| fw-setup-groups-v1 | 4 | 12 | 12 | 0.0% | EXACT_PLAN |
| fw-impossible-v1 | 2 | — | — | — | UNRESOLVED_NO_ADMITTED_PLAN |
| fw-misleading-gain-v1 | 8 | 3 | 3 | 0.0% | EXACT_PLAN |

The two-bit addressing control is the positive example: adaptive 3 units versus fixed 4.5 units, a 33.3% reduction. The other feasible controls tie. The impossible control remains unresolved. Setup-group and redundancy controls guard against counting only observations while ignoring setup, and misleading-gain controls guard against partial observations that never certify the task.

**H-DE-02 disposition:** bounded support for an identifiable finite synthetic regime only. This is not evidence that the integrated adaptive Eye beats direct execution, scales beyond the admitted world menu, or wins after native setup and lifecycle costs.

The separately frozen planner cost controls stipulate direct-exact costs 1 and 25 units; those are sensitivity parameters, not measurements. `MetaObservationGuard` is limited to explicit state/transition/search-budget refusals. No general scalable metaplanner is established.
