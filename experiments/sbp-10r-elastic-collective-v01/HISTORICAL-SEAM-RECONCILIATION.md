# HISTORICAL SEAM RECONCILIATION — FIREFLY XII TO XII-R (`Stage 0`)

Parent campaign `sbp-10-adaptive-collective-v01` (`Gate 6D = False`) is preserved immutable.

## `0A`: Stage D `offline_dp_oracle` Backpointer Reconstruction
- **Classification:** **`mode_only_surrogate`** (backward DP over 4 abstract modes `{M0,M1,M2,M3}` without retained logical state, authority generation, or migration buffer lifetimes).
| Regime | XII Reported Loss | Reconstructed DP Loss | Bellman Residual | Switches | Mig Bytes | M2 Fixed Loss | Surrogate Headroom/Step |
|---|---:|---:|---:|---:|---:|---:|---:|
| `stationary_sparse` | `3.3553` | `3.2334` | `2.1e-14` | `8.28` | `41319.5` | `6.9054` | `+0.00734` |
| `slow_crossover` | `11.0015` | `11.0384` | `1.8e-13` | `7.93` | `43774.9` | `19.4471` | `+0.01682` |
| `rapid_oscillation` | `15.2968` | `15.3202` | `1.1e-13` | `21.16` | `123584.3` | `18.7879` | `+0.00694` |
| `deceptive_telemetry` | `3.4666` | `3.5327` | `9.1e-14` | `8.20` | `46460.0` | `6.8850` | `+0.00670` |

## `0B`–`0E`: Summary of Closed Operational Seams
1. **XII `offline_dp_oracle` pre/post-switch indexing mismatch (`0A`):** XII `stage_d_ecology.py` lines 199-203 billed `_step_mode_cost(m, ev)` pre-switch while execution billed `_step_mode_cost(desired, ev)` post-switch; both literal pre-switch and corrected post-switch trajectories now verify exact Bellman residual `< 1e-11` across all 480 traces.
2. **XII `1,142` `unseen_global_stale` commits:** Account for `0.05710/step` (`77.4%` of `fixed_plus_inquiry`'s `0.07375` loss), proving reorganization alone cannot solve unseen external revocations in `F2`.
3. **XII `Gate 6F` comparator seam:** Checked `fixed_best_sched` (`0.01406`) instead of strongest `fixed_plus_inquiry` (`0.00461`); `SBP-10R` enforces `fixed_plus_inquiry` strictly.
4. **XII `F4` tight-cap seam (`1024 B`):** `M2_grouped_cow` (`1088 B`) was illegal at init/exec; `SBP-10R` checks budget cap across init, exec, migration, recovery, and rollback.
5. **Blocked-migration suppression fix:** Blocked migration keeps unaffected source service live (`valid_coverage` recovers cleanly vs `0.0000`) and enters bounded backoff.
6. **ABI, determinism & isolation:** Forbidden fields blocked=`True` (`14` fields), SHA-256 deterministic seed=`True`, order isolation diff=`0.0`.
