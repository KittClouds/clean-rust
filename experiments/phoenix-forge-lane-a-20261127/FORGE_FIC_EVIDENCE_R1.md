# Phoenix Forge · Reactive semantic compiler · Evidence for review R1

**Status:** stopped at the shadow-producer readiness boundary, as the Owner GO
instructs. FIC-01 through FIC-04 qualified. FIC-05 shadow comparison complete:
the two producers' protocols are compatible.

**Boundaries kept:**
- No production migration.
- Production bridge and published IDs unchanged.
- No operational-graph or Library writes.
- Enoch was the only corpus.
- Every receipt is metadata-only; no source text, mentions, payloads or graphs
  were persisted.

All runs used:
- the pinned CPU reference: GLiNER 2.5 FP32, ONNX Runtime 1.30 CPU, 2 workers × 4 threads;
- frozen B08 as the parity anchor: fingerprint `e243fc22…91e1e`.

Code is in `forge-core/` (standalone crate; not part of any production
workspace).

## Evidence

| Step | Receipt | SHA-256 | Result |
|---|---|---|---|
| Design | `FORGE_INCREMENTAL_COMPILER_DESIGN_R1.md` | `f0b1275a…03be55` | Design |
| FIC-01 | `receipts/forge-fic01-ner-foundation-r1.json` | `d4845b8c…71e37` | PASS |
| FIC-02/03a | `receipts/forge-fic02-fic03a-identity-reactive-r1.json` | `df86faf4…20d6b` | **FAIL**, kept. Defect: identity layer dropped multi-line mentions |
| FIC-02/03a | `receipts/forge-fic02-fic03a-identity-reactive-r2.json` | `648ce118…26ad4` | PASS after fix and regression test |
| FIC-03 G-S | `receipts/forge-fic03-substrate-separability-r1.json` | `cf6f11f8…60752` | Measured: not separable |
| FIC-04 | `receipts/forge-fic04-correctness-r1.json` | `4e3672c0…8a584` | PASS |
| FIC-05 | `receipts/forge-fic05-shadow-r1.json` | `72fc20e3…8430` | Complete, kept. Continuity metric was mis-keyed |
| FIC-05 | `receipts/forge-fic05-shadow-r2.json` | `f249fe6c…11325` | Complete; protocols compatible |

`forge-producer.exe` SHA-256 for the FIC-05 runs: `5e461404…cdb4`.

There are 17 model-free unit tests, covering keys, segmentation, reconciliation
and the multi-line regression.

## FIC-01 · Incremental NER foundation: PASS

**Keys.** Cache lookup no longer uses region position. Each compute key is a
hash of the region bytes plus a dependency digest that covers:
- model manifest, tokenizer and ONNX Runtime binary/version;
- execution provider, precision and intra-op threads;
- window batch size (=1), window segmentation and merge, and the extractor
  source hash;
- labels, window size and overlap, and threshold bits;
- region segmentation.

Computation identity (key) is separate from instance identity (content
fingerprint plus occurrence rank).

**Results:**
- A cold build through the new keys reproduces B08 exactly: 4,427 mentions.
- Every scenario is bit-identical to an independent clean rebuild (no cache,
  opposite scheduling order), using a stricter fingerprint than B08 that also
  covers word coordinates, query id and logit bits.
- Each scenario recomputed exactly the regions with new content:

| Scenario | Regions recomputed (expected) | Windows run / total |
|---|---|---|
| Unchanged | 0 (0) | 0/236 |
| Character edit | 1 (1) | 2/236 |
| Line insertion | 1 (1) | 10/236 |
| New chapter | 1 (1) | 6/242 |
| Duplicate chapter | 0 (0) | 0/239 |
| Deletion | 0 (0) | 0/227 |
| Move | 0 (0) | 0/236 |
| Split | 2 (2) | 2/235 |
| Merge | 1 (1) | 16/236 |

- **Duplicate content on an empty cache:** 27 instances, 26 computations; the
  copy is served from the original's computation.
- **Dependency invalidation:** each of 7 dependency changes invalidates all 26
  regions. These are key-derivation probes; FIC-04 also executes two of them.
- **Numerical execution:** 1×2, 1×4 and 1×8 thread shapes were bit-identical to
  2×4 on the probed regions. The thread count stays in the key anyway.
- **Batch shape:** fixed at 1 on the CPU reference path by construction. CUDA
  batching remains a separate, unqualified candidate.

## FIC-02 · Persistent identity and revision management: PASS (r2)

**Separate identity layers:**
- document;
- revision: H(document, parent revision, bytes);
- region (born once, carried by correspondence);
- region content fingerprint (selects computations, never names a region);
- mention (carried when label, surface and corresponding position survive);
- candidate entity key: H(document, label, normalised surface). This groups
  candidates; it is not entity resolution;
- absolute coordinates, recomputed per revision and never part of an ID.

**Reconciliation order:**
1. Exact content. Duplicates are disambiguated by neighbour agreement.
2. Line-set similarity (edits).
3. Split: the child with the largest share inherits the ID.
4. Merge: the parent with the largest share passes on its ID.
5. Equal shares are broken by position and counted.
6. Unresolvable cases are reported as `ambiguous_new`; continuity is never
   forced.

**Ten-revision chain on Enoch.** Every revision passed its declared identity
expectation, and all mentions in exact regions were carried:
- edits: 25 exact + 1 edited, no region born;
- move and deletion: all exact, no IDs born;
- duplicate: original keeps its ID, copy born as `duplicate_new`;
- split: inherit + child, one tie broken by position (reported);
- merge: inherit, one absorbed;
- new chapter: born;
- relocation of the duplicated chapter with no neighbour evidence: **reported
  ambiguous with 2 candidates**, new ID born;
- dictionary-only change: identity unchanged.

**History-free rebuild of the final revision:** identical content, but 15
region IDs differ from history. This is by design; continuity is tested
separately from parity.

**r1 failure, kept on record.** Mentions spanning a line break were reborn in
every revision, about 100 per revision, even when the text was unchanged. The
fix requires every line a mention touches to be preserved with one common
offset. A regression test was added.

## FIC-03 · Integrated reactive compilation

**FIC-03a: measured baseline** (cached NER + identity + full downstream
reconstruction). The 1.3 s estimate is **not** accepted as general.

| Revision | Edit latency |
|---|---|
| Move / delete / duplicate / dictionary change / relocation | 0.64–0.82 s |
| Character edit | 1.69 s |
| Split | 1.16 s |
| Merge | 2.92 s |
| New chapter | 5.00 s |
| Line insertion in a large chapter | 5.74 s |

- **Downstream full reconstruction: 640–860 ms.**
  - substrate about 180 ms;
  - Dynamic Chunking about 170 ms;
  - graph about 105 ms;
  - ALEX about 33 ms;
  - binding about 12 ms.
- Identity reconciliation costs 15–21 ms.
- **NER remains the dominant cost for in-chapter edits.** An edit shifts every
  later 384-word window in its chapter.

**Stage decision (measure first).** The structural substrate is **not
region-separable**. Per-heading segmentation changes 63–76 of 821 chunks and
12–27 sentences, because the chunker packs across chapter boundaries.
Per-segment compute is also no cheaper (264 ms vs 246 ms). Full reconstruction
is retained for the substrate, Dynamic Chunking and the graph. Making them
incremental would require a chunking-policy change, which is a semantic
decision (D-3 below), not a cache optimisation.

**Non-local dependencies, measured in FIC-04.** These changes outside the
edited byte window are legitimate propagation, not unnecessary recomputation:
- mentions in the same 384-word window: 54–202;
- same-surface edges that chain across chapters: up to 29;
- chunks repacked: 1–20;
- a few meaning frames: 0–4.

## FIC-04 · Correctness qualification: PASS (12/12)

For every scenario the incremental path equals the independent clean rebuild:
NER, ALEX hits, substrate, mention binding, meaning frames, graph, and all
counts. Zero graph invariant failures.

**Scenarios:**
- unchanged;
- character edit and paragraph edit;
- chapter insertion, deletion and move;
- duplicate content;
- region split and merge;
- cross-region reference;
- dictionary change (0 NER computations; downstream rebuilt);
- threshold change (all 26 regions recompute).

**Interrupted execution and recovery:**
- the pass was interrupted after 5 completed regions, and nothing was published;
- the 5 completed computations were committed and reused;
- recovery computed the remaining 21;
- 4 stale in-flight completions were discarded;
- the recovered output equals B08.

Process-crash recovery is a clean rebuild, because the cache is transient by
policy.

## FIC-05 · Shadow producer: protocols compatible

`forge-producer` (separately versioned, `forge-producer/fic05-v1`) speaks the
current resident protocol (`serve` / READY with 7 fields / ANALYZE / DONE /
SHUTDOWN → BYE).

**Output:**
- the same three contract artifacts, all passing the contract's own validation
  and preliminary coordinator checks;
- NLI is declared as not run, with zero candidates;
- no promotion; canonical bindings `NotRun`.

**Comparison method.** Both producers ran as separate processes started by the
harness. The running apps were not touched. Transient artifacts were deleted
after each comparison.

| | Current producer | Forge |
|---|---|---|
| Mentions / entities (pristine) | 976 / 183 | 4,427 / 1,375 |
| Mention-span Jaccard | 0.139 (643 shared) | — |
| Structural substrate | identical in every revision | — |
| Cold analysis | 17.0 s | 101.1 s |
| Edits (R1–R4) | 10.9–11.9 s | 0.35–6.2 s |
| Entity IDs kept across a text edit | 0 of 183 | 1,374–1,375 of 1,375 |
| Mention-ID continuity outside the edit | 1000‰ | 999–1000‰ |
| Peak working set | 1.17 GB | 2.50 GB |

Notes on the comparison:
- **Current producer's mention IDs** are positional, so they hold only while
  nothing before them shifts. Its entity IDs embed the document content hash.
- **Coverage difference** reflects the different extraction policies
  (full-coverage versus the 20-window budget). It is not a correctness verdict.
- **r1 of the shadow keyed continuity by span alone.** Spans with several labels
  collided and understated Forge continuity at 96.7%. r2 keys by span plus kind.

## Decisions and open items for the owner

- **D-1 — Promote to app shadow?** Should Forge run as a shadow inside the
  sandbox app, beside the bridge, writing diff receipts only? That would need a
  shell-side dual-producer hook and a sandbox rebuild. Not done: it touches the
  shared phoenix-native tree.
- **D-2 — Semantic qualification (package A) is still required.** It must happen
  before any authority claim about Forge's extra mentions. Self-agreement and
  coverage are not quality.
- **D-3 — In-chapter edit latency (1.5–6 s) is bounded by fixed-stride windows.**
  The way forward is content-anchored windowing, so that both clean and
  incremental paths realign after an insertion. That changes NER output versus
  B08 and needs its own semantic qualification. The same decision applies to
  chunking.
- **D-4 — Cold start (about 100 s) remains a separate research objective.**
  CUDA stays unqualified.
- **D-5 — NLI is not run by Forge.** Should Forge reuse the Phoenix NLI stage
  through an interface, or leave identity/alias evidence to a later resolution
  stage?
- **Library registration is pending.** The Library's write route needs the
  owner's or Chief Kammi's credentials. Run
  `scripts/Register-ForgeFicEvidence.ps1` (dry run by default; `-Register` to
  write). It registers only the metadata files listed above.
- **KESTREL:** no dependency was added. The future extractor interface is the
  `ModelPool` / `NerJob` boundary plus a dependency contract, per the design
  document.
