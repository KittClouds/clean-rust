# DRAGONFLY-I · Owner handoff

Campaign: dragonfly-aho-v01 · Directive: DRAGONFLY-I-DA-01-V01 · Disposition: **DRAGONFLY_I_PRODUCTION_QUALIFIED_SCOPED** · 2026-12-06

This page answers the fifteen questions of directive §72. The full evidence is in `DRAGONFLY-I-QUALIFICATION-REPORT.md`, with the gate outcomes in `DRAGONFLY-I-GATE-MATRIX.json`, the measurements in `DRAGONFLY-I-PERFORMANCE-ATLAS.md`, and the release identity in `DRAGONFLY-I-RELEASE-MANIFEST.json`.

---

## 1. Is Dragonfly I ready for production?

Yes, within a declared scope. The disposition is `DRAGONFLY_I_PRODUCTION_QUALIFIED_SCOPED`: every required responsibility inside the scope is demonstrated, and the excluded capabilities are stated. It is ready for your adoption within that scope. Nothing has been deployed, published or pushed. You keep the adoption and deployment decision.

Four decisions remain open for you (listed after section 15). None blocks the scoped release.

## 2. Which exact implementation is qualified?

| Package | Version | Role |
|---|---|---|
| `dragonfly-aho` | 0.1.0 | Standalone kernel, representation R2 |
| `dragonfly-alex` | 0.1.0 | Alex-profile surface layer |
| `dragonfly-chrysalis` | 0.1.0 | Chrysalis-backed store, generations, publisher |

Commit `4906b5a56aea0cbe99c1bc709138aad7d74a823b`, local tag `dragonfly-i-v0.1.0`, rustc 1.96.0, Windows 11, `x86_64-pc-windows-msvc`. The protected `rust/incremental-fst` is consumed unchanged.

## 3. What literal recognition responsibilities are supported?

- Literal occurrence recognition over Alex-shaped surfaces, with a pattern set of up to 200,000 live keys.
- Two delivery modes with explicit budgets and cancellation: overlapping, and leftmost-longest. Each match carries its source byte span `[start, end)` and an identifier; `IdMode` selects stable or Alex-FNV identifiers.
- Admission and planning of surfaces: canonicalization, up to four meaningful tokens and 256 bytes per surface, with every refusal reported and none dropped silently.
- Typed errors at every layer, and explicit completion, so a caller always knows whether a scan finished.
- Lexicon mutation with coherent publication while readers keep scanning.

Streaming scans are deferred and not supported.

## 4. Does it satisfy the intended Alex contract?

For the consumer Alex contract that Dragonfly reproduces, yes. The fixture tests pass (V-01, V-02), and every engine agrees on the digests of the shipping benchmark scans (V-09).

It is not a drop-in replacement for the R05 Phoenix Alex lineage. The bounded R05 check (V-12) recorded 568 common results, 590 R05-only spans and 36 whole-word divergences, and documented divergence classes D1 to D8. The consumer-side filters that matter are whole-word boundaries (D1), authority and ambiguity (D3) and the capital rule (D6). A consumer that needs R05 behaviour must apply those after the scan (`reports/DA06-R05-COMPATIBILITY-V01.md`).

## 5. How does it consume Chrysalis?

The Chrysalis-backed store (`LexiconStore`) holds the normalized membership and the surface identifiers. The catalog holds references, entries and scopes (decision D-04). A snapshot is compiled into a `Generation`, which pairs an automaton with an inventory. The Alex `scan` takes the automaton, the inventory, the text, a scope key and an id mode. It has no store argument, so a scan does not read the store.

## 6. How are recognition generations published?

1. Capture a snapshot of the store with `LexiconStore::snapshot`.
2. Compile it with `Generation::build`, or with `Generation::build_reusing` to reuse the serving automaton where nothing recognition-relevant changed.
3. Publish with `Publisher::publish(candidate, expected)`, where `expected` is an optional publication expectation. The decision is one of `Published`, `Redundant`, `Stale`, `ExpectationMismatch` or `Invalid`.
4. Readers call `publisher.current()`, which returns an `Arc` to an immutable generation. They hold it for as long as they scan.
5. `publisher.status(&live)` reports currency against the live snapshot: `Current`, `RecognitionCurrent` (the dictionary moved on but recognition did not) or `RecognitionStale` (recognition differs, so the served generation must not be presented as current).

At publication the publisher stores each generation's lexical revision, inventory digest and bundle digest. Readers check every generation they hold against that record.

## 7. Which reconstruction events can be eliminated?

Eliminated, with evidence (DF-AH06, DF-AH07):
- recompilation for an unchanged snapshot;
- recompilation for a metadata-only change (the generation is `RecognitionCurrent`);
- recompilation for a redundant mutation;
- recompilation for a cancelled pair of changes.

Not eliminated:
- a full recompilation for a recognition-relevant change, about 0.9 s at 200,000 surfaces (median 890 ms). The owner decided that a base-relative delta is not required (D-05);
- identifier reallocation across committed change sets, which triggers renewal (decision D-01);
- the catalog copy on each change set. This is accepted for the release, and batching is recommended (decision D-02).

## 8. What representation was selected and why?

**R2.** Breadth-first states with 16-byte records, flat sorted edge lists, dense 256-entry rows for depth at most two (109 states), and dictionary links for overlapping output. The terminal array was removed.

Why: the final layout passed the correctness, construction, memory and zero-allocation gates and misses only the W2 leftmost scan speed gate (N-10). At 25,000 surfaces it was faster than the R1 packed layout on every workload measured (DF-AH03: W0 1.61×, W1 6.2×, W2 1.22×, W3 2.7×, W4 1.42×, W5 1.01×).

## 9. How does it compare with Daachorse?

Measured on this host against Daachorse 0.4.1 (pinned reference), with Daachorse 5.1.0 as an additional reference:

| Measure | Result |
|---|---|
| Construction at 200,000 surfaces | 0.663 s against 0.913 s. Faster. |
| Retained memory at 200,000 | 1.882×. Larger, within the 2.0× bound. |
| Leftmost-longest, ordinary lexical (W0), 25,000 | 1.645×. Slower, within bound. |
| Leftmost-longest, dense output (W2), 25,000 | 3.105×. Slower, outside the 2.0× bound. Accepted as a scoped limitation. |
| Overlapping, W0 and W2, 25,000 | 1.72× and 2.12× against Daachorse `Standard`. Not gated. |
| Sparse input (W1), 25,000 | 0.38×. Faster (DA-03). |
| Adversarial repeats (W5), leftmost, 25,000 | 5.46×. Slower (DA-03). Not gated. |
| Daachorse 5.1.0, leftmost | Faster than R2 on W0, W1, W2 and W4 at 200,000 (W0: 0.178 s against 0.429 s), and on W1 and W5 at 25,000 (N-13). |

The release does not claim superiority across the board. It claims lifecycle economics, zero-allocation steady-state scanning, and correct coherent publication, on the workloads and host measured.

## 10. What memory, construction and scan performance were demonstrated?

- **Construction, 200,000 surfaces:** 0.663 s median of five, kernel only.
- **Memory:** kernel retained 31.6 MB (31,593,254 bytes); peak heap above baseline 177 MB, against 211 MB for Daachorse.
- **Lifecycle through Chrysalis, 200,000:** capture, compile and publish 1.020 s initial and 1.104 s renewal, both under the 2.0 s bound.
- **Accounting by component at 200,000:** automaton 21.7 MB, inventory 125.2 MB, surface records 50.2 MB (transient), first generation 146.9 MB, serving plus candidate during renewal 293.8 MB.
- **Concurrency:** 60.03 s with 8 readers, 1 writer and 1 publisher. No panics; 5.6 million reader scans, each cross-checked.
- **Sustained:** 1,132 s with 8 readers and the mutation mix. No panics, no stalled windows, at most two live generations, growth ratios 0.994 to 1.001, and the final served generation equal to a from-scratch derivation.
- **Working set:** 0.86 to 1.61 GiB during the sustained run, and 1.66 GiB after renewals in the accounting runs. That is above the 1.5 GiB construction-memory reading in the envelope. The owner has not chosen the measure (decision 2 below).

## 11. Which experimental treatments were rejected?

- **R0**, a generic sparse representation: 15.1 MB retained at 25,000 patterns, 6.99× Daachorse. It fails the memory target (N-12).
- **Dense depth-three rows:** 2.77× Daachorse at the depth analysed. Analysed, not admitted (N-07). The adopted scope is depth at most two.
- **Terminal array:** removed, and adopted as a correction (N-05).
- **Dropping the dictionary links** and walking the full failure chain for overlapping output: analysed, not built (N-08).
- **Ring arbitration** (N-01, every terminal suffix enumerated at each byte) was superseded by head-restart arbitration (N-02), then by depth-bounded finalization with separate arrays (N-03), then by the 16-byte per-state record (N-04). The terminal array was removed last (N-05).
- **R3, an independent double-array:** not admitted. You decided not to pursue it.
- **Prefilter:** no further prefilter experiments (your decision).
- **Base-relative delta recognition:** not required (D-05).

Four layout and arbitration attempts failed one or more gates before the final layout passed. They are kept in the negative data ledger (N-01 to N-13).

## 12. What operating limits apply?

| Limit | Value |
|---|---|
| Live keys | 200,000 (`StoreLimits::CONSUMER`) |
| Keys per bulk batch | 4,096. Bulk load of 200,000 takes about 18 s. |
| Bytes per surface | 256 |
| Tokens per surface | 4 meaningful tokens |
| Total pattern bytes | 64 MiB |
| States | 2^26 |
| Input per scan | 1 GiB |
| Matches per scan | Caller-supplied budget, reported explicitly |

Batch mutations. A single upsert costs about 0.5 s at 200,000 surfaces, because it copies the catalog (D-02).

## 13. How is the component consumed?

As path dependencies from a sibling checkout that holds the same `rust/dragonfly` and `rust/incremental-fst` folders, pinned to tag `dragonfly-i-v0.1.0`. The guide (`rust/dragonfly/DRAGONFLY-PRODUCTION-GUIDE.md`, section 9) gives the manifest lines. Build and test with `--locked`. The standalone and integrated examples show the two usage patterns (`dragonfly-aho/examples/standalone_consumer.rs`, `dragonfly-chrysalis/examples/integrated_consumer.rs`).

Rust 1.96.0 is required (`rust/dragonfly/rust-toolchain.toml`). Windows 11 x86-64 is the qualified host.

## 14. What remains outside the qualified scope?

- R3 representation, prefilter, and base-relative delta recognition.
- Durable identifiers across stores. D-01 (Option A) keeps a surface identifier stable while its surface is referenced, within one store. Identifiers are not durable cross-store identities.
- R05-compatible behaviour without the consumer-side filters.
- Overlapping-scan parity with Daachorse `Standard`. Overlapping delivery is 1.7× to 2.1× slower, recorded and not gated.
- W2 leftmost scan speed within 2.0×: accepted miss.
- Process-kill injection during publication. In-process failures are tested; a process kill was not injected (R-DA04-06).
- Streaming scans (deferred).
- Any host other than the qualification host, and any toolchain other than rustc 1.96.0.
- Public crate publication, a remote push, and downstream deployment. None of these was done (directive §73).

## 15. What exact package, commit and tag identify the release?

- **Commit:** `4906b5a56aea0cbe99c1bc709138aad7d74a823b`, the release code commit, carrying the local annotated tag `dragonfly-i-v0.1.0` (tag object `876f3ddc65565a14bb0e04157624eef339e5dd74`). A first candidate, `f4b3574c`, failed the clean-checkout reproduction on line endings. The correction is the release commit. `f4b3574c` stays in history. The tag was moved from `f4b3574c` to `4906b5a` before any push; it was local and never pushed.
- **Packages and hashes:** `release/packages/` (untracked, verified by hash in the release manifest).
  - `dragonfly-aho-0.1.0.crate`, packaged by `cargo package --locked -p dragonfly-aho` from the clean tag export. The first candidate's crate is kept as `dragonfly-aho-0.1.0-candidate-f4b3574c.crate`.
  - `dragonfly-i-v0.1.0-source.tar`, made by `git -c core.autocrlf=false archive` of the tag's `rust/dragonfly` and `rust/incremental-fst`, so each member's bytes equal its manifest entry. This is the package of record for `dragonfly-alex` and `dragonfly-chrysalis`, which Cargo cannot package in this repository because their path dependencies are unpublished.
- **Source manifest:** `release/DRAGONFLY-I-SOURCE-MANIFEST.sha256`, SHA-256 of the 68 blobs at the tag (`rust/dragonfly` and `rust/incremental-fst`, including `rust/dragonfly/.gitattributes`). Every entry was verified against the source tar.
- **Release manifest:** `release/DRAGONFLY-I-RELEASE-MANIFEST.json`, with the clean-checkout results.

## Decisions still open for you

1. **R-DA04-03, the T-REUSE digest bound.** The digest share of renewal is 4.59% as a ratio of medians (4.44 to 4.92%), with a per-round maximum of 5.53%. Please confirm which reading applies.
2. **R-DA06-MEM-01, the construction-memory measure.** The heap peak of compilation is 177 MB above baseline (kernel). The process working set is 1.66 GiB after renewals in the accounting runs, against the 1.5 GiB reading. Please choose the measure.
3. **R-DA06-R05-01, an R05-compatible adapter.** Do you want one? It needs consumer-side filters for D1, D3 and D6, and a review of D4 and D7 (see the R05 section of the qualification report).
4. **R-DA04-02, bulk-load time.** About 18 s at 200,000. Not gated by this release.

The owner's figure for the metadata-only upsert (640 ms, decision D-02) was not reproduced. Measured values are 441 to 484 ms across four runs, median 459 ms. The decision text is kept as given.

## Not done

- No remote push. No public crate publication. No downstream deployment.
- No change to protected Alex or Chrysalis production source, or to `rust/incremental-fst`.
- No DF II or DF III work.
- No human review. Every review label in the Library is AI-only and exploratory.
- The owner keeps adoption and deployment authority.
