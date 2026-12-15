# Phoenix Forge · Enoch runner bottleneck model

## Frozen workload

`THE COMPLETE Enoch.txt` is the only natural-corpus input: 329,220 bytes, 71,340 model words, SHA-256 `1fc90eda440053332599a1c88b4f89fae3174a4ded2129b2a3524e59019e40df`. B02 uses 384-word windows with 64-word overlap, 237 windows, seven fixed labels, threshold 0.5, GLiNER 2.5 FP32. The B02 source-backed CPU median is 107,306,136 µs and its repeated output has 4,420 mentions.

## Measured integrated-stage budget

B08 r3's first measured integrated run reports:

| Stage | Time | Share of total |
|---|---:|---:|
| GLiNER NER | 101,296,607 µs | 99.9748% |
| QPS build | 23,688 µs | 0.023% |
| Parse + structure | 1,841 µs | 0.002% |
| Other/unattributed | 3 µs | <0.001% |
| Total generation | 101,322,139 µs | 100% |

The table uses the trial's reported stage fields; percentages are computed from that same trial. Other B08 runs vary slightly. This makes inference execution the defensible next target. Further paragraph-planner, tokenizer, or QPS micro-optimization cannot materially improve this complete generation unless the NER stage changes.

## Ceiling status

The linked skill's model-serving formulas are for autoregressive decode/prefill and do not directly yield a GLiNER NER ceiling. A numeric NER ceiling is intentionally **not claimed yet**: it requires the pinned graph's executed operator/shape breakdown plus measured CPU/GPU compute and memory behavior. The immediate evidence is an empirical floor: 237 serial windows require roughly 107 s in the existing CPU runner (about 0.453 s/window including feature preparation and decoding). GPU placement and batched execution are hypotheses to measure, not assumed speedups.

The transferable part of the skill is its experimental discipline: model the bottleneck, vary one factor, bracket with controls, retain failed trials, sample real process memory, and require full-workload correctness before accepting a speed change. For Enoch, the useful performance unit is complete source-backed NER / generation latency and unchanged-window work avoided, not LLM tokens per second.

## Decision thresholds

- GPU registration and placement are demonstrated in isolated strict-provider trials. They do not qualify the output: the five-pair ORT 1.30 CUDA A/B receipt reports 7.329 s median on CUDA versus 87.465 s on its CPU arm (11.93×), but two identities differ in each direction and neither arm equals frozen B08. Matched-score max absolute delta is 0.002495 with zero threshold crossings. Treat the ratio as diagnostic only; investigate mismatched output identities before repeating broad timing.
- Window batching is not qualified. The one-pass-per-size CUDA scout produced 4,423 / 4,424 / 4,423 / 4,422 identities for batch sizes 1 / 2 / 4 / 8, with missing or extra identities at sizes 2, 4, and 8. Its single timings cannot rank candidates; output consistency is the blocker.
- Candidate performance samples use matched full-source work and alternate order. Keep raw per-trial metadata and report medians and paired differences; replicate any surprising win.
- A performance pass requires complete window coverage, valid UTF-8/source spans, unchanged mention identity for a lossless claim, finite scores, deterministic repeat output, and no hidden CPU-only fallback. If score values drift, report the distribution and boundary crossings separately.
- Machine correction: the current 2026-11-28 CPU pool/cache receipts directly observe an AMD Ryzen 7 5800X3D, 8 physical / 16 logical processors, 34,239,672,320 bytes total memory, Windows 11 Pro build 26300, Balanced power scheme. Neither run used a GPU. Earlier B02/B08 receipts do not bind this identity; the older 32-logical/RTX 3080 statement is unverified for those receipts and must not be inherited as their host metadata.

## Measured follow-on evidence (Complete Enoch only)

### Pool shape

Three interleaved pairs compared 2 workers × 4 ORT threads with 4 × 2, keeping eight inference threads total. The 4 × 2 candidate lost all three pairs. Median NER / end-to-end latency was 121.158 s / 129.323 s, versus 97.048 s / 102.609 s for 2 × 4; candidate/control ratios were 0.801 / 0.793. The higher worker count also increased memory in the trial receipts. Keep 2 × 4; more parallel workers do not imply better throughput on this host.

### CPU transient payload reuse

CPU R1 matched frozen B08 exactly: 4,427 mentions, 26 regions, 236 windows, fingerprint `e243fc22…91e1e`. All revision cases matched a clean full rebuild:

| Case | Recomputed | Avoided | Incremental time | Clean full rebuild | Finding |
|---|---:|---:|---:|---:|---|
| Unchanged revision | 0 / 236 windows | 236 | 0.752 ms | Not run for this fast path | Exact readback |
| One-region insertion | 2 / 236 | 234 | 0.762 s | 105.952 s | Exact; downstream byte and word coordinates rebased |
| One-region deletion | 3 / 236 | 233 | 1.429 s | 103.449 s | Exact |
| Threshold dependency change | 236 / 236 | 0 | 101.344 s | 103.847 s | Correct full invalidation |

The one-run edit timings are now followed by repeated qualification: three alternating cache-versus-clean pairs for a one-region insertion and three for a one-region deletion. Each candidate began from a clone of the same warmed baseline cache. All six candidates matched their paired clean rebuild exactly, repeated fingerprints were stable, and all six candidates were faster. Insertion recomputed 2/236 windows (234 avoided), with median 0.812 s incremental versus 103.319 s clean (127.26×). Deletion recomputed 3/236 (233 avoided), with median 1.273 s versus 99.816 s clean (78.38×). This qualifies these two single-region edit cases on the pinned, preloaded CPU session; it does not include parse, graph convergence, startup, multi-file behavior, or persistent cache lifecycle.

A separate six-pair alternating test qualifies the unchanged-revision NER hot path: each cached refresh hit all 26 regions and avoided all 236 windows; each beat its paired clean inference; all 12 outputs matched frozen B08. From raw samples, the conventional even-sample medians are 0.7435 ms cached and 100.6904 s clean, a 135,427.5× ratio. The 3% minimum and all-six-pairs gates passed. Cache, parsed products, edited revisions, and mention payloads were dropped before receipt write; only metadata was retained.

The original metadata receipt records the shared helper's upper middle order statistic for six samples. A separate metadata-only erratum calculates the conventional mean of the two central observations from its raw timing vectors; it changes no trial data and leaves the pass decision unchanged. The CPU receipt matches frozen B08, unlike the earlier CUDA cache receipt, which is only exact within its CUDA runtime and returns a different 4,423-mention fingerprint.

The cache result changes the practical optimization opportunity: unchanged refresh and small chapter edits can avoid most inference, while full rebuild and model/configuration changes remain dominated by the ~100 s NER path. The next measurement is integrated parse-to-generation latency with and without transient reuse, separating parse, inference, and graph assembly costs. Parsed Enoch data should not be retained before selecting the final winning run.

### Integrated evidence foundation

The F04–F06 R4 probe exactly reproduced frozen B08 NER and compiled ALEX/GLiNER evidence and Dynamic Chunking into a transient invariant-checked graph in five exactly repeatable trials: 5,656 atoms, 7,948 bundles, 37,947 evidence anchors, 3,126 weak same-surface projections, zero invariant failures. It produced zero semantic facts, zero roles, and zero semantic relationships by design. These are integration counts, not semantic accuracy. All generated data was transient and only metadata was retained.
