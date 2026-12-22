# Project PRAXIS `a001` — Honest Negative Results & Boundaries

- **Campaign / Run:** `ginger-kitsune-odin-lab-v01` / `praxis-a001`
- **Authority / Qualification:** `proposed` / `HOLD`
- **Scientific Discipline:** Aggregate lifetime wins never mask per-season losses, catch-and-fix bugs during bring-up, or custody limits.

## 1. Per-Season Loss — `The_Artisan` Beats `PRAXIS_Full` Inside `ShiftingQuarry` (`PR-Bet-08`: `BOUNDED_MIXED`)

- Across all 3 shuffled permutations (`600` total `ShiftingQuarry` episodes, mutating every 3 episodes):
  - `The_Artisan`: **`10800`** (`3,600` per permutation)
  - `PRAXIS_Full`: **`10992`** (`3,664` per permutation, **`+192`** overhead total, `+64` per permutation)
  - `Volatility_Tombstone` blocked `189` thrashing recompile attempts per permutation (`567` across all 3), preventing Minton-style runaway (`The_Hoarder`: `74230`).
  - **Root cause:** `PRAXIS_Full` starts with `compile_thresh = 2` on `Quarry` and genuinely spends 4 brief volatility-detection compile/invalidation cycles before doubling cooldowns (`16 -> 32 -> 64 -> 128`). Therefore `PR-Bet-08` is scored honestly as **`BOUNDED_MIXED`** rather than `SUPPORTED`.

## 2. `EmptyWinter` Marginal Overhead vs. `The_Artisan`

- `PRAXIS_Full`: **`9704`** (`3,232`–`3,240` per permutation) vs. `The_Artisan`: **`9600`** (`3,200` per permutation, `+1.08%`).
- **Real bug caught during `PR1-G7` bring-up:** Initial `wakefulness_observe` reset `compile_backoff_exp = 0` whenever `miss_ema_q8 >= 240`, causing steady-state 100% unique `EmptyWinter` misses to repeatedly reset backoff (`+800` extra cost). Fixed at the root by requiring a regime shift out of a warm hit phase (`prev_hit >= 32 && miss_ema_q8 >= prev_miss + 24`) or `reuse_hit_window >= 2`.

## 3. Non-Claimed Boundaries & Modeling Scope

- The 5-season crucible is a deterministic matched-budget simulation exercising the real compiled `Belnap_Guard_256`, `active_bloom_64`, `Ring16`, `Volatility_Tombstone`, `verify_2hop_idem_absorption`, and `Policy_Unit` ecology state machines — **not** an open-world robotics or external LLM benchmark.
- All six bright Ocelli shutters remain closed (`0` optical pixels, `0` embeddings, `0` latent spaces).
- `mnemosyne-bc01` `a007` Cold-H serialization wraps raw integer bytes using lossless 4-bytes-per-`u64` framing inside `A006_V2_KIND_CURVATURE` (zero floats, high 32 bits always `0`) to avoid IEEE-754 `0x7FF` exponent rejection without modifying frozen `mnemosyne-bc01`.
- `mnemosyne-bc01` `a007` artifacts check: `42/42` verified (`missing=0`).
