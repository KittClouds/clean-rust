# DRAGONFLY-I-QUALIFICATION-REPORT

Campaign: dragonfly-aho-v01 · Directive: DRAGONFLY-I-DA-01-V01 · Phase: DA-06 terminal qualification · Date: 2026-12-06
Starting checkpoint: `49fa32e0` on branch `dragonfly-aho-v01`.
Host: AMD Ryzen 7 5800X3D (8 cores, 16 logical), 31.9 GiB RAM, Windows 11 Pro 10.0.26300, `x86_64-pc-windows-msvc`, rustc 1.96.0.

Companion records: `DRAGONFLY-I-GATE-MATRIX.json` (gate outcomes DA-G00 to DA-G21), `DRAGONFLY-I-PERFORMANCE-ATLAS.md` (all measurements), `DRAGONFLY-I-HYPOTHESIS-LEDGER.md`, `DRAGONFLY-I-RESIDUAL-LEDGER.md`, `reports/DRAGONFLY-OWNER-ACCEPTANCE-DA06-V01.md` (owner decisions), `contracts/DRAGONFLY-OPERATING-ENVELOPE-V01.md` (frozen targets and the DA-06 revision), `rust/dragonfly/DRAGONFLY-PRODUCTION-CONTRACT.md` and `DRAGONFLY-PRODUCTION-GUIDE.md`.

---

## 1. Disposition

**`DRAGONFLY_I_PRODUCTION_QUALIFIED_SCOPED`**, conditional on the release steps in section 9 completing: the local commit, the tag, the packages, and the clean-checkout reproduction. Until those complete, DA-G19 and DA-G21 are `NOT_EXECUTED`.

The required responsibilities are demonstrated inside the declared scope. The scope is:

- literal recognition over the Alex-shaped lexical family, with the exact-path semantics of the production contract;
- the representation R2 at up to 200,000 patterns and the consumer limits in section 8;
- Chrysalis integration with the authority split of decision D-04;
- one host, the one in the header.

Outside the scope, and not claimed: scan speed on W2 dense output at the T-SCAN bound (owner-accepted, section 6.2); overlapping scan speed parity with Daachorse; R05-compatible behaviour without consumer-side filters; durable identifiers across stores; cross-platform reproducibility beyond the host; process-kill injection during publication.

Gate summary (`DRAGONFLY-I-GATE-MATRIX.json`): 12 PASS, 6 PASS_SCOPED, 1 PARTIAL (DA-G10, the W2 scan), 1 NOT_APPLICABLE (DA-G18), and 2 NOT_EXECUTED (DA-G19 and DA-G21, which close at the release steps in section 9).

## 2. Owner decisions applied

The decisions are recorded as given in `reports/DRAGONFLY-OWNER-ACCEPTANCE-DA06-V01.md`. This report does not add to them.

| ID | Decision | Applied in |
|---|---|---|
| — | R2 retained. R3 not pursued. No further prefilter experiments or broad sweeps. | Treatment selection; hypothesis ledger DF-AH05 |
| — | The W2 dense-output T-SCAN miss is accepted as a scoped limitation. T-SCAN is not relabelled PASS. | Section 6.2; gate DA-G10 |
| D-01 | Identifier Option A: retired identifiers are not recycled within a store lifetime; identifiers are not durable across stores. | Production contract §4 and §8 |
| D-02 | Catalog copy-on-write accepted for the initial release. Batch mutation recommended. | Production guide §8; contract §7; section 5.3 |
| D-03 | Complete `KeyLimit` verification and the remaining refusals within DA-06. | `resource_refusal.rs`; lifecycle run (section 4) |
| D-04 | Chrysalis authoritative for normalized membership and surface identifiers; catalog for references, entries and scopes. The protected Chrysalis value representation is not modified. | Integration contract §3 and §9 |
| D-05 | `DELTA_NOT_REQUIRED`. | `reports/DRAGONFLY-DELTA-DISPOSITION-V01.md` |
| D-06 | Ignored raw logs kept in the Library, not force-added; committed administrative sidecars inspected; unnecessary sidecars excluded from the package and the tracked release tip, without rewriting history. | Section 9 |

## 3. Implementation qualified

| Package | Version | Role | Dependencies |
|---|---|---|---|
| `dragonfly-aho` | 0.1.0 | Standalone recognition kernel (R2 representation) | none (zero dependencies) |
| `dragonfly-alex` | 0.1.0 | Alex-profile admission, canonicalization, inventory and scan adapter (`alex-surface-v1`) | `dragonfly-aho` |
| `dragonfly-chrysalis` | 0.1.0 | Chrysalis-backed store, generation build, publication and currency | `dragonfly-aho`, `dragonfly-alex`, `incremental-fst` (default features; no pulse in production) |

The protected `rust/incremental-fst` was consumed as is. It has no tracked modifications (gate DA-G00). The Daachorse crates are used only in the benchmark harness, as references: `daachorse =0.4.1` (pinned Alex reference) and `daachorse` 5.1.0 (additional reference).

The identity of the qualified implementation is the commit and tag recorded in `DRAGONFLY-I-RELEASE-MANIFEST.json`, not this document. The packaged crates' versions are the versions above.

## 4. Verification

### 4.1 Test suite and static checks

All results are from `receipts/` on the qualification host.

| Check | Command | Result | Receipt |
|---|---|---|---|
| Tests, debug | `cargo test --workspace --locked` | exit 0; 86 passed, 0 failed, 1 ignored (the 60-second run, run separately in 4.3) | `DA06-FINAL-TEST-DEBUG-V01.log.txt` |
| Tests, release | `cargo test --workspace --locked --release` | exit 0; 86 passed, 0 failed, 1 ignored | `DA06-FINAL-TEST-RELEASE-V01.log.txt` |
| Doc tests | included in the workspace run | the kernel crate-level doctest and the Alex and Chrysalis doc tests pass | same logs |
| Clippy | `cargo clippy --workspace --all-targets --locked -- -D warnings` | exit 0 | `DA06-FINAL-CLIPPY-V01.log.txt` |
| Formatting | `cargo fmt --check -p dragonfly-aho -p dragonfly-alex -p dragonfly-chrysalis` | exit 0 (after formatting the new `golden_digests.rs`; formatting only) | `DA06-FINAL-FMT-V01.log.txt` |
| Dependency resolution | `cargo tree --locked --workspace` | exit 0 | `DA06-CARGO-TREE-LOCKED-FINAL-V01.txt` |
| Advisory audit | `cargo audit` | exit 0; 23 crate dependencies scanned; no vulnerabilities reported | `DA06-CARGO-AUDIT-FINAL-V01.log.txt` |

The consumer transcripts are tests, not manual checks: `dragonfly-aho/tests/consumer_transcript.rs` and `dragonfly-chrysalis/tests/consumer_transcript.rs` compare the standalone and integrated example outputs with the expected transcripts, and both pass in debug and release.

### 4.2 Correctness

- Oracle validity (DA-01): 21 fixtures; sensitivity controls detect injected faults (`DRAGONFLY-ORACLE-VERIFICATION-RECEIPTS-V01.json`, `DRAGONFLY-ORACLE-SENSITIVITY-V01.json`).
- Construction invariants (DA-02): 10,040 automata, 0 failures.
- Parity (DA-02, DA-03): 0 mismatches for leftmost-longest and overlapping; 476 treatment fixture checks and 120,000 seeded checks in DA-03.
- DA-06 shipping run: the kernel, Daachorse `LeftmostLongest` and Daachorse `Standard` agree on every scan (count and digest) for W0 and W2 at 25,000 patterns.
- Golden digests: inventory and bundle digests for a fixed input are pinned in `golden_digests.rs`.

### 4.3 Concurrency

`dragonfly-chrysalis/tests/concurrency.rs`, 60.03 s, 8 readers, 1 writer, 1 publisher, release profile. Test passed with no panic. 1,173,269 mutations; 156,111 publisher rounds, of which 23,937 published; 5,631,958 reader scans, each cross-checked twice; final revision 937,876. Log: `receipts/DA06-CONCURRENCY-60S-V01.log.txt` (exit 0). The superseded pre-stream attempt is kept as `DA06-CONCURRENCY-60S-ATTEMPT-01-PRE-STREAM-SUPERSEDED.log.txt`.

### 4.4 Resource refusal

Typed refusals are tested at each layer:

- Kernel (`dragonfly-aho/src/lib.rs` unit tests): refusal of empty, duplicate, reserved and oversized patterns; the depth cap for patterns longer than the `u16` limit; input limits; budget and cancellation reported rather than hidden.
- Alex adapter (`dragonfly-alex/src/lib.rs` unit tests): every admission and plan refusal is reported, and none is dropped silently.
- Chrysalis (`dragonfly-chrysalis/tests/resource_refusal.rs`, eight tests): the live-key limit refuses growth and preserves the committed state; the bulk-batch limit refuses before any write; a bulk batch that would exceed the live limit commits nothing; a kernel refusal fails the build and leaves the serving generation; a surface longer than the consumer key length is refused at admission and not stored; a refused change does not poison the store; a build over the surface limit is refused before compilation.
- At 200,000 keys, after the renewals, the store refused a 200,001st key with `StoreError::KeyLimit { keys: 200001, max: 200000 }` (`receipts/DA06-LIFECYCLE-200000-V01.json`).

### 4.5 Sustained operation

Section 6.3.

### 4.6 Examples

- Standalone: `dragonfly-aho/examples/standalone_consumer.rs`.
- Chrysalis-integrated: `dragonfly-chrysalis/examples/integrated_consumer.rs`.

Both run in the test suite against their transcripts (4.1).

## 5. Chrysalis integration and generation currency

### 5.1 Authority split

Chrysalis is authoritative for normalized surface membership and for allocated surface identifiers. The catalog is authoritative for reference sets, entries, scopes and related metadata. Mutation, snapshot construction and failure handling span both. The protected Chrysalis value representation is not modified (D-04).

The scan API takes an automaton and an inventory. Chrysalis is consulted at snapshot and build time, never during a scan.

### 5.2 Currency separates lexical revision from recognition inventory

`Currency` has three values:

- `Current`: the served generation was built at the live lexical revision.
- `RecognitionCurrent`: the live dictionary has moved on, but the recognition inventory has not. The served automaton answers every query as one built now would, up to fingerprint collision. A metadata-only change produces this state and needs no recompilation.
- `RecognitionStale`: the recognition inventory differs from the live dictionary. The served generation answers with the old recognition and must not be presented as current.

`GenerationStatus` reports `lexical_behind_by` (the number of lexical revisions the served generation trails) and `recognition_current`. Both are separate from the digests, so a caller can tell a metadata lag from a recognition lag.

In the sustained run the served generation was `RecognitionStale` in 89 of 90 samples and `Current` in one. The publisher is the limit at 200,000 surfaces: a recognition-relevant publication takes about one second, while the writer produces mutations faster than the publisher can publish them. The run confirms that readers were always served a published, held generation, and that the settled generation was `Current`.

### 5.3 Recognition fingerprint

The recognition fingerprint is the exclusive-or of truncated BLAKE3 digests of the recognition inventory's members. It is linear, so it is a change detector only:

- It is **not a proof** of equality. Under XOR, equal digests cancel, so distinct inventories can share a fingerprint. Equal fingerprints do not imply equal inventories, and a different fingerprint does imply a change.
- It is **not authentication**. It carries no key and no signature, and it is not designed to resist deliberate collisions.
- A full build does not trust a ledger's fingerprint. `check_coherence` derives the digests from the inventory and compares them. A random-sequence test (three seeds, 200 mutations each) runs both directions and asserts that fingerprint equality and digest equality agree.

The contract states these limits in section 9 (R-DA06-DIG-01, accepted scoped).

### 5.4 Generation-specific cross-check

Each published generation is recorded in a ledger keyed by its publication identifier, with its lexical revision, inventory digest and bundle digest. Readers check it while they scan:

- In the 60-second run, each reader scan is cross-checked against the ledger record of the generation the reader holds, before and after the scan. The run reports each scan as cross-checked twice.
- In the sustained run, each reader checks every 4,096th scan. Every 25th publication runs an independent verification that recomputes the served inventory and bundle digests and compares the served scan with a fresh compile of the same inventory. Nine independent verifications passed.

### 5.5 Resource accounting by component (200,000 surfaces)

From `receipts/DA06-ACCOUNTING-200K-V01.json` (four post-change runs; the figures are identical across runs):

| Component | Bytes |
|---|---:|
| Automaton (measured) | 21,686,028 |
| Inventory | 125,200,030 |
| Surface records, transient during build | 50,217,118 |
| Construction peak above compile start | 108,898,112 |
| First generation (inventory and automaton) | 146,886,058 |
| Serving plus candidate during renewal | 293,772,551 |
| Publication peak above live | 22,121,880 |

The process working set after renewals is 1,696 to 1,704 MiB (1.66 GiB). The construction-memory target in the envelope is 1.5 GiB. This figure includes the bulk-load residue, and the owner has not chosen the measure (R-DA06-MEM-01).

### 5.6 Reuse accounting, reported separately from digest cost

Reuse and digest cost are reported as separate quantities:

| Quantity | Median of four post-change runs | Range |
|---|---:|---:|
| Renewal build (recognition change) | 890 ms | 722 to 964 ms |
| Renewal publication with full validation | 106 ms | 92 to 113 ms |
| Digest share of renewal build (ratio of medians) | 4.59% | 4.44 to 4.92% |
| Per-round digest share, maximum | 5.53% in one run | — |
| Unchanged snapshot, metadata-only fast path | 0.0001 ms | — |
| Redundant publication (DA-05) | 0.0013 ms | against an 866 ms build |

Digests are not computed on any fast path. The 5% digest bound of T-REUSE is met on the ratio-of-medians reading and missed by one per-round maximum. The owner has not chosen the reading (R-DA04-03).

### 5.7 Publication costs and batching

At 200,000 surfaces, a recognition-relevant upsert costs about 500 ms (median of four runs; range 429 to 561 ms) and a metadata-only upsert about 459 ms (range 441 to 484 ms). Owner decision D-02 gives 640 ms for the metadata-only upsert; that figure was not reproduced and is kept as the decision text. Each upsert copies the catalog. Batch mutations are the supported pattern and amortize the copy.

## 6. Performance and sustained operation

Full tables are in `DRAGONFLY-I-PERFORMANCE-ATLAS.md`. This section gives the verdicts and the measurements a consumer needs.

### 6.1 Frozen targets

| Target | Measurement | Result | Disposition |
|---|---|---|---|
| T-BUILD | build at 200,000, median of five | 0.663 s (≤ 2.0 s) | PASS |
| T-MEM | retained bytes against Daachorse 0.4.1 | 1.882× (≤ 2.0×) | PASS |
| T-SCAN, W0 | leftmost, 25,000, median of seven | 1.645× (≤ 2.0×) | PASS |
| T-SCAN, W2 | leftmost, 25,000, median of seven | 3.105× (≤ 2.0×) | PARTIAL, owner-accepted scoped limitation |
| T-ALLOC | allocations per steady-state W0 leftmost scan | 0 | PASS |
| T-REF | typed refusal tests and the observed `KeyLimit` | section 4.4 | PASS |
| T-CONC | 60.03 s, 8 readers, cross-checked | 0 panics | PASS |
| T-REUSE | 0 recompilations for no-change batches; digest share | 4.59% (ratio of medians) | PASS_SCOPED (reading open) |
| T-LIFE | capture, compile, publish at 200,000 | 1.020 s initial; 1.104 s renewal | PASS |
| T-CONSUMER | standalone and integrated transcripts | equal | PASS |
| T-COR, T-ORD | oracle, parity and identifier tests | 0 mismatches | PASS |

The frozen targets in the envelope are unchanged. The DA-06 revision of the envelope records each result.

### 6.2 The W2 dense-output scan

W2 dense output runs 2.6× to 3.1× Daachorse 0.4.1 under leftmost-longest matching at 25,000 patterns across the DA-03 and DA-06 runs (DA-03 ledger 2.64, DA-03 receipt 2.75, DA-06 3.105). The scan path has not changed since DA-03. The cause is per-step cost on dense recognition output, not avoidable work (`DRAGONFLY-SCAN-FRONTIER-V01.md` §3). The owner accepted the miss as a scoped limitation, so it is recorded as PARTIAL and not relabelled PASS. The remaining alternative, Option R3 (an independent double-array), was not admitted, and the owner decided not to pursue it. The W2 overlapping workload is 2.12× Daachorse `Standard`, which is not a frozen target.

### 6.3 Sustained operation

`receipts/DA06-SUSTAINED-200000-V01.json`, harness `chrysalis-harness/src/bin/da06_sustained.rs`, exit 0. 200,000 surfaces; 8 readers; 1 writer; 1 publisher; the mutation mix is 60% replacement, 20% redundant, 10% cancelling pair, 10% remove-and-restore.

| Verdict | Value | Bound | Result |
|---|---:|---:|---|
| Panics | 0 | 0 | pass |
| Stalled windows | 0 | 0 | pass |
| Live generations, maximum | 2 | ≤ 10 | pass |
| Heap growth (last third ÷ middle third) | 0.994 | ≤ 1.10 | pass |
| Private memory growth | 1.001 | ≤ 1.10 | pass |
| Working-set growth | 0.997 | ≤ 1.10 | pass |
| Final currency | `Current` | `Current` | pass |
| Final served generation equals from-scratch derivation | true | true | pass |

Wall time 1,132.1 s against a 900 s sampling budget (the difference is per-sample work and the settling comparison). 726,821 reader scans, 249 publications plus the settling publication, 545 mutations (446 applied). Working set 877 to 1,652 MiB during the run.

## 7. Alex divergences and the R05 lineage

The R05 Phoenix Alex path is a distinct lineage from the consumer Alex contract that Dragonfly reproduces. It was checked on one registry (86 entities) and one text (`docs/shortrun.md`, 159,398 bytes). The check is in `reports/DA06-R05-COMPATIBILITY-V01.md`, with the result in `receipts/DA06-R05-COMPAT-RESULT-V01.json`. No Dynamic NER or NLI run was repeated. The harness in `compat-r05/` names the R05 crates by absolute path into the staged checkout, so it reproduces only on the host that holds that checkout. The check is bounded to that host.

Results: 568 common explicit identifiers (the same span and the same unique entity); 590 spans where Dragonfly reports two or more identifiers and R05 reports one (resolution differences); 36 spans where Dragonfly reports a match R05 would reject for whole-word reasons.

| Class | Divergence | Consumer obligation |
|---|---|---|
| D1 | Whole-word boundaries: Dragonfly's exact path has no token-boundary check | Filter by the boundary rule |
| D2 | Typographic folding into joiners (quotes, dashes) | Covered by D1 for the 36 spans |
| D3 | Authority and ambiguity: Dragonfly reports every entity in the phrase-key bucket | Apply the authority order to the bucket |
| D4 | Admission: R05 admits up to six tokens and 512 bytes; Dragonfly up to four tokens and 256 bytes | Review for registries with longer labels |
| D5 | Stop words: no difference | None |
| D6 | Capital rule: R05 applies it at scan time; Dragonfly applies none in the exact path | Apply it after the scan |
| D7 | Derived-surface rules differ in detail | Not compared; review before adoption |
| D8 | Identifier type: `u64` in R05; string, `u32` and FNV-derived identifiers in Dragonfly | Map between them (no loss for this registry) |

The conclusion, as the report states it, is that there is no drop-in replacement claim. Adopting Dragonfly in place of R05 Alex requires the consumer-side filters (D1, D3, D6) and review of D4 and D7. R05 itself is unchanged. Whether an R05-compatible adapter is wanted is an owner decision (R-DA06-R05-01).

## 8. Operating limits and exclusions

### 8.1 Limits

From `rust/dragonfly/DRAGONFLY-PRODUCTION-CONTRACT.md` and the operating envelope:

| Limit | Value |
|---|---|
| Patterns | 200,000 live keys (`StoreLimits::CONSUMER`); 4,096 per bulk batch |
| Bytes per pattern | 256 |
| Total pattern bytes | 64 MiB |
| States | 2^26 |
| Input per scan | 1 GiB |
| Matches per scan | caller-supplied budget, reported explicitly |
| Surface tokens | 4 meaningful tokens (`MAX_PHRASE_TOKENS`) |
| Surface bytes | 256 (`MAX_SURFACE_BYTES`) |

### 8.2 Exclusions

- R3 representation; prefilter; delta or base-relative recognition (not required, D-05).
- Durable identifiers across stores (D-01).
- R05-compatible adapter behaviour without consumer-side filters.
- Overlapping-scan speed parity with Daachorse `Standard` (ratio 1.7 to 2.1 at 25,000 for W0 and W2; not a frozen target).
- W2 leftmost speed parity (owner-accepted miss).
- Process-kill injection during publication (R-DA04-06).
- Streaming scans (deferred).
- Public crate publication, remote Git push, downstream deployment (directive §73).

### 8.3 Residuals

The residual ledger lists each item with its status. The open items that need an owner decision are: R-DA04-03 (the T-REUSE reading), R-DA06-MEM-01 (the construction-memory measure), R-DA06-R05-01 (an R05-compatible adapter), and R-DA04-02 (the bulk-load time of about 18 s at 200,000, which the release does not gate).

## 9. Release, packaging and identity

Release steps and their records:

1. **Sidecars (D-06).** The DA-01 to DA-05 `*.kammi-request.json` sidecars tracked under `experiments/dragonfly-aho-v01/library/` are inspected for sensitive administrative values before any change, and the sidecars judged unnecessary for the release are removed from the tracked tip with `git rm --cached`, and the release manifest lists which were removed. History is not rewritten. The DA-06 sidecars are not committed. Raw logs (`*.txt`) are ignored by the existing rule `*.txt` and are kept in the Library through registration, not committed; the ignore rule is not changed and nothing is force-added.
2. **Explicit staging.** Only explicit paths are staged. Unrelated dirty paths (`experiments/Claudia/README.md`, `experiments/discovery-virus-dv-00a-v01/*`) are excluded.
3. **Local commit and tag.** One local commit with the attribution line `Co-Authored-By: Claude Haiku 5.5 <noreply@anthropic.com>`, and the local tag `dragonfly-i-v0.1.0`. Nothing is pushed.
4. **Packages.** `dragonfly-aho` is packaged with `cargo package --locked` from the clean release commit. `dragonfly-alex` and `dragonfly-chrysalis` cannot be packaged by Cargo in this repository, because their path dependencies are unpublished and Cargo resolves them against the registry; their package of record is a source archive from `git archive` of `rust/dragonfly` and `rust/incremental-fst`. The packages and archives are kept untracked, and their SHA-256 hashes are in the release manifest.
5. **Clean-checkout reproduction.** `git archive` of the tag into a scratch directory, then `cargo test --workspace --locked --no-fail-fast` with a separate target directory. DA-G19 moves to PASS only if this exits 0.
   - *Attempt 01, on the first candidate commit `f4b3574c`, failed.* This machine has `core.autocrlf=true`. `git archive` exported the two consumer transcripts with CRLF line endings, and the byte-for-byte comparison in `dragonfly-aho`'s `consumer_transcript` test failed. The working tree passed because its transcripts are LF. The failure log is kept as `receipts/DA06-CLEAN-CHECKOUT-ATTEMPT-01-FAILED.log.txt`.
   - *Correction.* The release commit adds `rust/dragonfly/.gitattributes`, which sets `text eol=lf` on the transcript fixtures. The comparison stays byte for byte. No test was weakened.
   - *Attempt 02, on the release commit,* is recorded in `DRAGONFLY-I-RELEASE-MANIFEST.json` with its log, `receipts/DA06-CLEAN-CHECKOUT-V01.log.txt`.
6. **Library registration.** The DA-06 runs are registered with `review.kind: ai_only`, `retention: metadata_only`, and honest provenance. Each registration is verified by a readback.

The release manifest (`DRAGONFLY-I-RELEASE-MANIFEST.json`) records the commit, tag, toolchain, lock hash, package hashes, and host. The source manifest (`DRAGONFLY-I-SOURCE-MANIFEST.sha256`) records the hashes of the source files at the release commit.

## 10. What was not done

- No remote Git push. No public crate publication. No downstream deployment.
- No modification of protected Alex production source (`rust/phoenix`, `rust-native`), protected Chrysalis production source, or `rust/incremental-fst`.
- No DF II or DF III work.
- No human review. All review labels in the Library are AI-only and exploratory.
- The owner keeps final adoption and deployment authority.
