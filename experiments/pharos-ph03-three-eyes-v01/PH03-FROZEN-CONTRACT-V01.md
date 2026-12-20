# PH-03 · Frozen Contract: Pharos III — The Three Eyes

**Directive:** `PHAROS-PH03-THREE-EYES-V01` · **Campaign:** `pharos-ph03-three-eyes-v01`  
**Reference Note:** `note_e3368ac5f8474732` · **Parent Disposition:** `PHAROS_PH02_FIRST_LIGHT_COMPLETE_SCOPED` (preserved unchanged)  
**Status:** Frozen prior to PH-03 implementation and prior to any timed measurement. Thresholds and boundaries below may not be relaxed post-hoc; any unresolved limitation must be reported honestly via scoped completion or refusal.

---

## 1. Protected Inheritance & Isolated Workspace

- **Protected substrate (`rust/`):** `rust/dragonfly/crates/{dragonfly-aho,dragonfly-alex,dragonfly-chrysalis}` and `rust/incremental-fst` shall not be modified.
- **Historical experiments:** `experiments/pharos-ph02-first-light-v01/`, `experiments/pharos-ph02-speed-lab-v01/`, and `experiments/dragonfly-thompson-levenshtein-speed-lab-v01/` shall not be modified.
- **Integration workspace:** `experiments/pharos-ph03-three-eyes-v01/workspace` using `#![forbid(unsafe_code)]`, Rust `1.96.0` (edition 2021), `publish = false`.
- **Predecessor custody & clerical resolution:** The frozen Thompson (`dragonfly-nfa` Attempt II) and Approximate (`dragonfly-lev` + `dragonfly-lev-chrysalis` Attempt II) candidate inventory in `CANDIDATE-FREEZE-V01.json` contains exactly **32** verified `.rs`/`.toml` files (`13` + `10` + `9`, `0` hash mismatches); the previously stated count `33` in `INTEGRITY-REVIEW-AND-FREEZE-V01.md` is formally reconciled as a clerical summary typo with zero missing source files.

---

## 2. Accelerated Candidate Admission Controls (PH-03B)

Each candidate (`PH-02 Speed Lab Attempt II`, `Thompson Attempt II`, `Levenshtein/OSA Attempt II`) must pass focused integration controls before final admission (`ADMITTED`, `ADMITTED_SCOPED`, or `REFUSED_FALLBACK_SELECTED`):

1. **Pharos Speed Lab Attempt II (`pharos-lexicon`):**
   - **Coherence & authority currency:** Distinguish coherent immutable generations, unpublished mirror changes (`StaleGeneration`), quarantined authorities (`Quarantined`), externally superseded authorities (`AuthorityCurrency::ExternallySuperseded`), historical generations (`RecogniseIn` vs `Currentness::Historical`), and failed/interrupted resynchronizations.
   - **Publisher replacement & incarnation isolation:** `resynchronise` resets `Publisher` atomically only on complete success, advances a monotonic `store_incarnation` counter, keeps prior `Arc<LexicalGeneration>` immutable, prevents historical evidence from being selected as current, and reuses recognition-equivalent geometry where valid.
   - **Digest separation:** Keep O(1) incremental compositional BLAKE3-256 XOR accumulators (`pharos.lexical-generation/v2\0`) strictly separated from the ordered streaming cryptographic seal (`pharos.lexical-generation-canonical-seal/v3\0`), which is computed on demand at durable publication/export/verification boundaries and never per local query. Explicitly separate `v1`, `v2`, and `v3` domains.
   - **Private bulk envelope extension:** Keep the public `StoreLimits::CONSUMER` contract (`4,096` batch / `200,000` live keys) intact while permitting a private, isolated single-pass bulk path up to `200,000` live keys inside `PharosLexicon` with atomic refusal, exact live-key ceiling enforcement, checkpoint coherence, and measured peak transient memory.
2. **Thompson Attempt II (`dragonfly-nfa`) & Levenshtein/OSA Attempt II (`dragonfly-lev` + `dragonfly-lev-chrysalis`):**
   - Consume exact SHA-256 verified copies of the 32 frozen files.
   - Verify all zero-capture, single-capture, mixed 0/1-capture, multi-capture, region-boundary, empty-capture, static-closure fallback, lookahead pruning, deterministic tuple, and versioned `Status::Incomplete` semantics.
   - Verify radius `0..=2`, `Levenshtein`/`Osa`, scalar limits (`<= 32` query, `<= 34` reachable candidate), transpositions, valid & invalid UTF-8 (`ByteMatcher::step_r*`), dictionary FST + dirty buffer traversal, `Limits`, and full-matrix oracle parity.

---

## 3. Generalized Lexical Organ & Normalization Profile (PH-03C)

1. **Preserve historical profiles:** `LexicalProfile::v1()` and `LexicalProfile::v2()` remain bit-for-bit compatible with PH-01/PH-02 (`alex-canonical-v1`, 4-token Chrysalis admission, `BoundaryPolicy::None` / `TokenBoundary`).
2. **Authorize `LexicalProfile::v3()` (`pharos-unicode-v3`):**
   - **Generalized literal admission (`S-9` resolved in Pharos):** Uses qualified public interfaces of `incremental-fst` (`IncrementalFstMap`) and `dragonfly-aho` (`Automaton::build`, `Limits::ENVELOPE`) directly from `PharosLexicon`'s single authoritative mirror, removing the 4-token cap on literal surface admission while retaining `key_bytes = 256`, `alias_limit = 64`, `max_live_keys = 200,000`, and explicit admission/refusal receipts.
   - **Separated derived views:** Phrase-key construction (`<= 4` meaningful tokens by default, configurable) and anchor derivation are recorded per surface via explicit eligibility (`PhraseEligibility::Admitted` vs `ExcludedOverTokenBound { tokens }`), so 5+ token scientific, technical, legal, organizational, and narrative surfaces are recognized literally without silent exclusion.
   - **Unicode-preserving normalization (`pharos-unicode-v3`):**
     - Pure ASCII follows the exact `ASCII_CANON` fast path (equivalent byte-for-byte to ASCII `v2`).
     - Non-ASCII typographic quotes/dashes normalize (`\u{2018}`/`\u{2019}` -> `'`, `\u{2013}`/`\u{2014}` -> `-`, `\u{00B7}` kept as joiner).
     - `ch.is_alphanumeric()` maps through scalar `ch.to_lowercase()`, recording the original byte offset for every emitted UTF-8 byte.
     - Non-leading combining diacritical marks (`U+0300..=U+036F`, `U+1AB0..=U+1AFF`, `U+1DC0..=U+1DFF`, `U+20D0..=U+20FF`, `U+FE20..=U+FE2F`) are preserved in-place without claiming NFC/NFKC equivalence or full locale-sensitive case folding.
     - `BoundaryPolicy::UnicodeWord` inspects decoded neighboring Unicode scalars (`char::is_alphanumeric()`) rather than raw bytes so non-ASCII letters act as word characters (e.g., `Café` stays `café` and does not match inside `caféine`).
3. **Selection & withdrawal:** Accept conservative `S-14` span occupation (blocked/ambiguous spans occupy their interval without promoting contained shorter matches) and append-only `F-A7 / S-19` store-first withdrawal ordering.

---

## 4. Unified Generation, Shared Preparation & Three Eyes Cooperation (PH-03D–PH-03H)

- **Unified generation (`LexicalGeneration`):** Single immutable snapshot holding authority pins, admitted literal inventory + R2 automaton, `SurfaceRefIndex`, phrase/anchor views (lazy `OnceLock`), `ApproximateIndex` (lazy `OnceLock`, built on first approximate demand with first-use metrics), and versioned `StructuralProgramSet` (reused independently of metadata/scope changes).
- **Shared `PreparedSource`:** Normalizes text and verifies `SourceBinding::Bound` (BLAKE3) once; tokenizes into `PreparedTokens` (`dragonfly_nfa::Token` with original UTF-8 byte spans + `dragonfly_nfa::Region` partitions) lazily via `OnceLock` only when structural/composed recognition requests it. Preserves `max_source_bytes = 65_536`, `max_literal_occurrences = 4_096`, `max_candidates = 16_384`.
- **Independent recruitment modes (`AcquisitionMode`):**
  - `Exact` (default; zero Thompson/Approximate preparation or execution),
  - `Structural`,
  - `Approximate`,
  - `Composed(CooperationPolicy)`,
  - `Diagnostic`.
- **Cooperation & Provenance:**
  - `ExactToStructural`: activates Thompson only when mandatory-anchor requirements hold (skipping with `SkippedByPolicy` otherwise) or scans all regions when fallback applies; distinguishes complete proof from heuristic windows.
  - `StructuralToApproximate`: queries `ApproximateDictionary` only on structurally captured spans (`<= 32` scalars) without scanning the document fuzzily, preserving all equal-distance tied candidates without auto-promotion or confidence-score collapse.
  - `AccessPolicy`: enforced at evidence return across results, excerpts, associations, diagnostic traces, and candidate counts.

---

## 5. Pre-Frozen Operational Screen & Budget Envelope (PH-03J)

- **Hard timed experimental wall-clock ceiling:** **900.0 seconds** total across setup, calibration, performance measurement, diagnostics, repair measurement, and teardown, tracked in `PH03-BUDGET-LEDGER-V01.json`.
- **Exact-only preservation criterion (pre-frozen):** Under matched `--release` workload conditions inside this workspace, `LexicalProfile::v3()` exact-only `prepare_1kib`, `recognise_1kib`, and `select_1kib` medians must remain within `<= 1.25x` (or `+2.0 µs` noise floor) of the `LexicalProfile::v2()` speed-lab baseline, with **0** structural compilations, **0** structural tokenizations, and **0** approximate dictionary initializations on the exact-only path.
- **Terminal dispositions:** `PHAROS_PH03_THREE_EYES_COMPLETE`, `PHAROS_PH03_THREE_EYES_COMPLETE_SCOPED`, or `PHAROS_PH03_THREE_EYES_BLOCKED` (never full production qualification).
