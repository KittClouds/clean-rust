# OPERATIONAL-EXECUTION-CONTRACT (`OperationalExact`)

- **Contract ID:** `dv-rv-01.operational-execution-contract/v1`
- **Campaign:** `discovery-virus-dv-rv-01-deterministic-rendezvous-v01`
- **Qualification:** `HOLD` (runtime readiness & parity contract; quality/publication qualification tracked separately)
- **Primary Modules:**
  - `src/recognition/mod.rs` (`ExactFrontendWorkspace`, `DocContextScratch`, `ExactRecognitionEngine`, `OperationalOutput`)
  - `src/kernel/mod.rs` (`OpenAddrTable`, `UnifiedOpenAddrTable`, `DenseHybridTable`, `SharedDocBaseUnaryCache`, `Rf3ShapeTables`, `execute_operational_prepared`)

## 1. Execution Invariants

1. **Single-Threaded CPU-Only Execution:** All operational execution runs deterministically on a single CPU thread with zero external runtime dependencies.
2. **Exact Composed 3-Namespace Preservation:** Preserves DV VII's 35,123-feature architecture (`Base 15,343 + RF3 10,465 + RF1 9,315`) with zero modification to calibration (`cal_scale`, `cal_shift`), thresholds (`tau_exist`, `tau_u`, `tau_defer`), or weights (`w_e`, `b_e`, `W_t`, `b_t`, `w_u`, `b_u`).
3. **100% Bit/Decision Exactness (`0.0` Diff):**
   - Frontend (`ExactFrontendWorkspace`) produces bit-identical `canon`, `offsets`, `TokenSpan` stream, sentence ranges (`SentencePolicy::UnicodeClosingQuotes`), and `P6_UNION_B02` candidate lattice `(start_byte, end_byte, tok_start, tok_end, sentence_id, origin, pattern_id)` against `normalize::canonicalize` + `tokenize_canonical_with_policy` + `propose_p6_raw` + `apply_p0_preserving_cutoff`.
   - Kernel (`execute_operational_prepared`) preserves exact left-to-right IEEE-754 `f64` summation order over `f32` weights and `f32` feature values (`0` ULP drift vs `ComposedCapsule::execute_hashmap_undeferred_ref`).

## 2. Operational Fast Path (`OperationalExact`)

1. **Frontend Optimization (`ExactFrontendWorkspace`):**
   - Eliminates the redundant `normalize::canonicalize` + `tokenize_canonical_with_policy` pass previously triggered inside `RidgeSystem::propose_p6_raw` via `extract_native_candidates`.
   - Reuses `canon`, `offsets`, `sents`, `toks`, `p0_slot`, `p0_lex`, `seeds_for_repair`, `union_items`, `spans`, and `DocContextScratch` across document scans.
   - Uses `O(log N)` `partition_point` lookup (`token_span_for_bytes_bsearch`) for `TrainLexicon` spans.
   - Replaces `BTreeMap<(u32, u32), AnnotatedCandidate>` in `union_proposals` with a reusable `Vec<UnionRawItem>` sorted by `(start_byte, end_byte, seq)` and linearly folded with inline `apply_p0_preserving_cutoff`.
   - Omits unused `LocalCandidateIndex::build(&spans)` construction in operational mode (`BC1` operates directly on span byte bounds and token lengths).
2. **Lookup Backends (`src/kernel/mod.rs`):**
   - `EK-K2` `OpenAddrTable`: `mix64` hash mixer, co-located `OpenAddrSlot { key, fid }`, `EMPTY_FID = u32::MAX` sentinel, strict load factor `<= 40%` (`PerNamespaceOpenAddr` and single-table `UnifiedOpenAddr` with `UnifiedSlot { key, base_id, rf3_id, rf1_id }`).
   - `EK-K3` `DenseHybridTable`: bijective `O(1)` dense arrays for `C0Shape` and 10 Base unary vocab-ID lanes (plus `OOV_SENTINEL`, `BOS_SENTINEL`, `EOS_SENTINEL`), paired with `OpenAddrTable` (`load <= 40%`) for sparse/pair Base keys, `RF3`, and `RF1`.
3. **`FR3` Shared Document Cache & Zero-Alloc `RF3`/`RF1`:**
   - `SharedDocBaseUnaryCache` pre-resolves the 10 Base unary lanes (`C0Surface 0/1`, `C1Window 0..5`, `C3Sentence 1`, `C4Section 0`), `idf_weights`, `rf3_shape`, and FNV-1a prefix states (`0xA304`, `0xA305`) once per document token.
   - `Rf3ShapeTables` precomputes L1-resident tables for `0xA301`, `0xA302`, and `0xA303`.
   - `emit_rf3_zero_alloc` performs zero heap allocations per candidate; `emit_rf1_stack` uses a `[u8; 256]` stack lowercase buffer (with exact `to_ascii_lowercase` fallback for spans `> 256` bytes).
4. **Selective Deferred Computation:**
   - **Pass 1 (all candidates):** Hot scalar `w_e` scan (`Base + RF3`) directly into `z_e` WITHOUT writing `scratch_base` on the ~90%+ rejected candidates (`q < tau_exist`).
   - **Pass 2 (`q >= tau_exist` survivors only):** Evaluates conditional typing (`W_t` over `Base + RF1`), ontology support (`U4` over `Base` and optional `onto_rf1`), exact `BC1` suppression (`tok_end - tok_start >= 4`, nested `q_j > q_i + 0.08`), and ambiguity deferral (`use_deferral = true`, `tau_defer = 0.40`).
   - **Policy Comparator Support:** Supports `use_deferral = false` (`OA10` comparator with identical weights) when explicitly requested by caller.
