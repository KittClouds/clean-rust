# PANTHEON-ALKAHEST-a010 · OIKONOMIA — Mathematical Witness

1. **Greedy benefit-per-byte suboptimality (`W1`, `OFFLINE-OPTIMUM-WITNESSES.json`):**
   - Budget `960 B`; items `(f0, 64 B, 65)`, `(f1, 512 B, 512)`, `(f2, 448 B, 448)`, `(f3, 128 B, 10)`, `(f4, 256 B, -40)`.
   - Exact integer cross-multiplication greedy picks `f0` (`b/w = 65/64 > 1`), then `f1`, then `f3` (`704 B`, benefit `587`).
   - Exact 0-1 knapsack picks `f1 + f2` (`960 B`, benefit `960`). **Exact regret = `373`.**
   - Independent profitable activation requests `1,152 B > 960 B` (overcommit).
2. **All-uneconomical population (`W2`):** Budget `512 B`, all items negative benefit → exact optimum selects `∅` (`0 B`, benefit `0`).
3. **Shared-constituent crossover (`SHARED-CONSTITUENT-LEDGER.csv`):**
   - Low mutation (`mut_rate = 0`): `SHARED = 1,536` < `INDEPENDENT = 4,096`.
   - High mutation (`mut_rate = 100`): `INDEPENDENT = 5,096` < `SHARED = 6,336` (invalidation fanout dominates storage rent).
4. **Damped vs. undamped integer price homeostasis:**
   - Step `±6`: `99` direction flips in `100` ticks.
   - Step `±1`: `0` direction flips in `100` ticks.
5. **Version & byte-cap safety:** Shared version bump forces lazy refresh on all 4 dependents (`0` stale escapes); hard cap never exceeded (`0` violations).
