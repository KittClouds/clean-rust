# DRAGONFLY-CHANGELOG

All dates are local.

## 0.1.0 · 2026-12-06 · first production release (scoped)

Terminal disposition: `DRAGONFLY_I_PRODUCTION_QUALIFIED_SCOPED`. Qualification record:
`experiments/dragonfly-aho-v01/release/DRAGONFLY-I-QUALIFICATION-REPORT.md`.

### Added

- `dragonfly-aho` 0.1.0: Aho–Corasick kernel over bytes with overlapping and leftmost-longest delivery, explicit
  `Limits`, typed `BuildError`, `Budget`, `Control`, `Completion`, `ScanError`, and `Stats`. Treatment R2: breadth-first
  state numbering, 16-byte state records, flat sorted edges, fully resolved rows for depth at most two, and dictionary
  links for overlapping output.
- `dragonfly-alex` 0.1.0: Alex-compatible surface adapter for profile `alex-surface-v1`. Canonicalization with offsets,
  admission (at most four meaningful tokens, at most 256 canonical bytes), auto-aliases, planning with refusals, inventory
  construction, scope post-filter, source byte spans, `IdMode::Stable` and `IdMode::AlexFnv`.
- `dragonfly-chrysalis` 0.1.0: `LexiconStore` on the protected `incremental-fst` (bulk load, upsert, remove, replace,
  snapshots, reconstruction), `StoreLimits` and `BuildLimits` with consumer limits, `Generation` with build and
  renewal reuse, `Publisher` with compare-and-publish and `Currency`, recognition fingerprint, inventory and bundle digests.
- Typed resource refusals for every limit in the operating envelope, each with a test.
- Consumer examples with byte-compared transcripts: `standalone_consumer` (kernel) and `integrated_consumer` (store,
  publication, renewal, reuse, refusal).
- Golden digest test for the fixed lexicon (`tests/golden_digests.rs`).
- Concurrency test: 3-second default run and a 60-second ignored run (8 readers, 1 writer, 1 publisher, digest cross-check).

### Changed during qualification (DA-04 to DA-06)

- Kernel `verify_structure` now runs in time linear in states and pattern bytes. The exhaustive reference is kept as
  `verify_structure_exhaustive`.
- Generation digest input is block-staged in 64 KiB blocks instead of collected in one buffer. The byte stream is unchanged;
  the golden digests verify this.
- `Generation` exposes its fields through accessors (`publication_id`, `lexical_revision`, `inventory_digest`,
  `bundle_digest`, `recognition_fingerprint`, `automaton_reused`, `automaton`, `inventory`, `profile`, `kernel_limits`,
  `surface_count`).
- `Publisher::status` and `GenerationStatus` distinguish lexical lag from recognition staleness.
- `StoreLimits` and the `with_limits` constructor; limit checks run before any write.

### Verified

- Debug and release workspace tests pass (`cargo test --workspace --locked`).
- Clippy with `-D warnings` on all targets passes for the three crates.
- `cargo fmt --check` passes for the three crates.
- `cargo audit` reports no advisories for the locked dependency graph.
- The 60-second concurrency run passes (`DA06-CONCURRENCY-60S-V01.log.txt`).
- Shipping measurements at 200,000 and 25,000 surfaces (`DA06-SHIPPING-KERNEL-*`, `DA06-LIFECYCLE-200000-V01.json`).

### Known limits of this release

- Leftmost-longest scanning of dense-output workloads (W2) is 3.10 times Daachorse 0.4.1. The frozen target is 2.0 times.
  It is not met and not claimed.
- Each recognition-relevant change rebuilds the automaton. Single-surface mutations cost about half a second at 200,000
  surfaces. Batch them.
- Surface identifiers are stable within one store lifetime. They are not durable across stores.
- Alex divergences from the R05 Phoenix lineage are documented. The release is not a drop-in replacement for it.
- No serialized automaton or generation format. Generations are rebuilt from records.

### Not in this release

Thompson NFA, Levenshtein automata, prefilters, delta or base-relative recognition, serialized automata, streaming
recognition, Dragonfly II and III, Alex integration, and downstream deployment.
