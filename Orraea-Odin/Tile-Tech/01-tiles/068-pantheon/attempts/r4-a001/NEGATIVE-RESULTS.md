# PANTHEON-R4-a001 · Negative Results & Honest Boundaries

1. **Red-Marker Negative Control — Aimed 82-Bit Closest-Pair Forgery (`R4-G3`):**
   Re-encoding `7045` (`d_H(6043, 7045) = 82`) through `r4_pack_pal_bch` produces a completely valid packet accepted as **`OK_CLEAN`** by both `ISO_C` and `ISO_D`. This compound provides **error custody and origin-set membership**, NOT keyed cryptographic authentication (MAC).

2. **`42`-Bit Directed Corruption Miscorrection Boundary (`R4-G3`):**
   Along the geodesic `6043 → 7045`, flipping `42` bits places the corrupted word at distance `40` from `7045` (within `FEISTEL_T16_RADIUS = 40`). **`ISO_C_3TIER_DROP` safely drops it (`DROPPED_TAMPER_CAUGHT`)**, while **`ISO_D_3TIER_HEAL` miscorrects it to `7045` (`dist = 40`)**.

3. **`wt6_6blk_36flips` Caught by Block-5 `pad50` Check in `PALADIN_LST` (`R4-G1`):**
   Because block 5 holds only `1` payload bit and `50` zero-padding check bits, a simultaneous weight-6 BCH64 burst across all `6` blocks triggers `R4_FLAG_PAD50_CORRUPT` inside `PALADIN_LST` (`pld_silent = 0`). On payload blocks `0..4` (`wt4_miscorrect` and `wt6_silent_bypass`), `PALADIN_LST` suffers **`200/200` silent wrong deliveries**.

4. **`PALADIN_LST` Stream Whole-Melts (`4` vs `>= 30` charter guess) (`R4-G2`):**
   With selective plasticity (`lst-a003` `.SELECTIVE`) and random 16-bit addresses, `12%` wt-6 bypasses spread across 16 addresses triggered **`4` whole melts** (`50` local melts) rather than `>= 30` whole melts because `lst-a003`'s per-address LLR absorber absorbed scattered single-address errors before hitting `LST_BROAD`. By contrast, `LST_ONLY` suffered **`103` whole melts** (`o15 = 97.4%`), and both `ISO_C` and `ISO_D` achieved **`0` whole melts** and **`100.0%` `other-15`**.

5. **Host & Review Caveats:**
   Microbenchmark p50/p95 latencies (`429 ns` fast path vs `18.2 µs` heal) were measured on a shared desktop host and are reported for orientation only. This run is `proposed` / `HOLD` / `ai_only_self_audit`.
