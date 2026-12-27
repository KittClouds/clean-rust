# `PHANTOMWING-A002` (V3) · Negative Results & Diagnosed Hillclimb Targets

All 5 failed oracle gates (`14/19` PASS) are preserved unmodified as exact diagnostic targets for **`phantomwing-a003`**:

1. **Soft 1-Pin Guard Preempted Exact 2-Pin Guard (`c2a_sealed_maj3_cracked: FAIL`, `213/512`):**
   - `sealed_maj3_gated = maj3(a,b,c) & (d^e)` has low output weight (~6 ones on 24 obs bits), so Step 1's noisy `best0 <= 1` soft 1-pin guard fired spuriously and returned early before Step 2's exact 0-exception 2-pin guard `(d^e)` ever ran.
2. **Spurious 4-Bit Nested Guard Overfit (`c2a_legacy_zero_regression: FAIL`, `mixed 457 vs 500`, `sealed_neg_parity 438 vs 445`, `unseen_xor_or_and 345 vs 422`):**
   - Step 1 allowed nested 2nd guards on tiny scopes (`popcnt(sc2) >= 4`) where depth-2 `sub3` easily overfits 4 observed bits with `ce == 0`, preempting `sub4` on clean `mixed` / `unseen_xor_or_and` worlds.
3. **Random-Law Gate Bill Above 3,000 (`c1_random_bill_slashed: FAIL`, `w6_random = 3,425` gates):**
   - `v3_ghost_noise` caught `161/256` (`62.9%`) of `w6_random`, leaving `95/256` to pay full Top-2 Shannon beams (`~7,000` gates each). Also `6/256` `w6_mux_comp` instances triggered false ghost flags.
4. **Window-Equals-Period Phase Cancellation (`c6_phase_flip_cracked: FAIL`, `win_phase = 4,557/8,192 = 55.6%`):**
   - Setting `PW3_WIN_LEN = 16` equal to the 16-tick flip period caused the sliding window to contain mixed old/new phase for half of every epoch, canceling the Walsh peak right after every flip. Fix: decouple phase-invariant mask tracking (`|W(j)|`) from fast 1-tick sign-flip polarity tracking.
5. **3rd-Order Selector Invisibility on Wide-32 `MUX(w0,w1,w2)^w3` (`c6_wide32_retina_bent_and_mux: FAIL`, `wide_support_ok = 68/128`, `wide_mux = 3,194/4,096 = 78.0%`):**
   - Because `^ w3` is independent uniform parity, the MUX selector `w0` has **identically zero `M1` AND identically zero `M2`** — it appears only at 3rd order (`w0 & w1 & w3`, `w0 & w2 & w3`). Fix: 2-stage residual retina (peel strongest `M2` anchor wire `w3` or condition on `x[w3]=0/1`, exposing `w0` directly at `M2`!).
6. **C3 Fixed-4-Bit Audit Abstention Penalty:**
   - Under `noisy_10`, requiring `margin >= 4` inside a fixed 4-bit random audit mask caused `415/512` abstentions (`v3_hits = 2,750` vs `a001 3,612`), though FP dropped `13 → 3`. Active disagreement sampling over the full unobserved mask removes this trade-off.
