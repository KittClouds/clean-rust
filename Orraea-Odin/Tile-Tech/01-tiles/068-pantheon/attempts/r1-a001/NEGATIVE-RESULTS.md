# `PANTHEON-R1-a001` — Negative Results, Refusals & Honest Boundaries

1. **Residual Blind Spot (`R1-G4`): Bit-Balanced Cayley Swap Beyond the 7-Hop Echo Horizon.**
   - World: 32-port graph joining a 16-port Line (origin `0` at distance `>= 8`) to a 16-port $\mathbb{Z}_2^4$ Cayley block (`16..31`) flipping `{1,6} → {2,5}`.
   - Outcome: `ISO_D_PARALLEL` returned `OK_CLEAN` (`t_diff = 16`, `iso_d_repaired = false`, `6 vec + 1 sc`).
   - Mitigation check: **1 extra deterministic random sign-plane probe `D(s)`** detected it cleanly (`rand_sign_detected = true`, `max_abs = 2`, `1` vec).
2. **`ISO_A_SEQ` (Naive Sequential) Killed:** Running `walshveil.graph_color(.DSATUR)` + `audit_shared_labels` directly on `A_live` missed `leaf_moved_to_a_twin` (`12` vec), `cut_beyond_seven_steps` (`12` vec), and `cut_at_seven_steps` (`12` vec).
3. **`ECHO_ONLY` Missed `3/4` Blind Spots & `50/50` `line32_far` Cuts:** Also stopped early on the 32-edge $\mathbb{Z}_2^4$ Cayley swap (`echo_ok = false`, `6` sc) even though it caught `t_diff = 3`.
4. **`ISO_B_REG` / `ISO_C_FEEDBACK` 100% Blind to Bit-Balanced Cayley Swap:** `located = 0`, `ambig = 0`, `max|base| = 0` (`5` vec).
5. **Dense-Swap Economic Penalty (`Rook → Shrikhande`, `N=16`):** `ISO_C` spent `5 vec + 16 sc` (`21` calls) and `ISO_D` spent `5 vec + 17 sc` (`22` calls) vs `17` for a blind full remap. Differential `PARALLAX` wins on sparse/distant edits, not wholesale graph replacements.
6. **Hardware-Billing Honesty:** `1` vector call excites all `N` ports simultaneously and returns an `N`-vector, whereas `1` scalar probe illuminates `1` port (or origin moments). Counts are always reported separately (`vec` vs `sc`).
7. **Timing Caveat:** `p50`/`p95` latencies (`6.70–16.50 µs` on `Tree 30`) were measured on a normal shared dev host (not an isolated quiet-host bench).
