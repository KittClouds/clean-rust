# Dragonfly II (Thompson) & Dragonfly III (Levenshtein / OSA) Speed Lab v01

Campaign: `dragonfly-thompson-levenshtein-speed-lab-v01`
Isolated workspace: `experiments/dragonfly-thompson-levenshtein-speed-lab-v01/workspace`
Protected substrate boundary: **0 files modified under `rust/`** and **0 files modified under `experiments/dragonfly-nfa-v01/` or `experiments/dragonfly-lev-v01/`**.
Safety & verification: `#![forbid(unsafe_code)]`, **61/61 tests passing** (`28` Thompson + `22` Levenshtein/OSA + `11` Chrysalis adapter, including exhaustive oracles and all 15 fault-injection tests), `cargo clippy --all-targets -- -D warnings` clean, `cargo fmt --check` exit `0`, **0 steady-state heap allocations** on both organs.

---

## 1. Thompson · Structural Recognition (`dragonfly-nfa`)

Parent baseline: `experiments/dragonfly-nfa-v01/receipts/DN-PERF-SCREEN-A2-V01.log.txt`

| Metric (`dn-perf-screen`, `--release`) | Baseline | Attempt 1 | Attempt 2 | Attempt 2 vs Baseline |
| --- | ---: | ---: | ---: | ---: |
| **PF-3 W1 throughput** (200k tokens, 64 rules) | `32.282 ms` (`6.20M tok/s`) | `31.317 ms` (`6.39M tok/s`) | **`13.172 ms` (`15.18M tok/s`)** | **2.45x faster** |
| **PF-4 sustained (10 s W1)** | `5.47M tok/s` (`274` scans) | `6.33M tok/s` (`317` scans) | **`10.38M tok/s` (`519` scans)** | **1.90x faster** |
| **DIAG W2 common-anchor** (200k tokens, 64 rules) | `423.615 ms` (`472k tok/s`) | `290.182 ms` (`689k tok/s`) | **`166.940 ms` (`1.20M tok/s`)** | **2.54x faster** |
| **PF-2 compile** (256 rules, 14,848 insts) | `0.922 ms` | **`0.788 ms`** | `1.888 ms` *(static closure build)* | — |
| **PF-1 / PF-4 heap allocations** | `0` / `0` | `0` / `0` | **`0` / `0`** | **0 allocs** |
| **Matches (W1 / W2)** | `3,093` / `63,803` | `3,093` / `63,803` | **`3,093` / `63,803`** | **100% exact** |

### Architectural changes
- **Attempt 1**: Packed `Inst { op, x, y }` (single bounds check per fetch), O(1) dense token dispatch table (`DispatchTable::Dense`), compile-time first-step classification (`Direct` / `WrappedCap` seeding directly into `nxt` bypassing `cur`), and zero-capture `run_region_nocap` with O(1) `last_start` dedup.
- **Attempt 2**: Added **lookahead dead-consumer pruning** (`leaf_survives` tests `next_tok` before inserting into `nxt`, dropping ~90% of dead threads before memory writes/dedup), **precompiled static epsilon-closure tables** (`StaticClosure` for pure-`OP_SPLIT` closures), and an **inline 1-capture-slot `Thread1` engine** (`run_region_cap1`, 24-byte single-struct thread, zero separate `caps` Vec).

---

## 2. Levenshtein / OSA · Approximate Recognition (`dragonfly-lev` + `dragonfly-lev-chrysalis`)

Parent baseline: `experiments/dragonfly-lev-v01/receipts/DL-SCREEN-01.json`

| Metric (`dragonfly-lev-harness screen`, `--release`) | Baseline | Attempt 1 | Attempt 2 | Best vs Baseline |
| --- | ---: | ---: | ---: | ---: |
| **PF-A2 kernel throughput** | `18.09 M trans/s` | **`41.70 M trans/s`** | `39.50 M trans/s` | **2.31x faster** |
| **PF-B1 pruned/scan ratio** | `0.2245` | `0.0218` | **`0.0191`** | **11.75x tighter** |
| **W0 (25k keys, radius 1)** | `1,609.6 µs/q` | **`148.8 µs/q`** | `152.0 µs/q` | **10.82x faster** |
| **W1 (25k keys, radius 2, rare/no-match)** | `4,724.8 µs/q` | `1,721.6 µs/q` | **`1,679.9 µs/q`** | **2.81x faster** |
| **W2 (25k dense, 25k matches/pass)** | `1,701.4 µs/q` | `846.1 µs/q` | **`789.6 µs/q`** | **2.15x faster** |
| **W3 (dirty buffer, 26k keys)** | `2,296.8 µs/q` | `537.4 µs/q` | **`502.4 µs/q`** | **4.57x faster** |
| **W4 (200,000 keys, selective)** | `3,795.5 µs/q` | `335.1 µs/q` | **`302.8 µs/q`** | **12.53x faster** |
| **PF-A1 kernel / byte allocations** | `0` / `0` | **`0` / `0`** | **`0` / `0`** | **0 allocs** |
| **All 8 gates & oracle mismatches** | `8/8 PASS`, `0` | `8/8 PASS`, `0` | **`8/8 PASS`, `0`** | **100% exact** |

### Architectural changes
- **Attempt 1**: Exact frontier + OSA viability pruning (pruning dead `cur[j == n] == k` leaves and dead OSA `prev == k` ghost states), unrolled register DP specialized by `radius` (`0`, `1`, `2`), compact 16-byte `EditState` and 20-byte `ByteState` (`pending: [u8; 3]`, packed `meta`), `const ByteState::DEAD`, and `#[inline(always)]` hot paths.
- **Attempt 2**: 5-way monomorphic `(Policy, Radius)` DP (`step_r0`, `step_r1_lev`, `step_r1_osa`, `step_r2_lev`, `step_r2_osa`) with sentinel-padded `query: [u32; 36]` (zero bounds checks, zero `is_osa` branches), exact **OSA next-step transposition lookahead** (`c == query[j_next - 1]` in viability pruning), 5-way monomorphized `fst::Automaton` dispatch in `dragonfly-lev-chrysalis`, and direct ASCII `Matcher::distance` in `run_one`.

Review status: `ai_only`, proposed exploratory optimization evidence in isolated speed-lab workspace.
