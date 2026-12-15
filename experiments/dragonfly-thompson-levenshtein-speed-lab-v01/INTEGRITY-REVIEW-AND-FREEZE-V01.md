# Narrow Integrity Review & Candidate Freeze v01

**Campaign:** `dragonfly-thompson-levenshtein-speed-lab-v01`  
**Review Date:** 2026-12-07  
**Disposition:** `CANDIDATE_FROZEN` (exploratory speed-lab freeze; `ai_only`, `proposed` — production `rust/` remains untouched and requires separate authorized promotion/integration).

---

## 1. Boundary & Provenance Check

- **Protected substrate untouched:** `git diff --stat -- rust/` is empty; `rust/dragonfly/crates/{dragonfly-nfa,dragonfly-lev,dragonfly-lev-chrysalis}` and `experiments/{dragonfly-nfa-v01,dragonfly-lev-v01}` have zero modifications.
- **Minimal diff surface:** Only 7 files differ from `rust/dragonfly/crates/`:
  - `dragonfly-nfa`: `src/exec.rs`, `src/program.rs`
  - `dragonfly-lev`: `src/bytes.rs`, `src/matcher.rs`
  - `dragonfly-lev-chrysalis`: `src/automaton.rs`, `src/dictionary.rs`, plus `Cargo.toml` (path adjustment to `../../../../../rust/incremental-fst`).
- **Harness parity (byte-for-byte SHA-256 identical to baselines):**
  - `dn-perf-screen/src/main.rs` == `experiments/dragonfly-nfa-v01/harness/src/main.rs`
  - `dl-screen/src/main.rs` == `experiments/dragonfly-lev-v01/harness/src/main.rs`
- **Safety & zero-allocation contract:** `#![forbid(unsafe_code)]` enforced at workspace and crate levels; `0` steady-state heap allocations measured on both organs (`PF-1`, `PF-4`, `PF-A1`).

---

## 2. Narrow Semantic & Edge-Case Review

### A. Thompson · Structural Recognition (`dragonfly-nfa`, Attempt 2)
- **`DispatchTable` (`Dense` / `Sparse` / `Empty`) & `DispatchAction` (`Direct` / `WrappedCap` / `General`):**
  - `Direct` (`OP_MATCH -> next_pc`) and `WrappedCap` (`OP_CAP_OPEN(slot) -> OP_MATCH -> OP_CAP_CLOSE(slot) -> next_pc`) match `first_tokens` conservatively; sparse fallback and out-of-range dense lookups (`index.get(token as usize)`) safely return `&[]`.
  - `WrappedCap` in `run_region_cap1` (`stride == 3`, `max_slots == 1`) is restricted by `analyze()` so only capture slot `0` can exist when `stride == 3`; programs with `slots == 0` and `slots == 1` rules mixed still respect per-rule `entry.slots` in `emit`.
- **`StaticClosure` & `leaf_survives`:**
  - `build_static_closures` only admits pure `OP_SPLIT` closures leading to `OP_MATCH | OP_CLASS | OP_ANY | OP_ACCEPT` in exact LIFO DFS order, falling back dynamically whenever `OP_ASSERT`, `OP_CAP_OPEN`, `OP_CAP_CLOSE`, or `work > 256` is encountered.
  - `leaf_survives(inst, tok_at_pos)` preserves `OP_ACCEPT` when `tok_at_pos == None` (`region.end`), and `OP_CLASS` shift `inst.x` is bounded `< 64` by `Program::verify()`.
- **Lane deduplication & generation wrap-around:**
  - `insert_nocap` maintains `last_start` O(1) cache only when `stamp[slot] == gen` (which guarantees `last_start[slot]` is live for the current `gen`); `Lane::reset` and `Lane1::reset` skip `gen == 0` and clear `stamp` on wrap-around.
- **Note on `ctx.work` and `PF-2`:**
  - Dead leaves pruned before insertion do not charge `ctx.work += 1` on the following step or occupy `cur.threads`, so `max_work` and `max_active` remain safe upper bounds (`Status::Incomplete` limit tests continue to pass).
  - `PF-2 compile` rose from `0.922 ms` to `1.888 ms` (static closure construction), still >50x below the frozen `100 ms` DN-00 ceiling.

### B. Levenshtein / OSA · Approximate Recognition (`dragonfly-lev` + `dragonfly-lev-chrysalis`, Attempt 2)
- **5-way monomorphic DP & sentinel-padded query `[u32; 36]`:**
  - `QUERY_PAD_LEFT = 2`, `NO_LAST = u32::MAX` (disjoint from valid Unicode scalar `u32` values `0..=0x10FFFF`), preventing false transposition matches at `j == 1` (`q[1] == NO_LAST`).
  - For maximum `MAX_QUERY_SCALARS = 32`, highest indexed query cell across `step_r0..step_r2_osa` is `q[33] < 36`, with lowest index `q[1]` (`i_new >= 2` / `i_new >= 3` guards).
- **Exact frontier + OSA next-step transposition lookahead:**
  - Viability prunes dead `cur[j == n] == k` frontier cells while keeping OSA transposition lookahead `cur[t] < k && c == q[2 + j_next - 1]` for `2 <= j_next <= n` and `i_new < n + k`.
  - Verified against the full-matrix oracle (`check_distance`, `check_viability`, `check_bytes`, `logical_model`, and all 40/200 query checks in `dl-screen`, with `0` mismatches).
- **`ByteState` (20B) & RFC 3629 UTF-8 adapter:**
  - ASCII fast path requires `state.meta == 0 && byte < 0x80` (safe even when `byte == 0x00` during multi-byte sequences), propagating `!state.edit.is_viable()` to `ByteState::DEAD` (`META_BROKEN = 0x80`).
  - Non-blocking observation: `dragonfly-lev/tests/oracle.rs` (`check_bytes`) calls `ByteMatcher::step`, whereas the `#[doc(hidden)]` `ByteMatcher::step_r0..step_r2_osa` wrappers are exercised on ASCII + multi-byte UTF-8 (`['a', 'b', '\u{e9}', '\u{20ac}']`) by `dragonfly-lev-chrysalis` `tests/logical_model.rs`.

---

## 3. Verification Re-Run Summary (2026-12-07)

| Check | Scope | Result |
|---|---|---|
| `cargo test --workspace` | All 3 crates + 2 harness targets | **61 / 61 passed** (`15` lev unit + `7` lev oracle + `8` chrysalis dict + `3` logical model + `27` nfa unit/oracle/fault-injection + `1` nfa doctest), `exit=0` |
| `cargo clippy --workspace --all-targets -- -D warnings` | All targets | **0 warnings**, `exit=0` |
| `cargo fmt -p dragonfly-nfa -p dragonfly-lev -p dragonfly-lev-chrysalis -- --check` | Candidate crates | **Clean**, `exit=0` |
| Examples execution (`cargo run --example`) | `standalone_consumer`, `pharos_consumer`, `standalone`, `chrysalis_search`, `pharos_candidates` | **5 / 5 exited 0** |
| Authoritative release screens (`dn-perf-screen`, `dl-screen`) | Matched baselines (`--release`) | **Thompson:** W1 `15.18M tok/s` (2.45x), W2 `1.20M tok/s` (2.54x), 0 allocs; **Lev/OSA:** PF-B1 `0.0191`, W0 `152.0 us/q`, W4 `302.8 us/q` (12.53x), 8/8 gates PASS, 0 allocs, 0 mismatches |

---

## 4. Frozen Candidate File Inventory (SHA-256)

Immutable source snapshots are preserved under `receipts/thompson-attempt2-src/` and `receipts/lev-attempt2-src/`, and checksums for every file in `workspace/crates/{dragonfly-nfa,dragonfly-lev,dragonfly-lev-chrysalis}` are recorded in `CANDIDATE-FREEZE-V01.json`:

- `workspace/crates/dragonfly-nfa/src/exec.rs`: `0b50ee45a897bb8a889e5f6ff52f3c2de6f27fd5b77d0cd0c287cf4d5a88dfbe`
- `workspace/crates/dragonfly-nfa/src/program.rs`: `e2bc89e0dd3d65bb1c682d67e10e9f970697c780c74f13aa714eb53330391dae`
- `workspace/crates/dragonfly-lev/src/bytes.rs`: `dba4ee592b8d9f17116df203ea117f9f70ea02e0dd1e4beb2826b64025f324f0`
- `workspace/crates/dragonfly-lev/src/matcher.rs`: `6e9d5ab1d25e3849a532a070b1d2187defabac7ef0084e3e78d157356cf4d13f`
- `workspace/crates/dragonfly-lev-chrysalis/src/automaton.rs`: `de5bbf111b3471c67264f509ac2af2d4c5662f376a9e7602bd36b644b33be069`
- `workspace/crates/dragonfly-lev-chrysalis/src/dictionary.rs`: `833025eec8aadf232abcc4d61201e168713aac2e9610dd5db17d273f32151d2c`
