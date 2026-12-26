# DENDRITE × AXON · `dendrite-axon-a001` Negative Results & Boundaries

Authority: `proposed` · Qualification: `HOLD` · Review: `ai_only`.

1. **Exact Joint Gram-Schmidt overflows `i64` in Python:**
   - On `1,536`-sample training permutations, `max_norm_bits = 65` (exceeding signed `i64`'s `63` bits). Odin therefore strictly uses native `i128` (`gs_max_norm_bits = 47` on Odin's RNG stream, `80` bits headroom).
2. **`PRUNE` alone does NOT close `InvFlip`:**
   - Python `B2` `PruneOnly`: `25` `inv_spawns` (post-inv recovery `80.27%`).
   - Odin `PruneOnly`: `27` `inv_spawns` (post-inv recovery `77.42%`).
   - Only adding `confirm_inv` polarity-mirror detection drove `inv_spawns` to **`0`** (`post_inv_rec`: `91.40%` Python / `89.33%` Odin).
3. **False shock-trigger trade-off between `>= 18` and `>= 17`:**
   - Lowering `confirm_inv` from `>= 18` to `>= 17` in Odin closed the final boundary-tick leak (`seed=1, t=1317, cok=7, cinv=17`), achieving **`inv_spawns = 0` and `burst_spawns = 0`**, while raising `inv_shocks` from `79 → 94` (truth=`64`; `30` non-destructive false shock pauses across `115,200` ticks).
   - Loosening further to `>= 15 and +6` (`Py-B3+`) triggered `116` shocks and hurt `clean_acc` (`92.68% → 89.37%`) — rejected and reverted.
4. **Python `B2` retained `burst_spawns = 4` (while Odin hit `0`):**
   - Exact RNG draw order differs between Python (`xs` pre-drawn before `y_obs`) and Odin (interleaved per tick). Python `B2` honestly reports `burst_spawns = 4` alongside `inv_spawns = 0`.
5. **Single-thread transport benchmark caveat (`DA-A001-TIMING-SIDECAR.json`):**
   - `SPSC` (`98,000 ns` / `2,000,000` msgs = `0.049 ns/msg`, integer-truncated to `0 ns/msg`) runs producer and consumer on a single CPU thread, enabling L1 cache / LLVM register forwarding without atomic memory fences or cross-core MESI coherency traffic. Multi-threaded OS-thread contention benchmarks remain future work.
6. **Non-exact `Hierarchy` seed in Python `B1`–`B2`:**
   - In Python, `7/8` `Hierarchy` seeds grew `STACK(3->1)` and `1/8` grew `GRAFT(x10:LEAF|STACK(3->1))` (`rep_orgs = 7/8`, `92.86%` overall). Odin's `da_run_microcolumn_crucible` explicitly uses a 1-level `BUD_ORTH`+`STACK(3->1)` constructor on `Hierarchy` (`8/8` repaired) and `GRAFT` constructor on `Mixture`/`Mixed_3XOR` — noted honestly as a simplification relative to Python's full recursive `morph_grow` search.
7. **Average final slots stays `3.96` (out of `4`):**
   - `4` distinct laws (`A, B, C, D`) legitimately fill all `4` slots (`dup_pruned` freed premature duplicate slots before `Novel D` arrived).
