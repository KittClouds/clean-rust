# First Breath (II-02D, v01): Scientist Handoff

Directive: MEMORY-ASCENT-II-02D-V01 · THE FIRST BREATH. Campaign: `memory-ascent-ii-02d-native-vector-organ-v01`.

## Disposition

**`FIRST_BREATH_NATIVE_VECTOR_ORGAN_RELEASE_CANDIDATE_SCOPED`**. This is a scoped release candidate, not an unqualified release.

* Gates (FB-G0 to FB-G14): 6 PASS, 9 PASS_SCOPED, 0 PARTIAL, 0 FAIL. See `receipts/FIRST-BREATH-GATE-MATRIX.json`.
* The owner keeps final adoption and deployment. Nothing here is promoted to owner-accepted or production authority.
* Every Library record is proposed evidence, `ai_only`, `metadata_only`. None is human-adjudicated or independently verified.

## Release identity

| Item | Value |
| --- | --- |
| Base commit | `8e75cc5e3c170a87d75960ad2c6f4caae8db633a` (branch `lexicon-chrysalis-first-flight-v01`) |
| Release commit and tag | The commit that adds this handoff and the release manifest, tagged `memory-ascent-ii-02d-first-breath-v01`. The commit hash is reported in the final message, because a file cannot record the commit that contains it. |
| Release manifest | `receipts/FIRST-BREATH-RELEASE-MANIFEST.json`, sha256 `d758d46b225b8d7f98b07b782fad27b1ff8827026f9d4f73f0fd9b2e33bf14e2` (122 receipts, 51 source files, 6 documents) |
| Gate matrix | `receipts/FIRST-BREATH-GATE-MATRIX.json`, sha256 `c8238a32ea005ebf5b866c74fc92bfe53ae33b9ad17e3dd5c9453ef6f65cae6a` |
| Terminal disposition | `receipts/FIRST-BREATH-TERMINAL-DISPOSITION.json`, sha256 `480f0a896f4320611baa378715c08bdbc2f0e1722a802a9efad60382159fb245` |
| Rerun comparison | `receipts/final-04/FIRST-BREATH-FINAL-04-RERUN-COMPARISON.json`, sha256 `52c21929c48172a44104ab5aeb2f951acd318cb46f4eab6fae41308321eefa8f` |
| Cargo.lock | `workspace/Cargo.lock`, sha256 `35aa83d464a3aab6652245c5d9a510c34219ba84fb8647ad3b177ac7139cfbee`, unchanged |
| Toolchain | rustc and cargo 1.96.0, clippy 0.1.96, rustfmt 1.9.0, resolver 3 |

Executables, built with `cargo build --release --locked -p memory-ascent-first-breath --bins --jobs 1` (final-04 build):

| Executable | Bytes | sha256 |
| --- | --- | --- |
| first-breath-exercise.exe | 3501056 | `faa40056e279154b4fe79ee6a6bbc9f8ebee29259a5f9a978d9a236a5a0d813e` |
| first-breath-consumer.exe | 2858496 | `be6f08a6bbc453919fa0c10c0fdf2106b14a10975e7b66c8644cc19c1ec2f028` |
| first-breath-inherited.exe | 2858496 | `34f1e41fbc4bb84f3b7b1bd7cb67cdf7650317e4e197da85ff501e570cfd1a07` |
| first-breath-scale.exe | 2851840 | `c54022b746323d07b81bec6fc45c79c0aca91a0df8ad378f794746c13708615e` |
| first-breath-gateway.exe | 2691072 | `b59157d072fffa59b42787149b9bd08c7e0c58d89d3ad9f64f49ffe848040db3` |
| first-breath-mcp.exe | 2805248 | `8c6d63340dc022f1548dc0cd8a3e79d724d2a0583b487bb0220863eca1308ffe` |

The final-02 executables had the same byte sizes but different hashes. The difference comes from rustfmt, which changed line numbers in the inherited-probe source after the final-02 build. The binaries were rebuilt from the formatted source and the deterministic controls were rerun into `receipts/final-04/`. Every non-timing field of the twelve final-02 receipts is reproduced (`receipts/final-04/FIRST-BREATH-FINAL-04-RERUN-COMPARISON.json`). The final-02 receipts are kept as the pre-format record.

## Where things are

* Organ crate: `workspace/crates/memory-ascent-vector`
* Inherited engine, unmodified: `workspace/crates/phoenix-turboquant-owned`
* Integration (exercise, consumer, probes, gateway, MCP): `workspace/crates/memory-ascent-first-breath`
* Documents: the `FIRST-BREATH-*.md` files in the experiment root
* Receipts: `receipts/`. The authoritative rerun outputs are in `receipts/final-04/`.
* Library registration manifests: `registrations/`
* Scratch stores (not durable; rebuildable from the binaries): `D:\memory-ascent-ii-02d-scratch`

## Library registrations (local V03 CLI, `kammi library register`)

Every run is `metadata_only`, `ai_only`, and `proposed` authority. Each read-back matched the local SHA-256 of every artifact.

| Run | Status | Run key |
| --- | --- | --- |
| D0 inherited debug stack baseline | failed | `research:run:memory-ascent-ii-02d-native-vector-organ-v01:ii02d-d0-inherited-debug-stack-baseline:a001` |
| Organ crash test, first attempt | failed | `research:run:memory-ascent-ii-02d-native-vector-organ-v01:ii02d-organ-crash-test-first-attempt:a001` |
| Clippy with deny warnings, blocked by inherited lints | failed | `research:run:memory-ascent-ii-02d-native-vector-organ-v01:ii02d-clippy-deny-warnings-blocked-by-inherited:a001` |
| rustfmt check before formatting | failed | `research:run:memory-ascent-ii-02d-native-vector-organ-v01:ii02d-rustfmt-check-before-format:a001` |
| Organ verification at final source (retry of the crash-test attempt) | succeeded | `research:run:memory-ascent-ii-02d-native-vector-organ-v01:ii02d-organ-verification-final-04:a001` |
| Inherited stack characterization | succeeded | `research:run:memory-ascent-ii-02d-native-vector-organ-v01:ii02d-inherited-stack-characterization:a001` |
| Inherited population probe, final-04 | succeeded | `research:run:memory-ascent-ii-02d-native-vector-organ-v01:ii02d-inherited-population-probe-final-04:a001` |
| Cross-organ exercise, final-04 | succeeded | `research:run:memory-ascent-ii-02d-native-vector-organ-v01:ii02d-cross-organ-exercise-final-04:a001` |
| Standalone consumer, final-04 | succeeded | `research:run:memory-ascent-ii-02d-native-vector-organ-v01:ii02d-standalone-consumer-final-04:a001` |
| Scale probe, nine configurations, final-04 | succeeded | `research:run:memory-ascent-ii-02d-native-vector-organ-v01:ii02d-scale-probe-final-04:a001` |
| First-breath integration tests, before formatting | succeeded | `research:run:memory-ascent-ii-02d-native-vector-organ-v01:ii02d-first-breath-integration-tests:a001` |
| First-breath integration tests, after formatting | succeeded | `research:run:memory-ascent-ii-02d-native-vector-organ-v01:ii02d-first-breath-integration-tests-postfmt:a001` |
| Gate matrix, release manifest and terminal disposition (current) | succeeded | `research:run:memory-ascent-ii-02d-native-vector-organ-v01:ii02d-first-breath-release-disposition:a005` |

The disposition run has five attempts, and each later one follows a change to a file the manifest covers. `a001` registered the manifest before the shortlist-depth correction (Q3). `a002` followed the correction. `a003` followed the post-format integration log, and its manifest listed a draft of this handoff. `a004` left the handoff out, but its manifest was written with CRLF line endings. Git stores LF, so the committed file did not match the registered hash. `a005` is current. The generators now write LF, so the committed bytes match the registered hash. The earlier attempts are kept as history. The `library_registration` field inside the terminal-disposition JSON reads "pending" because it was written before registration; the run keys are recorded here.

## How to consume it

The consumer guide (`FIRST-BREATH-CONSUMER-GUIDE.md`) gives the Rust API, the MCP handshake and what a consumer must not assume. In brief:

* **Rust library** (`memory_ascent_vector::NativeVectorOrgan`): the only surface that builds and publishes generations.
* **Line gateway**: `first-breath-gateway.exe --store <path>`. It searches and resolves only.
* **MCP server**: `first-breath-mcp.exe --store <path>`, protocol `2025-11-25`, six tools (`vector_describe`, `vector_inspect`, `vector_activate`, `vector_search`, `vector_resolve`, `vector_release`). It searches and resolves only. The store must already exist.

Verification, run from `workspace/`:

```powershell
cargo test --locked --release -p memory-ascent-vector --features test-fault-injection
cargo test --locked -p memory-ascent-vector
cargo test --locked --release -p memory-ascent-first-breath
```

The `test-fault-injection` feature gates the crash-hook test, so it runs only in the first command.

## Answers to §47 Q1–Q16

**Q1. Which inherited numerical engine was used?** `phoenix-turboquant-owned`, format PHXTQ001. Its twelve source files are byte-identical to the II-02B vendor copy (`receipts/engine-src-workspace-sha256.txt` and `receipts/engine-src-vendor-sha256.txt`). The exact-page format is `phoenix-memory-embeddings` (PHXEM001), unmodified.

**Q2. What source adaptations were made?** (a) Path depth: the workspace sits one level deeper, so `phoenix-memory-embeddings` is five parent steps away in the workspace manifest and four in the vendor copy. (b) The workspace `rust-version` is 1.85; it was 1.89 during setup. No receipt records why (ledger F-08); the owner should confirm. (c) A new crate, `memory-ascent-vector`, is the organ. It uses the engine only through its public verified-open and search API. No engine source was modified.

**Q3. Which acquisition modes exist?** `approximate` scans the whole activated population for any `top_k` and reports `ApproximateFullPopulation` or `ApproximateAuthorizedPopulation`. `shortlist_exact_refined` takes the compressed top `depth` rows and rescores them with exact f32 inner products, reporting `RefinedGlobalShortlist{depth}` or `RefinedAuthorizedShortlist`. Admission requires `top_k <= depth <= min(512, rows)` (`validate_depth`, `admission.rs`). `top_k` is at most 128. (The envelope and contract wrongly said "1 to 512" until this pass; corrected, and the manifest regenerated.)

**Q4. Which retention and profiles are supported?** `compressed_only` supports only the compact profile. `exact_backed` supports compact or refined. Bits are 2 or 4. A refined activation on compressed-only is refused with `EXACT_BACKING_UNAVAILABLE`. A refined acquisition against a compact activation is refused with `REFINEMENT_NOT_ACTIVATED`. There is no silent fallback (test `profile_requirements_are_enforced_without_fallback`).

**Q5. Does numerical parity survive integration?** Yes, for the tested surfaces. These are bit-for-bit: approximate results against the engine's direct search; refined scores against the engine's exact rerank; wire answers against native answers; MCP answers against native answers, including the resolved evidence digest. On the inherited 4096 × 768 population, all four configurations pass. The refined maximum absolute score error against an f64 brute-force reference is 2.98e-08, which is f32 rounding. Refined top-10 equals the brute-force top-10 for 9 of 16 queries at 2 bits and 16 of 16 at 4 bits. Scope: refined results are exact only over the shortlist (R-05), and there is no digest-level comparison against the predecessor fixture (R-04). Approximate recall is reported and not gated: mean 0.594 at 2 bits, 0.875 at 4 bits.

**Q6. What identifies a space, generation, representation and activation?** `NumericalSpaceId` is BLAKE3 over the domain `memory-ascent-vector/numerical-space/v1` and the length-prefixed canonical JSON of the space. `GenerationId` (`…/generation/v1`) and `RepresentationId` (`…/representation/v1`) are content-addressed at build. These three are durable. `ActivationId` is a process-local counter and is not durable. Ordinals are generation-local. Join across organs through the source revision and byte interval (`FIRST-BREATH-NUMERICAL-IDENTITY-CONTRACT.md`).

**Q7. What is current, and what is historical?** `inspect` reports `CURRENT`, `STALE`, `UNAVAILABLE` or `INVALID`, with precedence INVALID > UNAVAILABLE > STALE > CURRENT. Only `CURRENT` is readable by default. `STALE` is readable only under `ReadPolicy::AllowHistorical`, and then the response carries `historical_read: true`. `UNAVAILABLE` and `INVALID` are refused with `GENERATION_NOT_READABLE`. Currentness is rechecked on every acquisition and every resolution.

**Q8. What happens when a source changes?** Publishing a successor retires the old generation to `STALE`, and its history stays readable under `AllowHistorical`. Structural lineage does not follow automatically. In the cross-organ exercise, a successor's structural walk visited one node and did not reach the third revision (`Incomplete(ProviderTruncated)`). The lineage must be re-pointed first (R-10).

**Q9. What happens when exact backing is absent?** Refined activation on a compressed-only generation is refused at activation with `EXACT_BACKING_UNAVAILABLE`. A refined acquisition against a compact activation is refused with `REFINEMENT_NOT_ACTIVATED`. Neither falls back to approximate results.

**Q10. How are permissions and incomplete coverage handled?** Denied sources are removed inside the organ, before any score leaves it. Resolution of a denied source is refused (test `permission_removes_denied_occurrences_before_scores_leave_the_organ`). Each response reports one of four completeness variants. Under permission, refined results are restricted to the shortlist (R-07). The lexical organ has no permission filter, so a consumer must filter its candidates before reading evidence (R-08). The cross-organ exercise returned 0 denied items from every organ.

**Q11. What is the resource envelope?** Admission bounds are in `FIRST-BREATH-OPERATING-ENVELOPE.md` §2. The largest activation estimate is 28,409,856 bytes (about 27.1 MiB), for exact-backed 4-bit at 4096 × 768. The inherited probe's largest sampled process working set was 87.6 MiB, and the scale probe's was 69.0 MiB. Both are process-wide and include the harness. Both are under the 256 MiB historical limit, but no harness enforces that limit with a Job object (R-02). Store files range from 3.4 MB to 17.2 MB.

**Q12. What are the cold and retained economics?** Activation takes about 30 to 126 ms across the probes (single runs on a shared host). Amortized cost per query, from envelope §5: exact-backed 4-bit is 201,599 µs per query for a cold single query and 73,346 µs per query over 16 reused queries. Compressed 4-bit is 68,311 µs cold and 31,575 µs over 16 reused. These are arithmetic over single measurements, not benchmarks.

**Q13. Can the organ release and restore its capability?** Release returns the organ to dormancy and leaves the store unchanged; `database_changed` is false in every probe. A backup restore reproduces the same hits bit for bit in-process (3 hits compared, standalone consumer). Reopening the store in-process reproduces the answers. No cross-host restore is claimed (R-13).

**Q14. Can numerical, lexical and structural acquisition cooperate?** Yes, over the synthetic 12-topic fixture. 120 of 120 evidence items match the stored first line. Lexical and numerical bytes agree 12 of 12. The structural walk reaches revisions b and c for 12 of 12 topics. No organ returned a denied item.

**Q15. What are the limits?** The full register is `FIRST-BREATH-NEGATIVE-AND-RESIDUAL-LEDGER.md`, R-01 to R-18. Most material: R-01 (the MCP surface is a sibling server, not a tool in the protected BC1-03 gateway), R-02 (Job-object limit not enforced), R-03 (allocation traffic not measured), R-05 (refinement is exact only over the shortlist), R-06 (approximate recall is reported and not gated), R-13 (in-process restore only), R-14 (synthetic populations only), R-15 (MCP cannot build or publish), R-16 (inherited debug-only stack overflow, preserved). Two further items are open in this pass: **G2-1**, no organ-level test corrupts bytes inside the store and checks activation refusal (the engine-boundary tamper control is in place); and **F-11**, the deny-warnings clippy run stops at inherited `genesis-core` lints. Our own crates report zero clippy findings without deny. R-18 in the ledger says registration is pending; it was completed afterwards, and the run keys above are the record.

**Q16. What release identity should be inherited?** The release manifest, `receipts/FIRST-BREATH-RELEASE-MANIFEST.json` (sha256 `d758d46b…`), identifies the base commit, source files, lockfile, executables, receipts and documents. The release commit and tag `memory-ascent-ii-02d-first-breath-v01` are reported in the final message. Inherit it only with the scoped disposition above. The excluded operations in the manifest and disposition are part of the contract.

## Not in this package

* No push, deploy, or remote publication.
* This handoff is not registered in the Library, and the release manifest leaves it out, because the handoff cites the manifest's hash. Its contents are reflected in the registered gate matrix and terminal disposition.
* No protected historical workspace was modified (`memory-ascent-bc1-02-20261204`, `memory-ascent-bc1-03-20261204`, II-02B and II-02C directories).

## Clarification (appended 2026-12-06; earlier text is unchanged)

1. **Comparison receipt hash.** The "Rerun comparison" row in the evidence table cites `receipts/final-04/FIRST-BREATH-FINAL-04-RERUN-COMPARISON.json` with sha256 `52c21929c48172a44104ab5aeb2f951acd318cb46f4eab6fae41308321eefa8f`. That value is wrong. The file's bytes, both at the tagged commit `b421e1f4` and in the working tree, hash to `29f763dbb1e1c608e923a5defe40531892c4ac07c058d4fe0dca90bd0a1c7813`. That is the value in the release manifest and in the live Library registration (artifact `art_e2679b346d637953`). The receipt content is unchanged, so this is a citation error, and no numerical rerun follows from it. The original row is left as written so the history stays visible.
2. **Scope of this clarification.** It corrects the hash citation only. The residual dispositions, the successor gateway, the new controls and the phase measurements are recorded in the v02 package and its gate matrix, not here.
