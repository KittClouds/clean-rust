# NEGATIVE-DATA-LEDGER · `fpi-00-frozen-plastic-interface-v04`

Preserves all failed, paused, suppressed-comparison, and negative findings across `v02`, `v03`, and `v04`.

1. **`v02` & `v03` Preserved Baseline Failures:** `v02` `RoleSwap = 0.5000`; `v03` `bin_role_swap = 0.4833`, `correspondence_3cls = 0.5889`, `swap_recall = 0.0333`, `relation_role = 0.8681`.
2. **In-Flight Phase-B Resource Boundary Pause (Before `R02` Sequential Unload Fix):**
   - Initial confirmation attempt for `R4_dual_s20261203` tripped `ResourceGuard` (`RESOURCE-BOUNDARY-PAUSE-RESCUE.json`, deleted cleanly on verified resume) at `1,164.711 s` with **`tree_inc_rss_mib = 2,087.66 MiB > 2,048.0 MiB`** (`tree_rss = 2,573.62 MiB`, `baseline_rss = 485.96 MiB` because the supervisor imported `torch` and the confirmation worker held both `TRAIN` and `CONFIRM` shards simultaneously).
   - Resolved strictly via `R02` sequential shard lifecycle (unloading `DEV_B_TRAIN` shards before loading `DEV_B_CONFIRM`), completing single-shot `DEV_B_CONFIRM` at **`tree_inc_rss = 1,697.4 MiB <= 2,048.0 MiB`**.
3. **Unconstrained Ordered Router Unsafe Commits (`R3_OrderedRouter_RISC` on `DEV_B_TUNE`):**
   - `R3_dual_s20261203` (`corr3 = 0.7833`, `bin = 0.7167`) and `s20261202` (`corr3 = 0.7111`, `bin = 0.6000`) failed `DEV_B_TUNE` qualification because their unconstrained routers committed `12` and `16` `wrong_query_address_commits` (`SWAP -> MATCH` inversions).
4. **Weak-Only Span Supervision Shortcut (`R3_dual_weak_s20261202`):**
   - Scored `0.7111` `corr3` on `DEV_B_TUNE` via non-operand cue tokens while scoring **`0.0000` exact observed address** and **`0.0000` complete record correctness**; substituting gold `D1`/`D2` spans collapsed to `0.3333` (`0.0` `MATCH`/`SWAP` recall).
5. **Destroyed Controls (`CorrespondenceDestroyed` & `LexicalBoW`):**
   - Permuting `eq_grid` collapsed `R3` to `0.3417` (`CI [0.314, 0.372]`, `bin = 0.5000`); raw token BoW scored `0.3333` (`strict = 0.1611`, `51.67%` tie rate).
6. **`DEV_B_CONFIRM` Bounded Negative Outcome (`BOUNDED_NEGATIVE_CONFIRMATION_HOLD`):**
   - Selected `R4_dual_s20261203` failed `swap_recall >= 0.60` (**`0.5000`**), `zero_wrong_qry_writes` (**`13`**), and `stream_slice_exact_obs_addr` (**`0.3846`**) on `DEV_B_CONFIRM`, failing cleanly on unseen prepositional observation templates (`BC_C6 = 0.00` swap recall / `0.10` `loc_obs`; `BC_C8 = 0.00` swap recall / `0.15` `loc_obs`; `BC_C4` multiword `0.00` swap recall).
