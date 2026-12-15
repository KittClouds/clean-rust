# HEAD-SPECIFIC-EXECUTION-ABI · DV-RV-01 Integrated Kernel & Frontend Architecture

- **Campaign:** `discovery-virus-dv-rv-01-deterministic-rendezvous-v01`
- **Qualification:** `HOLD`
- **Core Modules:**
  - `src/kernel/mod.rs`
  - `src/recognition/mod.rs`
  - `src/diagnostics/mod.rs`
- **Contracts:**
  - `contracts/OPERATIONAL-EXECUTION-CONTRACT.md`
  - `contracts/SCIENTIFIC-DIAGNOSTIC-CONTRACT.md`

## 1. Composed 3-Namespace Head-Specific ABI

Preserves DV VII's frozen `DV7CAP01` 35,123-feature representation (`Base 15,343 + RF3 10,465 + RF1 9,315`) loaded from `HeadSpecificUniverse` / `ComposedCapsule`:

| Namespace | Key Domain | Feature Count | Active Weight Allocation | Execution Gate |
|---|---|---|---|---|
| `Base` (`U_base`) | `C0..C4` packed `u64` keys | `15,343` | `w_e[0..15343]`, `W_t[0..15343]`, `w_u[0..15343]` | Pass 1 (`w_e`) + Pass 2 (`W_t`, `w_u` on survivors) |
| `RF3` (`L_RF3`) | `fnv1a` `0xA301..0xA305` (`df >= 6`) | `10,465` | `w_e[15343..25808]` (`0` in `W_t`/`w_u`) | Pass 1 (`w_e`) only |
| `RF1` (`L_RF1`) | `fnv1a` `0xA101..0xA105` (`df >= 6`) | `9,315` | `W_t[15343..24658]` (`0` in `w_e`) | Pass 2 (`q >= tau_exist` survivors only) |

## 2. Exact Lookup Backends (`src/kernel/mod.rs`)

1. **`OpenAddrTable` (`EK-K2`):**
   - SplitMix64 `mix64` hash mixer, co-located `OpenAddrSlot { key: u64, fid: u32 }` (16 bytes), `EMPTY_FID = u32::MAX` sentinel, strict load factor `<= 40%`.
   - `PerNamespaceTables`: separate `OpenAddrTable` instances for `Base`, `RF3`, and `RF1`.
   - `UnifiedOpenAddrTable`: optional single-table `UnifiedSlot { key: u64, base_id: u32, rf3_id: u32, rf1_id: u32 }` (24 bytes) at load `<= 40%` across all unique keys in `Base + RF3 + RF1`.
2. **`DenseHybridTable` (`EK-K3`):**
   - Exact bijective dense arrays for `C0Shape` (`c0_k0..c0_k5`) and the 10 unary `Base` vocab-ID lanes (`C0Surface 0/1`, `C1Window 0..5`, `C3Sentence 1`, `C4Section 0`, plus `OOV_SENTINEL`, `BOS_SENTINEL`, `EOS_SENTINEL`), paired with `OpenAddrTable` (`load <= 40%`) for sparse/pair `Base` keys (`C0Surface 2`, `C1Window 6/7`, `C2Frame`, `C3Sentence 0`), `RF3`, and `RF1`.
3. **`Rf3ShapeTables`:**
   - Precomputed L1-resident tables for `0xA301` (`[6][6]`), `0xA302` (`[6][6]`), and `0xA303` (`[1296]`) over the 6 observed `RF3` token shape codes `{0, 1, 2, 3, 4, 9}`.

## 3. Shared Document Unary Cache, Zero-Alloc `RF3`/`RF1`, and Selective Scheduling

- **`SharedDocBaseUnaryCache` (`FR3`):** Pre-resolves the 10 Base unary FIDs, `idf_weights`, `rf3_shape`, and incremental FNV-1a prefix states (`0xA304`, `0xA305`) once per document token while reusing vector capacities across scans.
- **Zero-Alloc `RF3` (`emit_rf3_zero_alloc`):** Eliminates per-candidate heap `String` (`to_ascii_lowercase`) and `Vec<u8>` allocations present in `head_abi::emit_rf3_inline`.
- **Stack `RF1` (`emit_rf1_stack`):** Lowercases candidate spans on a stack `[u8; 256]` buffer (with exact `to_ascii_lowercase` fallback for spans `> 256` bytes), eliminating heap allocations on standard entity spans.
- **`OperationalExact` Selective Execution (`execute_operational_prepared`):**
  - Pass 1 streams `Base + RF3` directly into `z_e` without writing `scratch_base` on the ~90%+ rejected candidates (`q < tau_exist`).
  - Pass 2 evaluates `W_t` (`Base + RF1`), `U4` (`use_u4`), `BC1` boundary suppression, and deferral (`use_deferral = true`, or `false` for `OA10` diagnostic comparator) strictly on admitted survivors.

## 4. Exact Frontend Optimization (`src/recognition/mod.rs`)

`ExactFrontendWorkspace` preserves 100% bit-identical tokens, `P6` candidate intervals, and `pattern_id`s while eliminating four frontend bottlenecks present in `head_abi::ComposedCapsule::execute_flat_deferred`:
1. Removes the duplicate `normalize::canonicalize` + `tokenize_canonical_with_policy` pass that `RidgeSystem::propose_p6_raw` executed via `extract_native_candidates`.
2. Reuses `canon`, `offsets`, `sents`, `toks`, `p0_slot`, `p0_lex`, `seeds_for_repair`, `union_items`, `spans`, and `DocContextScratch` across document scans.
3. Replaces linear `tokens.iter().position(...)` on `TrainLexicon` hits with `O(log N)` `partition_point` (`token_span_for_bytes_bsearch`).
4. Replaces `BTreeMap<(u32, u32), AnnotatedCandidate>` in `union_proposals` with a reusable `Vec<UnionRawItem>` sorted by `(start_byte, end_byte, seq)` and linearly folded with inline `apply_p0_preserving_cutoff`, and skips unused `LocalCandidateIndex::build(&spans)` in operational mode.

## 5. Observed Parity & State Accounting (`DV7-FROZEN-GENERATION.dv7cap` + `shortrun.md`)

Single-run unit-test audit (`cargo test --release --lib frozen_dv7_abi_accounting_and_latency_audit_when_present -- --nocapture`) on `C:\code land\clean-rust\docs\shortrun.md` (`159,398` bytes, `13,872` `P6_UNION_B02` candidates, `1,210` final retained outputs, fingerprint `16965310977102767412`, `0.0` bit/decision diff across all arms):

| Backend / Path | Lookup Table Bytes | Observed Single-Run Latency (ms) | Notes |
|---|---|---|---|
| `ComposedCapsule::execute_hashmap_undeferred_ref` | — | `151.414` | Un-deferred `HashMap` reference |
| `ComposedCapsule::execute_flat_deferred` | — | `86.524` | Parent `OpenHashU64ToU32` + `scratch_base` + redundant frontend |
| `ExactRecognitionEngine` (`PerNamespaceOpenAddr`) | `2,113,568` | `48.979` | `EK-K2` separate tables (`<= 40%` load) + `FR3` + `ExactFrontendWorkspace` |
| `ExactRecognitionEngine` (`UnifiedOpenAddr`) | `3,162,144` | `63.460` | `EK-K2` single `UnifiedSlot` table (`<= 40%` load) |
| `ExactRecognitionEngine` (`DenseHybrid`) | `1,633,932` | `41.371` | `EK-K3` dense `C0Shape` + unary Base + sparse `OpenAddrTable` (`active_scratch_bytes = 4,689,955`) |

*Note: Single-run unit-test timing above is an inline sanity observation, not a formal `3x5x30` quiet-host child-process benchmark.*
