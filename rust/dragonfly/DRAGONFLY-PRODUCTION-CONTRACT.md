# DRAGONFLY-PRODUCTION-CONTRACT

Dragonfly I, version 0.1.0. Terminal disposition: `DRAGONFLY_I_PRODUCTION_QUALIFIED_SCOPED`.
This contract states what the release promises, what it measured, and what it does not claim.
Anything outside sections 2 to 4 is outside the qualified scope (section 8).

Campaign record: `experiments/dragonfly-aho-v01/`. Qualification report:
`experiments/dragonfly-aho-v01/release/DRAGONFLY-I-QUALIFICATION-REPORT.md`.
Source and package identity: `experiments/dragonfly-aho-v01/release/DRAGONFLY-I-RELEASE-MANIFEST.json`.

## 1. Packages

| Crate | Version | Depends on | Role |
|---|---|---|---|
| `dragonfly-aho` | 0.1.0 | none | Literal recognition kernel: Aho–Corasick over bytes, overlapping and leftmost-longest delivery, explicit budgets and limits. `#![forbid(unsafe_code)]`. |
| `dragonfly-alex` | 0.1.0 | `dragonfly-aho` | Alex-compatible surface adapter: canonicalization, admission, auto-aliases, scope post-filter, source spans, identifiers. |
| `dragonfly-chrysalis` | 0.1.0 | `dragonfly-aho`, `dragonfly-alex`, `incremental-fst` (protected, unmodified), `blake3 =1.8.9` | Chrysalis-backed lexicon store, generation compiler and publisher. |

`publish = false` for all three. No crate is published. The lock file is `rust/dragonfly/Cargo.lock`, and every
qualification command runs with `--locked`.

Toolchain: Rust 1.96.0 (`rust/dragonfly/rust-toolchain.toml`). Target: `x86_64-pc-windows-msvc`.

## 2. Supported responsibilities

| ID | Responsibility | Surface | Where it is verified |
|---|---|---|---|
| R-1 | Compile a set of byte patterns, each with a caller-supplied `u32` identifier, into one immutable automaton | `Automaton::build(&[Pattern], Limits)` | DRAGONFLY-SEMANTIC-PARITY-RECEIPTS-V01 (DA-02, pass, seeds 1–10,000); DRAGONFLY-CONSTRUCTION-INVARIANTS-V01 (pass); resource refusal tests |
| R-2 | Overlapping recognition: every occurrence, in contract order | `Automaton::overlapping`, `collect_overlapping` | DRAGONFLY-DA03-TREATMENT-PARITY-V01 (pass: 476 fixture checks, 120,000 seeded checks, 0 mismatches); DA-06 shipping benchmark agreement |
| R-3 | Leftmost-longest, non-overlapping recognition over the bytes given | `Automaton::leftmost_longest`, `collect_leftmost` | same as R-2; Daachorse 0.4.1 `LeftmostLongest` agreement on every DA-06 benchmark workload |
| R-4 | Explicit budgets and cancellation: a stopped scan reports why | `Budget`, `Control`, `ScanReport::completion`, `StopReason` | `consumer_transcript` (budget 1 and cancellation transcript lines); DRAGONFLY-KERNEL-FAULT-1..7 (detected) |
| R-5 | Alex surface admission, canonicalization, auto-aliases, scope post-filter, source byte spans and stable identifiers | `dragonfly_alex::{admit, phrase_key, generate_auto_aliases, plan_entry, Inventory, compile_with, scan}` | `DRAGONFLY-LEXICAL-CONSISTENCY-REPORT-V01.md` (DA-04); `dragonfly-alex` unit tests (11); DRAGONFLY-OFFSET-CONTROLS-V01 (pass); `DA06-R05-COMPATIBILITY-V01.md` (bounded, one registry) |
| R-6 | Lexicon store with bulk load, upsert, remove, replace, snapshot and reconstruction, coherent under mutation | `LexiconStore` | lexical consistency tests (14); random sequences (2); bulk finish failure; arena and metrics |
| R-7 | Generation build from a snapshot, reuse of the automaton when recognition is unchanged, compare-and-publish, currency | `Generation::{build, build_reusing}`, `Publisher::{publish, current, status}`, `Currency` | publication tests (7); recognition renewal tests (13); golden digests; concurrency (60 s, 8 readers, 1 publisher) |
| R-8 | Typed refusal of every supported resource limit | `Limits`, `BuildError`, `StoreError::KeyLimit`, `StoreError::BatchTooLarge`, `BuildFailure::ResourceRefused`, `ScanError::InputTooLarge` | `resource_refusal` (7 tests, including a build over the surface limit refused before compilation) and kernel limit tests |

## 3. Guarantees

Each guarantee holds for the stated scope and is checked by the listed evidence.

- **Literal correctness.** For every fixture and every seeded random inventory in the DA-03 suite, the kernel agrees with
  the independent oracle (`dragonfly-oracle`) and with Daachorse 0.4.1 by count and digest. Result: 0 mismatches.
- **Byte offsets.** Match spans are `[start, end)` byte offsets of the scanned bytes. Source spans from the Alex adapter map
  canonical spans back to the source text and are reported only on character boundaries.
- **Identifiers.** Kernel identifiers are exactly the caller's `u32` values. `u32::MAX` is reserved and refused
  (`IdentifierReserved`). Duplicate patterns are refused (`DuplicatePattern`), and the first occurrence is named.
- **Empty and malformed inputs.** An empty pattern is refused (`EmptyPattern`). An empty inventory builds an automaton with no
  matches. Input longer than `MAX_INPUT_BYTES` (2^30 bytes) is refused (`InputTooLarge`) rather than truncated. Alex refusals
  (empty canonical text, no meaningful token, more than four meaningful tokens, longer than 256 bytes) are reported
  per surface and are never dropped silently.
- **No silent truncation.** Budgets stop a scan with `Incomplete(MatchBudget)` or `Incomplete(Cancelled)`. A limit
  violation returns a typed error. Indices are checked; no index wraps and no identifier is truncated.
- **Immutable generations.** A generation never changes after publication. A reader that holds one sees the same answers
  for as long as it holds it (`held generation changed under its reader` is an asserted invariant in the concurrency test).
- **Coherent publication.** A candidate built from a snapshot carries that snapshot's lexical revision and digests.
  The publisher refuses a stale candidate, a candidate whose expectation no longer matches, and an invalid candidate.
  A refused candidate leaves the served generation in place.
- **Reuse.** A redundant request, a cancelled pair of requests, and a metadata-only change publish without compiling an
  automaton (asserted in harness and tests; measured at 0.0013 ms at 200,000 surfaces). A casing-only change advances the
  lexical revision and keeps the recognition current.
- **Concurrency.** Any number of readers may scan a held generation while one writer mutates the store and one publisher
  publishes. The run is cross-checked per generation (section 5).

## 4. Limits

Every limit is checked before work is done, and every violation returns a typed error.

| Limit | Value | Constant or field | Typed error |
|---|---:|---|---|
| Patterns per automaton | 200,000 | `Limits::ENVELOPE.max_patterns` | `TooManyPatterns { count, max }` |
| Bytes per pattern | 256 | `Limits::ENVELOPE.max_pattern_bytes` | `PatternTooLong { index, len, max }` |
| Total pattern bytes | 64 MiB (67,108,864) | `Limits::ENVELOPE.max_total_pattern_bytes` | `TotalPatternBytesExceeded { total, max }` |
| States (and transitions) | 2^26 (67,108,864) | `Limits::ENVELOPE.max_states` | `StateLimitExceeded { max }` |
| Outputs | at most one per pattern | structural | — |
| Input bytes per scan | 2^30 (1 GiB) | `MAX_INPUT_BYTES` | `ScanError::InputTooLarge` |
| Surfaces per generation build | 200,000 | `BuildLimits::CONSUMER.max_surfaces` | `BuildFailure::ResourceRefused { surfaces, max }` (refused before compilation) |
| Live keys in a store | 200,000 | `StoreLimits::CONSUMER.max_live_keys` | `StoreError::KeyLimit { keys, max }` (checked before any write) |
| Keys per bulk batch | 4,096 | `StoreLimits::CONSUMER.max_bulk_keys` | `StoreError::BatchTooLarge { keys, max }` |
| Generations retained | the served generation, plus any that readers still hold | reference counting | observed in the sustained run (section 6) |
| Matches per scan | caller budget; unlimited by default and reported | `Budget` | `Completion::Incomplete(StopReason::MatchBudget)` |

Serialized automata: none. A generation is rebuilt from trusted logical records (directive section 61). No persisted
format, version, checksum or endianness rule exists in 0.1.0, so no persisted artifact is admitted.

## 5. Concurrency and publication model

- `LexiconStore` serializes its own mutations. A snapshot is a coherent view of the store at one revision.
- `Generation::build` compiles from a snapshot. `Generation::build_reusing` reuses the automaton of a serving generation when the
  recognition fingerprint is unchanged, and compiles otherwise.
- `Publisher::publish(candidate, expected)` is compare-and-publish. Its decisions are `Published`, `Redundant` (the bundle
  equals the served bundle), `Stale` (the candidate is older), `ExpectationMismatch`, and `Invalid`.
- Readers call `Publisher::current()` and hold an `Arc<Generation>`. The generation is freed when the last holder drops it.
- Each generation carries its publication identifier, lexical revision, inventory digest, bundle digest and recognition
  fingerprint. A reader can check a held generation against the publisher's ledger for its identifier.

## 6. Verified behaviour under load

| Run | Result |
|---|---|
| 60-second run, 8 readers, 1 writer, 1 publisher, release (`DA06-CONCURRENCY-60S-V01.log.txt`) | 0 panics; 1,173,269 mutations; 23,937 publications; 5,631,958 reader scans, each cross-checked twice; final revision 937,876 |
| Sustained run, 200,000 surfaces, 8 readers, 15-minute planning budget (`DA06-SUSTAINED-200000-V01.json`) | see `DRAGONFLY-I-QUALIFICATION-REPORT.md` section 6 |

## 7. Performance statements

All figures are from the release build on the host recorded in the receipts (AMD Ryzen 7 5800X3D, Windows 11, rustc 1.96.0).
Ratios are against Daachorse 0.4.1, the pinned Alex reference engine.

| Statement | Figure | Receipt |
|---|---|---|
| Construction, 200,000 surfaces, median of five | 0.66 s (limit 2.0 s) | `benchmarks/DA06-SHIPPING-KERNEL-200000-V01.json` |
| Retained memory, 200,000 surfaces | 1.88× Daachorse 0.4.1 (limit 2.0×) | same |
| Publication, capture to publish, 200,000 surfaces, median of five | 1.02 s initial; 1.10 s renewal (limit 2.0 s) | `benchmarks/DA06-LIFECYCLE-200000-V01.json` |
| Leftmost-longest scan, W0 ordinary lexical, 25,000 patterns, 8 MiB | 1.64× Daachorse 0.4.1 (limit 2.0×) | `benchmarks/DA06-SHIPPING-KERNEL-25000-V01.json` |
| Leftmost-longest scan, W2 dense output, 25,000 patterns, 8 MiB | 3.10× Daachorse 0.4.1 — **above the limit; not claimed** | same |
| Overlapping scan, W0 and W2 | 1.72× and 2.12× Daachorse `Standard` — not claimed as competitive | same |
| Steady-state leftmost scan allocations | 0 | same |

Where Daachorse is superior: W0 and W2 leftmost scanning, W2 overlapping scanning, and the static scan of Daachorse 5.1.0 on
several leftmost workloads (N-13 in the negative data ledger). Where the release is competitive: construction time, retained
memory within the 2.0× bound, zero allocation per steady scan, and the lifecycle of a generation at the consumer size.

Mutation cost is a release property the consumer must plan for. A recognition-relevant single-surface upsert costs about
0.5 s at 200,000 surfaces, and a metadata-only upsert about 0.5 s (DA-06 measurement; the earlier 640 ms figure was not
reproduced). Bulk load of 200,000 surfaces takes about 18 s and is paid once. Use `bulk_upsert` for batches.

## 8. Outside the qualified scope

These are excluded. Each is recorded in the residual ledger with its owner status.

1. **Dense-output leftmost scanning performance.** The T-SCAN target for W2 is not met (3.10×). It is not claimed.
2. **Drop-in Alex replacement for the R05 Phoenix lineage.** R05 and the consumer Alex contract differ in word boundaries,
   typographic folding, authority ordering, the capital rule, derived surfaces and identifier type (D1–D8 in
   `DA06-R05-COMPATIBILITY-V01.md`). A consumer that needs R05 behaviour must add those filters. No R05 adapter is supplied.
3. **Persisted or serialized automata and generations.** Generations are in memory and are rebuilt from records.
4. **Durable identifiers across stores or processes.** Surface identifiers are stable within a store lifetime (D-01, Option A).
   Retired identifiers are not recycled within a store lifetime. They are not cross-store entity identities.
5. **Delta or base-relative recognition.** Not adopted (`DELTA_NOT_REQUIRED`). Every recognition change rebuilds the automaton.
6. **Prefiltering.** Not built or evaluated (DF-AH05 deferred).
7. **Alternative representations.** R0, R1 and R3 are not shipped (R3 was not admitted; see the treatment selection report).
8. **Streaming recognition.** Scans take complete inputs.
9. **Multiple concurrent writers and unrestricted mutation of an automaton.** Not required.
10. **Feature `fault-injection`.** Verification only. Not part of the production feature set. Production builds leave it off.
11. **`pulse` (Chrysalis failure injection).** A development-dependency only. Not enabled in production builds.
12. **Downstream deployment, Alex integration, public crate publication, remote Git push.** Not performed.
13. **Dragonfly II and III.** Not included.
14. **Fingerprint authentication.** The recognition fingerprint is a 128-bit truncated BLAKE3 XOR ledger. It detects ordinary
    change. It is collision-limited, it is not proof of equality, and it is not a security control (section 9).

## 9. Digests and fingerprints

- `inventory_digest` and `bundle_digest` are BLAKE3 digests of a canonical byte stream over the inventory and the
  bundle profile and limits. They are verified by recomputation (`verify_served` in the sustained harness and in the
  concurrency cross-check). They are integrity checks on the stream, not authentication.
- The recognition fingerprint is the XOR of per-surface truncated digests. Equal fingerprints mean that no change was
  detected. It is not proof of equal recognition. XOR is linear, so a set of surfaces chosen to cancel can produce equal
  fingerprints, and a stale recognition could then look current. The release relies on the fingerprint only as a
  change-detector for ordinary lexicon changes. Generation-specific digests are the verification.
- Digest computation is skipped on every fast path, so a fast path reports no digest cost. The digest cost is measured
  on the renewal path (`experiments/dragonfly-aho-v01/reports/DA06-ACCOUNTING-V01.md`).

## 10. Compatibility statement

The contract is for version 0.1.0. A change to the byte stream of a digest, to the admission rules, to the kernel limits, or to
the profile changes the golden digests (`tests/golden_digests.rs`) and requires a new version and a changelog entry.
