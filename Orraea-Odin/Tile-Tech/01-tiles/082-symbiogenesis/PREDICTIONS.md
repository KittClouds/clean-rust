# `SYMBIOGENESIS-a001` — Pre-Committed Predictions (Written Before Any Execution)

- **Commission:** `PANTHEON · SYMBIOGENESIS-a001` (*Cellular Computational Recurrence*, Phase I only)
- **Status:** Pre-committed prior to running Python reference or native Odin experiments.
- **Zero-cheating boundary:** No task identity, target answers, future observations, or authored algorithms supplied to learners.

## Pre-Committed Predictions

1. **P1 — Task-selective communication benefit:** Communicating cells will substantially outperform independent (no-communication) cells on tasks requiring cross-position or cross-lane information flow (`delayed_parity`, `binary_addition`, `reversal`, `bounded_sorting`, `compositional_boolean`), while providing **little or no benefit** over a matched monolithic processor on purely scalar streaming `parity` (where a single 1-bit `XOR` state suffices).
2. **P2 — Geometry follows dependency structure:** Under fixed communication passes, low-diameter geometries (`hypercube`, `expander`, `star`) will match or beat `ring` on global-exchange tasks (`bounded_sorting`, `reversal`, `compositional_boolean`), whereas `ring` (and matched pipeline topologies) will be competitive on strictly local sequential tasks (`parity`, `delayed_parity`, `binary_addition`). `star` will show a hub bottleneck penalty at large `N` (`32, 64`) on high-bandwidth exchange tasks (`reversal`, `bounded_sorting`).
3. **P3 — Shared vs differentiated processor tradeoff:** Sharing one `LUT` processor across all cells will achieve dramatically smaller executable-law bytes (`O(1)` vs `O(N)`) and match or beat differentiated processors on homogeneous local tasks (`binary_addition`, `reversal`), while **losing** accuracy or requiring more search steps on heterogeneous pipeline/logic tasks (`delayed_parity`, `compositional_boolean`, mirroring Hamdi & Sasano's `-36.0 pp` parity sharing finding).
4. **P4 — Adaptive communication overhead:** Adaptive edge wiring `G` will incur message/search overhead and may **tie or lose** to matched fixed structured wiring (`hypercube`, `expander`, `ring`) in stationary habitats, while showing measurable benefit primarily when the initial wiring is mismatched or when tasks shift (`changing_hidden_rules`).
5. **P5 — Distributed recurrence ≠ continual learning:** Plain cellular recurrence without protected/sheltered memory (e.g., without `CAP`/`VERNALIS`/regenerative memory) will exhibit **catastrophic forgetting / negative transfer** on `changing_hidden_rules` when switching unannounced from Rule A to Rule B.
6. **P6 — Exact vs bit accuracy gap:** On multi-bit sequence outputs (`binary_addition`, `reversal`, `bounded_sorting`), **exact whole-sequence accuracy** will drop sharply below **bit accuracy** whenever a learner finds an approximate rather than exact transition law (echoing Hamdi & Sasano's `89.7%` bit vs `2.5%` exact reversal gap).
7. **P7 — Evidence-driven early stopping:** Stopping when cellular state stabilizes (`s^{t+1} == s^t`) will save measurable primitive ops and message transfers on already-converged inputs without reducing accuracy relative to fixed-pass stopping.
8. **P8 — Shuffled/delayed communication ablation:** Randomly permuting (`shuffled`) or adding lag (`delayed`) to inter-cell messages will degrade tasks that rely on structured routing (`binary_addition`, `reversal`, `bounded_sorting`, `compositional_boolean`) relative to intact communication.

## Failure / Falsification Criteria

Every prediction above will be graded honestly as `SUPPORTED`, `PARTIAL`, `REFUTED`, or `INCONCLUSIVE` directly from executed measurements. No prediction will be rewritten retroactively.
