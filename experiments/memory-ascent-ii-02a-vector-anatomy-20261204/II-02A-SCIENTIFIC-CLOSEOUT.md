# Memory Ascent II-02A · Scientific Closeout

**Directive:** `MEMORY-ASCENT-II-02A-V01`  
**Final measurement:** `II-02A-DEV-V03`  
**Disposition:** `II_02A_VECTOR_ANATOMY_COMPLETE__READY_FOR_PERSISTENT_GEOMETRY`

## Decision

The current TurboQuant implementation is sufficiently understood to design a bounded persistent-geometry comparison. It provides real packed-byte search, a verified read-only mmap open path, deterministic transforms, AVX2 scoring, optional Rayon dispatch, exact candidate reranking, compact sidecars and reproducible reopen behavior. The investigation did not find a reason to replace the numerical kernel or reopen database selection.

The measured behavior is promising at 4,096 × 768 but population-dependent. In the eight 4,096-row cases (four geometries × two bit widths; 32 queries per case), all 128 exact top-1 rows per bit width were in the quantized top-64. After excluding queries whose independent exact `f64` top-1 margin was at most `1e-6`, top-1 ordering agreement was 86/95 (90.5%) for 2-bit and 94/95 (98.9%) for 4-bit. Exact reranking recovered the f64 top-1 for all 95/95 unambiguous queries in both lanes and matched the crate's exact `f32` full-scan top-1 for 128/128 queries. Top-10 recall inside top-64 was 98.83% for 2-bit and 100% for 4-bit; after exact rerank it was unchanged at 98.83% and 100%.

At 256 rows, exact search was faster than quantized search in this probe. At 4,096 rows, average-of-case p50s favored quantized search: about 186 µs (2-bit) and 290 µs (4-bit), versus about 351 µs exact. Exact reranking of 64 candidates to 10 averaged about 8–9 µs. These are descriptive timings from 32 queries and three repeats per query, not a performance qualification. The 4-bit anisotropic p95 was noisier than its exact comparator. No speed threshold was set; such variation is not a failure.

The sidecar was 15.05× smaller than the raw `f32` vector slab at 2-bit and 7.76× at 4-bit, including IDs and scales in the sidecar. The exact page is separate; combined page-plus-sidecar was 13,812,608 bytes (2-bit) or 14,599,040 bytes (4-bit) at 4,096 × 768. These are file-size observations for the synthetic fixture, not a sizing guarantee for real embedding populations.

## Gate disposition

| Responsibility | Status | Evidence and limit |
|---|---|---|
| Source anatomy and dependency boundary | PASS | Local source reviewed and hashed; default kernel has no inference runtime. |
| Numerical probe | PASS, exploratory | 16 cases, 512 case-query evaluations across both bit widths; synthetic geometries only. |
| Artifact integrity and replay | PASS | Invalid inputs, wrong authority and corrupted codes rejected; 16/16 fresh-process outputs replayed. |
| Parent regression | PASS | TurboQuant crate: 20 substantive tests passed; 0 failed. |
| Experiment harness | PASS | 4/4 unit tests, formatting and warning-free scoped Clippy. |
| Lifecycle economics | PASS, bounded | 80 process snapshots and open/search timings; no production-scale or integrated-gateway measurement. |
| SQLite/Coordinate Foundry fit | PASS for design feasibility | BC1 passport/revision model can represent it; actual SQLite payload activation and publication were not exercised here. |
| Production semantic retrieval / promotion | NOT TESTED / NOT AUTHORIZED | Synthetic numerical fixture only; historical reviewed benchmarks remain separate and deployment-blocked. |

The Windows process counters sampled a maximum 15.18 MiB private usage and 22.34 MiB working set; lifetime process peaks were 15.95 MiB `PeakPagefileUsage` and 32.35 MiB peak working set. These counters include process-level allocations and mapped-page residency in different ways; they are not a heap-only or integrated gateway budget. Fresh-process replay opened exact pages at p50 7.30 ms / p95 15.20 ms and quantized artifacts at p50 0.67 ms / p95 2.09 ms. Each open includes validation and full-section hashing.

## Limitations retained

- Synthetic vectors do not test document embeddings, semantic relevance, production query distributions, or model quality.
- No 100K row retest, SQLite BLOB access, selective exact-row fetch, concurrent serving, gateway Job Object run, or power-loss claim was made.
- Existing `PHXEM001` and the float scale section in `PHXTQ001` do not establish a cross-endian format contract.
- Historical PHOENIX-HYBRID-01 benchmark reports are not replayed or recertified against today's source by this investigation. The frozen gate's production-query-traffic blocker remains.
- The corrected V03 supersedes V01/V02 measurements; both earlier attempts and their errata remain preserved.

## Handoff

Use V03 as the current local numerical and lifecycle reference. The smallest informative successor is a separately authorized persistent-geometry experiment that places immutable exact and quantized payloads in the BC1 SQLite substrate, binds them with a BC1-02-style passport, and compares owned packed activation with bounded exact candidate access. Keep one database authoritative, keep model inference outside the gateway, and report full validation, copy, search and retention costs. II-02A does not begin that successor.
