# GMN-A001 · Negative Results, Physical Discoveries & Honest Boundaries

1. **`HYBRID` (`TERO`) Stealth Self-Refresh Discovery (caught by `gmn_test.odin` during build!):**
   - On a `.HYBRID` pool (`theta_q = 2` for `K >= 24`), a `STEALTH_FLAT` wave (`u <= 252 < theta_write = 256`) wrote **`0` scars into cold `K = 2` cladding**, *but* wrote **`55` positive self-refresh units** on the already-carved `K = 104 → 112` core because `(104 * |du|) >> 9 >= 2`.
   - Strict zero-write stealth (`d_meas == 0` everywhere, core + cladding) therefore requires either `.PHYSIS` chemistry (`theta_write = 256`) or setting `theta_q > (112 * 252) >> 9 = 55`. Documented as a real physical boundary and enforced in `B1` (`PHYSIS`, `scars = 0`).
2. **Standby Backup Lane Passive Decay (`697 → 357` before CAP heal):**
   - In `B1`, during `pkt1` + `pkt2`'s primary probe, passive relaxation (`relax_mask = 15`) gently lowered the idle standby backup lane's `K` (`104 → ~72`), so failover delivered `357` instead of `697`. Embedded CAP `C=G+E` rehydration then restored all `12` edges (`1` severed + `11` passively relaxed) back to `104`, returning primary throughput to `697`.
   - Implication for long-running GMN deployments: standby backup lanes in living pools need periodic CAP refresh or `HYBRID` self-maintenance before passive relaxation decays them below the quadratic floor.
3. **Single-Mesh Shared CAP Workspace & Static Pool Capacity (`GMN_MAX_POOLS = 8`, `2D <= 16×16`, `3D = 4×4×4`):**
   - `GMN-A001` keeps all pools and CAP state strictly static / zero-heap (`Gmn_Mesh` holds 1 shared `Ex_Canonical_State`). Multi-pool simultaneous independent CAP crystals (per-pool CAP bank) and larger `32×32` 2D / `8×8×8` 3D pools are cleanly scoped for `gmn-a002`.
4. **2D → 3D Promotion Flushes Active Wave:**
   - `gmn_pool_promote_2d_to_3d` explicitly flushes in-flight wave energy into `e_flushed` (maintaining `lerr = 0`) before re-dimensioning `kh/kv/kz`; live mid-flight zero-flush 2D→3D remapping is left for `gmn-a002`.
