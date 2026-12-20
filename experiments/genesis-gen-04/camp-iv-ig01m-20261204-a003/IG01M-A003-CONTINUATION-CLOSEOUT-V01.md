# GENESIS Camp IV IG-01M A003 — Operational-Flexibility Continuation Closeout

**Disposition:** `CLOSED_WITH_QUALIFICATION_GAPS`  
**Scientific class:** developmental only  
**Authority:** Owner GO · A003 Operational Flexibility Amendment  
**Record time:** 2026-12-04 20:49:11 UTC

## Executive result

The A003 continuation used the owner-authorized D: output/temp location while retaining G: for the bounded build target and Cargo home. The original capacity-stop receipt, all preceding attempts, and the append-only resource ledger remain intact. No protected artifact, frozen parent, or scientific representation was modified; no capacity was reclaimed.

The original 36-query LONGPROSE P2 workload completed exactly once. Its native trace independently reconciled **3,923/3,923** access events and matched all **36/36** historical R0 result projections and **36/36** historical P2 projections, including position-work counters. An offline replay then found substantial modeled navigation savings for both restart checkpoints and query-local reuse.

This is not a global IG-01M qualification pass. The full SCALE P1 and P2 comparisons exited 1 without complete comparison reports; the current matched P1/P2 allocator screen is therefore unavailable. The P1 golden suite was not run. Expanded current-source entropy-refusal and persistence-defect coverage also remains incomplete. Those gaps are preserved, not inferred away.

## Scoped findings

| Responsibility | Disposition | Evidence and boundary |
|---|---|---|
| Source and lineage | Bound for the successful M5 build | The M5 executable reports source-tree SHA-256 `411d4f5e…7c7bfe5a`, 44 compiled source files, manifest SHA-256 `0766ffcc…3a1ae539`, and lock SHA-256 `d5b9e168…0aabd75a`. Prior 42-parent/13-kernel audit is inherited. |
| M-QC | Partial | R0/P1/P2 feature configurations compiled during the actual full-scale commands; P1/P2 then failed in comparison execution. M5 replay compiled and ran. This does not qualify every allocator, persistence, refusal, and historical-verifier target. |
| M-QS | Partial | Three 8-document R0/P1/P2 comparisons passed. R0 and P2 golden suites passed 7,120 checks each; P1 golden was not run. The earlier 12-control receipt remains valid only for its pinned source/configuration. |
| M1 postings/numerics | R0 only | The 100K mixed seed-102 R0 build retained 249,740,044 engine bytes; modeled component capacity reconciled to within 88 bytes. Full P1/P2 comparisons did not publish. |
| M2 occurrence/stream geometry | Scoped | R0 occurrence/posting sidecars were produced. The 101-passage P2 LONGPROSE geometry had 505 blocks, 45,289 headers, and valid boundary/key/payload/occurrence invariants for this replay. Cross-layout full-scale equality is not established. |
| M3 LONGPROSE | Pass for the frozen P2 workload | 36 queries, 3,923 events, 314,562 header visits, 638,414 header bytes, 59,560 payload bytes, 3,923 materialized spans, 21,288 occurrences. Independent baseline replay matched every event; no parent events occurred, so inclusive and exclusive counters coincide. Per-event allocator-call counts were not recorded. |
| M4 allocator/lifecycle | R0 only | R0 construction, census, retained, and post-drop observations are recorded. No compatible current P1/P2 retained-allocation comparison exists. |
| M5 offline replay | Pass as an offline model | Baseline and historical projections matched. Restart intervals 8/16/32 and query-local cache preserve replay semantics. Modeled costs are not implementation measurements. |
| M-QA acceptance | Incomplete, fail-closed | M3 has scoped acceptance. Whole-instrument acceptance is not established because required cross-layout, P1 golden, and current-source defect/refusal coverage is incomplete. |

## M1 R0 anatomy

The R0 SCALE100K mixed seed-102 report records 100,000 documents, 5,894,854 logical postings, 5,978,134 serialized posting records (99,937,567 bytes), and 5,894,854 occurrence records (92,026,074 bytes). The term sidecar is 38,164,280 bytes. The report records 36,078,826 construction allocation calls requesting 3,105,215,525 bytes; the census made 653,787 calls requesting 199,886,705 bytes, with a net live delta of 1,762 bytes. Engine-drop live delta was 30,379 bytes.

Modeled component capacities total 249,739,956 bytes versus 249,740,044 measured engine-live bytes, leaving an 88-byte residual. Modeled component lengths total 197,079,844 bytes; the engine-live minus modeled-length residual is 52,660,200 bytes. These are R0-only measurements, not evidence that capacity should be reclaimed; reclamation remained excluded.

## M3 and M5 access findings

The trace’s native total is 314,562 header visits over 3,923 materialized spans (**80.184 header visits/span**). The one-pass trace’s source binding is `d70be590…d146595d`; corrected frozen query hash `cfcdd249…d708218c` follows the preserved A001 source-pin erratum.

The independent offline replay decoded P2 stream headers, checked complete restart state, replayed each request, and matched all 3,923 observed outcomes/counters. The restart models report:

| Checkpoint interval | Modeled visits | Reduction | Checkpoints | Modeled metadata | Key comparisons |
|---:|---:|---:|---:|---:|---:|
| 8 spans | 17,218 | 94.53% | 5,836 | 221,184 B | 19,937 |
| 16 spans | 32,338 | 89.72% | 3,025 | 117,177 B | 16,274 |
| 32 spans | 59,490 | 81.09% | 1,639 | 65,895 B | 12,800 |

Query-local reuse models 136,400 visits, recovering 178,162 (**56.64%**) of baseline visits, with 109,567 bytes peak modeled scratch against the 1 MiB ceiling and zero budget fallbacks. The exact operation/outcome/payload replay matches 3,923/3,923. Its structure widths and memory use are modeled logical bytes; allocator/table overhead and latency were not measured.

Therefore `P2-M = SUPPORTED_FOR_TREATMENT_PROPOSAL` within this exposed trace only. No treatment was implemented or timed. `P2-R = UNEVALUABLE_FROM_AVAILABLE_EVIDENCE`: its structural replay thresholds pass, but the required compatible current P1/P2 memory screen is missing. No latency or Pareto-superiority claim follows.

## Preserved failures and deviations

- SCALE P1 and P2 full comparisons each exited 1 after 85.184 s and 87.029 s. Neither produced a complete comparison report; the exact failure cause is unresolved. Do not interpret these as representation mismatches.
- The first LONGPROSE adapter attempt stopped at the malformed query pin before issuing query invocations. The corrected r02 trace completed the frozen 36-query workload once.
- M5 replay compile attempts r01–r04 failed on diagnostic-adapter compile defects. The errors were repaired only in the isolated A003 adapter; successful r05 preserved the final report. All attempts remain in the append-only ledger.
- Golden: an initial invocation failed and remains recorded; R0 and P2 subsequently passed 7,120 checks each. P1 was not run.
- The preflight’s six remaining check/test/verifier slots were consumed by the three 8-document comparisons and golden attempts. No additional check/test/verifier launch was made after those slots were consumed.

## Resource and preservation receipt

The append-only ledger has 50 supervised command records and ends at 1,730.020293 seconds of the 5,400-second cumulative limit. Maximum process-group commit was 634,544,128 bytes of 4 GiB. Peak sampled disk growth was 5,385,679,641 bytes, below the 5,905,580,032-byte early-stop threshold; final supervised output was 232,237,460 bytes, below the 943,718,400-byte output threshold. No resource stop fired. Sampled stops remain early-stop safeguards, not hard quotas.

Three verified temporary junction objects created during the earlier path repair were removed; their targets were verified to remain present. No protected data or another expedition’s storage was removed. The D: result originals remain in place; metadata and local copies of the R0 report, M3 trace, and M5 report are indexed in `observations/continuation-v01/`.

## Scientific gate disposition

- **IV-G0:** `PASS_BOUNDED_FOUNDATION_AND_REFERENCE_INTEGRITY` within inherited and reverified bindings.
- **IV-G1:** partial; R0 SCALE and P2 LONGPROSE anatomy are qualified only in their stated scopes.
- **IV-G2:** P2-M is supported for a separately authorized treatment proposal; P2-R is unevaluable. No treatment authorization is implied.
- **IV-G3:** proposals only. The current evidence supports a narrow query-local navigation hypothesis, but does not establish broad comparative representation economics. Document-identifier encoding, exact impact codebooks, unified incidence, shared occurrences, and reclamation remain future questions—not results or permissions.

The resumed A003 record is closed with its qualifications and failures explicit. The original A003 stop remains unchanged. No protected evaluation, frozen-parent edit, capacity reclamation, production integration, or representation treatment occurred.

## Machine-readable and source artifacts

- `receipts/IG01M-A003-CONTINUATION-RECEIPT-V01.json` — lineage, qualification matrix, scoped results, treatment triggers, and resource receipt.
- `receipts/IG01M-A003-CONTINUATION-ARTIFACT-INDEX-V01.json` — exact paths, sizes, and hashes for the D: outputs.
- `IG01M-A003-CONSOLIDATION-DIFF.txt` — append-only lineage and continuation delta.
- `observations/continuation-v01/` — metadata-only copies of the R0 report, M3 trace, and M5 replay report.

Library registration is a proposed research record with metadata-only retention, not verification, promotion, or treatment authority.
