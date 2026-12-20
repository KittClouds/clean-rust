# GEN Engineering Flight 00 — ARMORFORGE report

**Disposition:** The standalone GEN engine and its bounded observation surface are implemented and locally verified as an isolated engineering candidate. This does not authorize production integration or change canonical QPS.

## Work completed

### Stage 0 — mechanism attribution

The V02 case set and original V02 report were left unchanged. A separate factorial diagnostic compares M05.2 while holding α/β packing values fixed, and α/β while holding M05.2 fixed. The source is the already exposed V02 synthetic bundle (1,200 queries); this is an attribution diagnostic, not a new cohort or independent qualification.

| Isolated contrast | Matched query pairs | Upstream/order effect | Menu effect | Packing-order effect | Delivery changes |
|---|---:|---|---|---:|---|
| M05.2, fixed pack parameters | 4,800 | 192 candidate-order changes; 768 score changes; no candidate-membership change | 176 | 16 | 16 improved, 0 regressed |
| α, fixed M05.2/β | 4,800 | No candidate, score, or menu changes | 0 | 262 | 0 |
| β, fixed M05.2/α | 4,800 | No candidate, score, or menu changes | 0 | 6 | 0 |

M05.2 was evaluated in 4,800 configurations, triggered in 768, and emitted 960 trigger/output-change events; summed signed score delta was +316.8000. Its 16 delivery improvements were confined to the previously reported role-confusable G3/G4 × N2/N3 cells. This isolates the M05.2 contribution for this exposed synthetic fixture; it does not establish transfer to natural prose.

The α/β contrasts confirm the earlier diagnostic boundary: those parameters affect packing only, not acquisition or menu construction. The original confounding in the bundled POOLED-vs-GEN comparison is therefore no longer needed to explain the Stage-0 result.

The non-agentive `by` candidate detector is exercised by unit tests for temporal and locative `by`, the two agentive-passive exclusions, token-boundary negatives, and no-`by`. It is a lexical candidate rule, not a semantic parser. The original V02 semantic-guard denominator remains zero; this test does not retroactively qualify the old guard result.

Historical V02 conclusions remain intact: H1 and H2 descriptive contrasts were both 0.000000; H2's 24 positive family deltas did not move the lowest 20% tail point estimate; G5's 16 misses were menu eviction despite all 160 witnesses being available and feasible; and metadata disagreement in G6 removed intended witnesses. The prior report's A3/incomplete-gold and sensitivity-denominator limitations are preserved, not repaired by this engineering flight. See `developmental-results/v02/GEN04_DEV_V02_SCIENTIFIC_REPORT.md` and its companion mechanism report.

### Stages 1–3 — reusable engine and glass-box telemetry

The isolated crate at `experiments/genesis-gen-04/gen-engine/` uses the existing GEN-02/GEN-03 computational implementation and exposes typed acquisition/scoring, menu selection, and evidence-packing stages. It preserves `DirectDenseScratch`, reusable workspaces, and six immutable historical profiles: QPS, POOLED, GEN, GEN+META, QPS+META, and POOLED+META. The required four product-facing profiles are present; the other two remain available for reproducibility. Historical and unsuccessful mechanisms remain catalogued and disabled unless a frozen profile enables them.

There are two surfaces:

- **Execution:** frozen-profile build, typed stage calls, caller-owned workspace, bounded candidate/menu selection, direct pack, and source-bound IDs.
- **Observation:** a 464-byte `StageTelemetry`, separate evaluation/trigger/output-change activity, stage timings, score/order changes, candidate/menu counts and evictions, score margin, item/byte/token use, payload pressure, and scratch growth. `TraceTelemetrySink` writes into caller-owned fixed storage and counts overflow.

Allocation values are supplied by an external allocator counter; the library does not install a global allocator. The new API records whole-query and explicitly stage-attributed deltas separately. A measured total must not be relabeled as a per-stage allocation count.

The V05 release smoke run used a synthetic 512-document corpus, seven interleaved repeats of 10,000 queries per mode:

| Measurement | Result |
|---|---:|
| Telemetry-off median | 1,028,700 µs / 10,000 queries |
| Scalar aggregate telemetry median | 1,025,150 µs / 10,000 queries |
| Aggregate observed delta | −0.345% (treated as noise, not a speedup) |
| Bounded detailed trace median | 1,050,829 µs / 10,000 queries (+2.151%) |
| Telemetry-on/off allocations | 14 calls / 530 bytes per query in every mode |
| Trace buffer | 1,024 slots; 315 events and 0 drops on the recorded query |
| Direct pack | 2,000 calls; 0 allocations; 7,696 µs total; scratch capacity stable |
| Allocation controls | Positive: 1 call detected; free control: 0 calls |
| Warm query scratch | Stable after warm-up |

These are local microbenchmarks, not Phoenix serving latencies. The full path inherits tokenization and alias-parsing allocations; only direct packing and telemetry collection were shown allocation-free in their measured scopes. The unchanged inherited GEN-02 source emits a dead-field compiler warning; no warning suppression or historical source edit was added.

## Engineering comparison on open Library material

The live Library read path confirmed the NEON S01 corpus, query file, and qrels as `DEV_OPEN`. The benchmark used the complete fixed set: 150 documents, 40 prior queries, 6,000 judgments, all eight query strata, 24 retrieved items, and a 32,768-byte whole-passage budget. No query or case was selected after observing an arm's output. The exact input digests are in the result artifact.

| System | Build ms | Estimated index bytes | Warm p50 / p95 µs | Relevant hit@10 | Macro recall@10 | nDCG@10 | Four complementary sets delivered |
|---|---:|---:|---:|---:|---:|---:|---:|
| SQLite FTS5 | 3.51 | 151,552 | 526.7 / 941.7 | 40/40 | 0.740 | 0.797 | 3/4 |
| Canonical Phoenix QPS V2.01 | 2.18 | 281,276 | 7.7 / 21.9 | 37/40 | 0.597 | 0.696 | 3/4 |
| GEN POOLED | 6.63 | 297,343 | 15.9 / 46.1 | 37/40 | 0.594 | 0.694 | 3/4 |
| GEN | 8.05 | 301,999 | 18.6 / 45.7 | 37/40 | 0.594 | 0.694 | 3/4 |

The FTS5 row uses a simple Unicode-tokenized OR-prefix query and weighted BM25F over title/body; it is a transparent reference, not a tuning of FTS5. QPS uses the frozen title/body field settings and default V2.01 scoring with the existing 128-group/256-candidate bounds. GEN uses frozen POOLED and GEN profiles. All systems used the same source representation and retrieval/delivery limits. Index bytes are each system's index estimate (SQLite page count for FTS5), not peak process memory. The warm timing sample is only 40 queries.

All four systems replayed deterministically. All returned passages fit the 32-KiB budget: the largest delivered text packet was 13,763 bytes. No system lost an item to byte packing in this fixture. QPS/POOLED/GEN each had one empty returned menu; their three misses at hit@10 are therefore not evidence of context-packing loss. The explicit Q37 multi-part witness was incomplete in every arm, while Q38–Q40 were complete in every arm. The other 36 questions do not have independently adjudicated minimal complete witness sets in this artifact, so their hit/recall measures are not complete-answer rates.

FTS5's higher recall is accompanied by 259 unrelated top-10 pairs out of 400; canonical QPS had 160, GEN POOLED 161, GEN 161. Conversely, the lexical QPS/GEN systems were much faster on this small set. This is an exposed, previously labeled development corpus, and the tokenization/scoring methods differ. These numbers are a useful wiring and tradeoff diagnostic only, not a product winner or generalization claim.

## Hybrid comparison and remaining measurement limits

The current 3-way hybrid Library endpoint works, but its request contract has no corpus or artifact scope. Its separate smoke result searched the global Library generation (530 generation documents / 6,815 spans against 8,944 SQLite documents), returning five spans; the warm end-to-end result was about 587 ms. That corpus and query space are not matched to the 150-document S01 corpus, so the result is deliberately excluded from the table. No protected or sealed material was opened.

The open S01 set contains no separately adjudicated corpus-absent task partition and does not support a clean revision-handling scorecard. The prior qrels are exposed; no independent new benchmark set was created during this pass. Track II and LAMPlight integration remain out of scope for this candidate; `INTEGRATION.md` specifies the optional adapter boundary and warns against treating telemetry as evidence sufficiency.

## Verification and containment

- `cargo test --no-fail-fast`: 9 unit tests passed; the six-profile historical comparison passed 7,200/7,200 candidate score/order, menu, packed IDs, completion, byte/token use, and stale/foil accounting checks; doc tests passed.
- Release binaries built successfully after the API changes.
- Profile output parity tests cover telemetry off, scalar telemetry, and bounded traces. Allocation-positive and allocation-free controls passed.
- Original GEN-02/03 source files, V01/V02 scientific reports, inputs, and results were not edited. Canonical QPS and Phoenix production code were not modified by this flight.
- This machine has no `G:` drive. The crate's existing `target` directory is a junction to `D:\phoenix-target-overgraph\gen-engine`; no drive mapping or target junction was changed.
- The connected Library tools in this session are read-only, with no Worker registration operation exposed. The artifacts below are local; Library write registration is pending the existing authorized Worker route, not a Custody grant. No credential was inspected or created.

## Artifact index

- Crate/API: `README.md`, `INTEGRATION.md`, `SOURCE_LINEAGE.md`, `src/`.
- Stage-0 result: `results/ARMORFORGE_STAGE0_M05_M01_DIAGNOSTIC_V02.json`.
- Telemetry result: `results/ARMORFORGE_TELEMETRY_BENCH_V05.json`.
- Open-corpus result: `results/ARMORFORGE_OPEN_LIBRARY_BENCH_V01.json`.
- Build/test outcome: this report plus the final artifact index JSON.

Exact SHA-256 bindings are recorded in `results/ARMORFORGE_ARTIFACT_INDEX_V01.json`. This engineering candidate is not promoted, qualified for production, or integrated into Phoenix.
