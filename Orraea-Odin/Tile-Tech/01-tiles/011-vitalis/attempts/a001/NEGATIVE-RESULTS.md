# VITALIS · `vitalis-a001` Negative Results & Honest Boundaries

Authority: `proposed` · Qualification: `HOLD` · Review: `ai_only_self_audit`.

1. **`V9-B` Virgin Organism `64 B` Regulator Transplant hurt cold-start performance (`delta_total = -11,550`, `early_delta = -22,261`):**
   - Donor Organism A (`perm_shift = 0`, trained `4,096` ticks) converged to hyper-aggressive exploration `(expl_period=4, surprise_thr=32, ratio_lux_q8=96)`.
   - When stripped of all task `Q`-values and transplanted into untrained Virgin Organism B (`perm_shift = 2`, `64` fresh seeds), newborn default `(24, 80, 32)` scored **`1,141,914` (`early = 318,595`)** vs transplanted **`1,130,364` (`early = 296,334`)**.
   - Lesson: transplanting a **steady-state** volatile-world exploration cadence directly into a **cold-start** virgin learner impairs early exploitation before initial `Q` estimates settle. A phase-aware transplant would need to reset or damp `expl_period` during virgin bootstrap.
2. **`V8-D` Waiting-Time Crossover Shift (`seen_thr = 12`):**
   - Raising `seen_thr` from `6 → 12` cleanly eliminated all `512/512` false investments on `transient_8` (`ROI: -14,848 → 0`), but waiting `12` ticks consumes `12` ticks of remaining payoff horizon. Consequently, `b_24` (`-9,728`), `b_28` (`-7,680`), `b_32` (`-5,632`), `b_36` (`-3,584`), and `b_40` (`-1,536`) all lost money relative to `never_invest = 0` (break-even shifts from `N_g = 32` up to `N_g = 44`).
3. **`V8-A` vs `fixed_lease` on Calm Worlds (`stable`, `partial`, `drought`):**
   - `sigma_reg` beat `fixed_adaptive` on all `5/5` worlds and beat `fixed_lease` on `switch` (`4475 vs 4433`) and `hidden` (`4298 vs 4169`), but trailed `fixed_lease` slightly on `stable` (`7494 vs 7789`), `partial` (`4888 vs 5070`), and `drought` (`7421 vs 7610`) because `fixed_lease`'s deterministic `32`-tick sweep avoids random exploration misses in low-churn contexts.
4. **`V8-B/C` Single-Faculty Lease Isolation (`lease_coalition`):**
   - Probing a bare individual faculty (`1 << ov`) destroyed coalition synergy on `pair`/`triple` phases (`total_util = 626,671` vs `5,286,435` for `fac_lease_adaptive`'s `best | (1 << ov)`).
5. **`V8-E` Random Exploration Floor (`206 bp` total fraud picks):**
   - Forced `t & 15 == 0` uniform exploration across 3 faculties generates `~208 bp` random fraud picks regardless of `trust_q8`. Separating exploitative picks revealed the real effect: **`835 → 168` (`-79.88%`)**, with `trust_q8` collapsing Faculty 1 from `255 → 1` (`mean_trust = [250, 1, 230]`).
6. **`V7` `Admit_12d_8g8_256B` Underperforms `LRU_16`:**
   - Paying `8 B/entry` for ghost timestamps leaves only `12` data slots (`63.02% < 63.90%`). Only compacting ghost entries to `4 B` key-only (`Admit_14d_8g4_256B`) clears `LRU_16` (`66.15%`, `+2.25 pp`, `-85.34%` writes).
7. **On-Disk Reference Mapping & Scope:**
   - `vitalis-sigma-iii-20261222` returned `RESOURCE_UNAVAILABLE_OR_DENIED` on the agent principal; on-disk `D:/1Download/Vitalis_Sigma3/vitalis3/{test.py,results.txt,README.md}` served as the verbatim reference (`0/14` mismatches).
   - `V9-C` runs a standalone read-only BFS volume mirror over the 4 fast ops rather than mutating or linking `prism/src/` directly.
