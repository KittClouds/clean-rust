# incremental-fst · Changelog and compatibility notes

Campaign: `LEXICON-CHRYSALIS-FIRST-FLIGHT-V01` · Work package: FFQ-06 · Date: 2026-12-06
Range: `08c04d90` (the Pulse terminal commit, the pre-qualification baseline) to `9be14d2a` (the last code commit of FFQ-05).
Status: changelog for the qualification candidate. No version has been released.

## Changelog

### Changed

- **Default features.** `default` is now `["serde"]`. It was `["serde", "mmap"]`. `mmap` is opt-in because its constructors are `unsafe` and outside the qualified configuration (FFQ D-04).
- **Configuration validation.** A threshold that is NaN, infinite or negative, or an add count of zero, is now rejected with `IncrementalFstError::InvalidConfig`. Before, such values were accepted silently (FFQ-02, D-07).
- **Atomicity documentation.** The guarantee "a mutation either takes full effect or leaves no change" is now scoped to returned errors. A panic inside a mutation is outside it. A damaged base can produce such a panic (FFQ-03, R-PANIC). The comments in `lib.rs` and `core.rs` said otherwise and were corrected.
- **Read-lock comment** in `core.rs` corrected (FFQ-03).
- **Module documentation** for the mmap constructors now says they are opt-in.

### Added

- `IncrementalFstError::InvalidConfig(&'static str)`. The error enum was already `#[non_exhaustive]`.
- `#![cfg_attr(not(feature = "mmap"), forbid(unsafe_code))]` in `lib.rs`. Without `mmap`, the crate cannot contain unsafe code (FFQ-05).
- `rust-toolchain.toml`, pinning Rust 1.96.0 with `rustfmt` and `clippy` (FFQ-05).
- Tests: `tests/ff01_independent_oracle.rs` (4 tests, an independent set and map oracle), `tests/ff02_malformed_and_persistence.rs` (9 tests), `tests/ff03_concurrency.rs` (8 tests). Plus cfg(test) rollback and arena-failure suites, which were already in the baseline.
- Examples: `examples/ff04_qualification.rs` (pauses, bulk, workloads, sustained run) and `examples/ff04_search_stream.rs` (search and stream residuals). Release-profile measurement harnesses.
- Qualification record under `experiments/chrysalis-first-flight-v01/`.

### Fixed

- No behaviour fixes. Two documentation statements were wrong and were corrected: the atomicity claim above, and the read-lock comment.

### Not changed

- Public function, method and type signatures: none changed (checked by diff against `08c04d90`).
- The serialised buffer format: the serde derives and fields are unchanged. Decoding validation (`check_arena`) already existed in the baseline.
- Default thresholds: 10,000 additions and a deletion ratio of 0.3. The retained policy is recorded in FFQ-00 §3.
- The `pulse` feature and its hidden experiment API.

## Compatibility notes

### Source compatibility

- Code that compiles against `08c04d90` with default features still compiles, with one exception: anything that calls the mmap constructors (`from_persisted_mmap`) must now enable `features = ["mmap"]`. Under default features the function is absent, so the error is at compile time.
- Matches on `IncrementalFstError` must keep a wildcard arm. The enum has always been `#[non_exhaustive]`, so a match that did not have one would already have failed. The new variant does not change that.
- `FstConfigOptions` is unchanged. The builder methods behave as before, except that invalid values now surface as errors at construction.

### Behavioural compatibility

- **Invalid thresholds now fail.** Code that passes a NaN, infinite or negative deletion ratio, or an add count of zero, now gets `InvalidConfig` from the constructor. Before, such a configuration was accepted. Check your configuration values before upgrading.
- **Atomicity** holds for returned errors, as before. Code that depended on panics leaving no change should not, because it was never guaranteed (see the atomicity change above).

### Serialisation compatibility

- The `serde` representation of `CompactArenaSet` and `CompactArenaMap` is unchanged. A buffer serialised from `08c04d90` decodes under HEAD, and the reverse holds when the buffer's contents are valid.
- The persisted FST bytes are produced by the same `fst` version (0.4.7). Bytes from another `fst` version are not qualified (R-F14).

### Build and toolchain

- Toolchain: 1.96.0, pinned. The declared minimum `rust-version = "1.85"` is not verified (R-MSRV).
- Platform: Windows x86-64 only, tested.
- Dependencies: `fst` 0.4.7, `memmap2` 0.9.12 (opt-in), `serde` 1.0.229 (default), `serde_json` 1.0.154 (dev only). Locked in `Cargo.lock`.

## Upgrade steps from `08c04d90`

1. Check every configuration value that reaches `FstConfigOptions`. Remove any NaN, infinite or negative deletion ratio and any zero add count.
2. If you use `from_persisted_mmap`, add `features = ["mmap"]` and read its `# Safety` section in the crate documentation. Those constructors are outside the qualified configuration.
3. Match `IncrementalFstError` with a wildcard arm. Handle `InvalidConfig`.
4. Do not depend on a panic leaving no change.
5. Run your own tests against the new default feature set.
