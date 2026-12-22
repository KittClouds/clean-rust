# AEON-FORGE-a003 — Negative Results, Nulls & Honest Scientific Limits

- **Campaign / Run:** `ginger-kitsune-odin-lab-v01` / `aeon-forge-a003` (`proposed` / `HOLD`, AI-only self-audit)

## 1. Degenerate Zero-Variance Bootstrap CIs on Symmetric Fixed-Schedule Streams (Major Methodological Limit)

Although the 16 holdout seeds in `AF3-HOLDOUT-LOCK.json` are completely disjoint from `a002` `dev_seeds`, `blind_seeds`, and `20261220`, **five deterministic arms (`A3_dev`, `A7`, `HC0_DevGentleWake`, `HC1_HybridEcho_3P4R`, `HC2_InnerWeb_ScanOnly`) reproduced `a002`'s exact per-task `cost_v1` to `0.00` units** across all 16 streams, producing zero-width bootstrap CIs (e.g., `[+8,796.00, +8,796.00]`).

- **Root cause:** The 24-task schedule `blind_fn_at(0..23)` is fixed, `perm5` only permutes channel indices symmetrically, all 5 channels start at cost `0`, and 90-bit 3-lane trace deduplication eliminates almost all accidental collisions. Thus fresh random seeds test **zero-collision & permutation invariance** (verified cleanly: `3,877/3,877` `EXACT_CERTIFIED`), **NOT** out-of-distribution generalization to unseen Boolean function families or unseen regime orderings.
- **Residual variance:** `A4`, `A5`, `A7_scalar_ctrl`, `A8_7slot`, `A9`, and `A9_reset` shifted by `±0.02..±0.80` units/task across banks due to rare hash/bucket ordering jitter; only `A7_shuffled_ctrl` varied strongly (`-1,371.94/task` vs `a002`, `309/384` vs `151/192`).
- **Implication for `HC1` / `HC2`:** `HC1_HybridEcho_3P4R` and `HC2_InnerWeb_ScanOnly` remain **NOT** validated on an unseen task-template/schedule population. Any future claim of general out-of-sample superiority requires a new bank with **held-out task functions and randomized regime schedules**.

## 2. `HC0_DevGentleWake` Confirmed Failing (`-48` solves, `-207,378.00/stream` vs `A3_dev`)

- Keeping `M_D2` and `M_EQ` gently lowered without unused-specialist demotion degrades `abrupt_shift_boolean` and `sleeping_specialist_return` (`[48, 32, 48, 32, 64, 64]`, `288/384 = 75.0%`, `9,925,424`). Confirmed negative.

## 3. `HC2_InnerWeb_ScanOnly` Still Loses to `A3_dev` (`-57,486.00/stream`)

- Removing blind `slot % 6` trials cuts `A7`'s overhead dramatically (`+67,891.00/stream` vs `A7`; `+16` solves and `+16,636.56/stream` vs `A5`), yet `root_keyed` state-space multiplication still leaves `HC2` (`7,527,152`) behind simple static `A3_dev` (`6,607,376`) at equal `336/384` coverage.

## 4. `A7` vs `A7_shuffled_ctrl` Cost CI Still Crosses Zero

- `A7` dominates `A7_shuffled_ctrl` in solved count (`+27`: `336` vs `309`, `87.5%` vs `80.5%`), yet its paired cost-saving CI is `[-20,330.87, +30,001.68]` (`ci_excl0 = false`) because `A7` pays higher `root_keyed` search cost on solved tasks while `shuffled_ctrl` pays timeout penalties unevenly across streams.

## 5. `A9` Persistent Echoes Refuted Again (`-16` vs `A8_7slot`, `-32` vs `A9_reset`)

- Persistent 7-echo history (`304/384`, `8,918,391`) loses convincingly to both slot-matched unified `A8_7slot` (`320/384`, `7,971,361`, `+59,189.37/stream`) and reset-history `A9_reset` (`336/384`, `7,405,272`, `+94,569.93/stream`).

## 6. Mode P Timeouts on 3 of 7 Targets Within `B = 50,000`

- `or_ab` (`fn=4`), `nor_ab` (`fn=14`), and `lag3_xor` (`fn=2`) all exhausted the locked `B_MODE_P = 50,000` budget under strict pop-time exhaustion across **all four** bands (including `prim_only`, because popping past cost `8` traverses >`50,000` candidates). `B_MODE_P` was **not** raised post-hoc. Thus Mode P empirically confirms `M_D2`, `M_L1X`, and `M_EQ` (plus `M_L1X` on `diff_a`), while `M_D3`, `M_OR`, and `M_NAND` remain **unverified by strict pop-time search at `B = 50,000`**.

## 7. Scope of `af3_certify_exact`

- Exact finite-window certification holds over all $2^{160}$ 5-channel 32-bit causal streams on bits `2..31` (`VALID_MASK = 0xFFFF_FFFC`) for circuits with `k <= 12` distinct `(channel, lag)` variables and `max_lag <= 10`. It does **not** verify bits `0..1` (masked out as causal warmup) or circuits exceeding `k > 12` / `max_lag > 10` (which explicitly fall back to `.Bounded_Trace_Only`).
