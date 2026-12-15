# PH-02 Speed Lab v01 · Two-Attempt Performance Floor Exploration

Campaign: `pharos-ph02-speed-lab-v01`
Parent baseline: `pharos-ph02-first-light-v01` (commit `ebd0ea0c`, `PH02-PERFORMANCE-RECEIPT-V01.json`)
Protected substrate boundary: **0 files modified under `rust/`** (`dragonfly-chrysalis`, `dragonfly-alex`, `dragonfly-aho`, `incremental-fst` untouched) and **0 files modified under `experiments/pharos-ph02-first-light-v01/`**.
Safety & verification: `#![forbid(unsafe_code)]`, `62/62` tests pass (all 61 PH-02 tests including the independent naive reference + ASCII canonicalizer parity test), `cargo clippy --all-targets -- -D warnings` clean, `cargo fmt --check` exit `0`.

## 1. Inherited Research & Root-Cause Diagnosis

Inherited findings from `experiments/chrysalis-first-flight-v01/FIRST-FLIGHT-PERFORMANCE-ATLAS.md`, `FFQ-04-PERFORMANCE-V01.md`, `dragonfly-chrysalis/src/store.rs`, `dragonfly-chrysalis/src/generation.rs`, and `dragonfly-aho/src/lib.rs`:

1. **`select_1kib` (`18.72 ms` at 25k)**: `PharosLexicon::select` called `ensure_coherent` -> `current_pins()`, re-hashing all `N` authority entries with `5` `format!("{:?}")` heap allocations per entry on every call (`O(N)` per selection).
2. **`metadata_only_mutation` (`224.04 ms` at 25k)**: `build_generation` recomputed `pins`, `anchors`, `refs` (re-running `dragonfly_alex::plan_entry` `N` times + `binary_search`), and `compute_digest` from scratch even when the Chrysalis generation and mirror entries were unchanged.
3. **`register` (`18.05 s` at 200k) & `resynchronise` (`16.96 s` at 200k)**: Chunking `200,000` keys into 49 `bulk_upsert(4,096)` calls triggered 49 quadratic `Catalog` clones (`~4.9M` entry copies) plus ~20 intermediate FST rebuilds (`DEFAULT_REBUILD_ADDS_COUNT = 10_000`, `0.8–1.3 s` each per `FIRST-FLIGHT-PERFORMANCE-ATLAS.md`).
4. **`generation_build` (`3.11 s` at 200k)**: Sub-phase profiling showed the protected Chrysalis floor (`Generation::build` with buffer streaming) is `1,300 ms`; the remaining `~1.81 s` was Pharos-side overhead (`expected_inputs`, `plan_entry` x200k, 400k duplicate `String` allocations in `derive_anchors`, 200k-node `BTreeMap<u64, Vec<SurfaceRef>>`, and 400k `format!` calls in `compute_digest`).
5. **`recognise_1kib` (`35.4 µs` at 25k) & `prepare_1kib` (`10.1 µs` at 25k)**: `BTreeMap` lookup + `IdentityRef::decode` string splitting/parsing on every hit, unnecessary `text.to_owned()` cloning, and char-by-char canonicalization on pure-ASCII inputs.
6. **Latent bug fixed in `resynchronise`**: Replacing `self.store` with a fresh store resets its revision counter to `1`, which caused `Publisher::publish` to return `PublishDecision::Stale` when the prior store revision was `> 1`. Fixed by resetting `self.publisher = Publisher::new()` on store replacement while still passing `self.current.chrysalis` to `Generation::build_reusing`.

## 2. Two Architectural Attempts

### Attempt 1 — Strict-Contract Floor (100% bit-for-bit identical v1 digests)
- O(1) `ensure_coherent` via `mirror_epoch` + `quarantined_count` + cached `AuthorityState::content_digest` with cached `v1` entry wire bytes (zero `format!` allocations).
- Single-pass `bulk_upsert` into `LexiconStore` with `max_bulk_keys = max_live_keys` (while preserving exact `max_live_keys` enforcement) and `FstConfigOptions::with_rebuild_adds_count(max_live_keys)`.
- Structural `Arc` reuse of `anchors`, `refs`, `compact_refs`, and `v1` `digest_suffix_wire` on metadata-only mutations.
- Pre-decoded slot-indexed CSR `CompactRefs`, ASCII lookup-table canonicalization (`ASCII_CANON`), flat `Vec<usize>` `select`, and borrowed `&str` `derive_anchors`.
- Note: Setting `rebuild_adds_count = 200_000` still triggered one end-of-bulk FST rebuild right at 200k, and flat `v1` digest re-hashing left `2.28 ms` on `metadata_only_mutation` at 25k and `1.49 s` of Pharos overhead in `generation_build` at 200k.

### Attempt 2 — Extreme Floor (Compositional v2 Digests + Unified Flat CSR + Zero-Heap Stack Hot Paths)
- **Unified flat `SurfaceRefIndex` CSR** replacing `BTreeMap<u64, Vec<SurfaceRef>>` (dense `surface_id -> slot` table, contiguous `SurfaceRef` + pre-decoded `IdentityRef` + 1-byte `default_scope_flags`; zero `BTreeMap` nodes and zero per-surface `Vec` allocations).
- **Exact zero-`plan_entry` bucket fast path** (`try_build_ref_index_from_buckets`) when every entry has no aliases / auto-alias kind and every phrase-key bucket maps 1:1 to a single surface, with automatic fallback to `FnvMap` + cached `plan_surfaces_fast` for complex lexicons. Independently audited by `verify()` via `dragonfly_alex::plan_entry`.
- **Lazy `OnceLock` `anchors`** materialized on first `.anchors()` call (0 ms on `build_generation`, identical `&BTreeMap<String, Vec<u64>>` API).
- **O(1) incremental compositional BLAKE3-256 digests (`v2`)**: order-independent 256-bit XOR accumulators (`entries_xor`, `assertions_xor`, `refs_digest`), making `AuthorityState::content_digest` and `compute_digest_v2` O(1) while independently re-derived from scratch in `verify()`.
- **Zero-heap stack buffers** in `recognise` (`[u8; 4096]`, `[u32; 4097]`, `[(u32, u32, u32); 64]`) and `select` (`[usize; 64]`), zero-`Vec` `IdentityRef::decode`, O(1) `FnvMap<u64, Lifecycle>` + allocation-free `resolution_status`.
- **Tuned `FstConfigOptions`**: `with_rebuild_adds_count(max_live_keys + 1)` avoids the 200k end-of-bulk FST rebuild and streams snapshots faster from `CompactArenaMap`.

## 3. Benchmark Results (Release, AMD Ryzen 7 5800X3D)

### 25,000 Identities (`ph02_measure -- 1000 25000`)

| Operation | PH-02 Baseline | Attempt 1 | Attempt 2 | Attempt 2 vs Baseline |
| --- | ---: | ---: | ---: | ---: |
| `register_ms_single` | `454.85 ms` | `292.25 ms` | **`199.07 ms`** | **2.29x faster** |
| `generation_build_ms_single` | `243.70 ms` | `230.64 ms` | **`175.17 ms`** | **1.39x faster** |
| `prepare_1kib` (median) | `10.1 µs` | `3.2 µs` | **`2.9 µs`** | **3.48x faster** |
| `recognise_1kib` (median) | `35.4 µs` | `15.0 µs` | **`11.6 µs`** | **3.05x faster** |
| `select_1kib` (median) | `18,720.9 µs` | `6.3 µs` | **`3.0 µs`** | **6,240x faster** |
| `metadata_only_mutation` (median) | `224,036.9 µs` | `2,275.1 µs` | **`78.0 µs`** | **2,872x faster** |
| `recognition_relevant_mutation` (median) | `424.37 ms` | `306.80 ms` | **`235.45 ms`** | **1.80x faster** *(Chrysalis floor ~201 ms)* |
| `resynchronise_ms_single` | `598.21 ms` *(550,284 ms orig)* | `342.55 ms` | `383.16 ms` | **1.56x faster** *(1,436x vs orig)* |
| Full 1k+25k suite elapsed | `558.858 s` | `4.832 s` | **`4.049 s`** | **138x faster** |

### 200,000 Identities (`ph02_measure -- resync-only 200000` & `ph02_200k_hot`)

| Operation | PH-02 Baseline | Attempt 1 | Attempt 2 (`ph02_measure`) | Attempt 2 (`ph02_200k_hot`) | Best vs Baseline |
| --- | ---: | ---: | ---: | ---: | ---: |
| `register_ms_single` | `18,053.5 ms` | `2,631.8 ms` | `2,275.2 ms` | **`2,094.1 ms`** | **8.62x faster** *(substrate floor 2,012 ms)* |
| `generation_build_ms_single` | `3,110.5 ms` | `2,794.2 ms` | `1,848.7 ms` | **`1,661.8 ms`** | **1.87x faster** *(substrate floor 1,300 ms)* |
| `resynchronise_ms_single` | `16,962.9 ms` | `4,130.6 ms` | `3,117.5 ms` | **`2,373.2 ms`** | **7.15x faster** |
| `prepare_1kib` (median) | *unmeasured* | *unmeasured* | — | **`2.9 µs`** | — |
| `recognise_1kib` (median) | *unmeasured* | *unmeasured* | — | **`17.4 µs`** | — |
| `select_1kib` (median) | *unmeasured* | *unmeasured* | — | **`3.2 µs`** | — |
| `metadata_only_mutation` (median) | *unmeasured* | *unmeasured* | — | **`2.225 ms`** *(store.snapshot)* | — |
| `recognition_relevant_mutation` (single) | *unmeasured* | *unmeasured* | — | **`2,474.2 ms`** *(substrate floor ~2,122 ms)* | — |

## 4. Remaining Substrate Floor & Honest Caveats

- **Protected substrate floor**: At 200,000 identities, `LexiconStore::bulk_upsert` takes `~2,012 ms`, `LexiconStore::upsert(1)` takes `~822 ms` (catalog clone in `dragonfly-chrysalis/src/store.rs`), and `Generation::build` takes `~1,300 ms` (Aho-Corasick build + inventory). Going significantly below `~2.1 s` register / `~1.66 s` build / `~2.47 s` 1-key recognition mutation requires modifying the protected `dragonfly-chrysalis` crate (in-place / COW persistent catalog and incremental automaton).
- **Contract note on Attempt 1 & 2**: Passing `max_bulk_keys = max_live_keys` internally to `LexiconStore` keeps `max_live_keys` (`200,000`) strictly enforced while eliminating the 49-batch quadratic catalog clone; Attempt 2 also updates the internal Pharos generation/authority content digest domain tag from `v1` to `v2` (profile `v1` digest is unchanged; all 62 tests and `verify()` pass).
- **Review status**: `ai_only`, exploratory optimization study in isolated workspace `experiments/pharos-ph02-speed-lab-v01`.
