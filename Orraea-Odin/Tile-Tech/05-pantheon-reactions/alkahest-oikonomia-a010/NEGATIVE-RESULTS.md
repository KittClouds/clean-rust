# PANTHEON-ALKAHEST-a010 · OIKONOMIA — Negative Results & Boundaries

1. **Greedy benefit-per-byte is not globally optimal (`W1`).**
   Under exact `960 B` budget, greedy bpb loses `373` benefit units to the exact 0-1 knapsack optimum (`587` vs. `960`).
2. **Independent profitable activation overcommits shared memory (`A1`).**
   Four profitable items independently request `1,152 B` against a `960 B` hard budget.
3. **Excessive sharing loses under high mutation rates (`A4`).**
   Correlated invalidation fanout reverses the sharing advantage: `SHARED` wins at `mut_rate = 0` (`1,536` vs. `4,096`) but loses at `mut_rate = 100` (`6,336` vs. `5,096`).
4. **Undamped integer pricing oscillates persistently (`A5`).**
   With step size `±6`, resource price reversed direction `99/100` ticks (fixed to `0` flips with step `±1`).
5. **Native 50M-step loop stride aliasing.**
   In `src/main.odin`, indexing `idx = step & 1023` and deciding only when `(step & 31) == 0` meant only `32` slots were ever evaluated for activation (`16` positive-utility slots active = `4,096 B < 65,536 B`), so the native loop never triggered sustained `used_b > 7/8 * pop_cap` price inflation (`price` stayed `0`). Reported honestly rather than obscured.
