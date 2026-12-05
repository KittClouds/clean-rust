# Phoenix R05 Shortrun component probe

**Run identity:** `phoenix-shortrun-components-r05-20261205`  
**Disposition:** Completed, bounded local performance probe  
**Application source:** R05 commit `5d16cb29b64428ed6534463deeace2426c3bb335`

## Scope and method

The test used the exact `docs/shortrun.md` source with a fresh isolated workspace for each of three serialized runs. Each workspace received the R05 entity registry as read-only test input. The production `PhoenixKernel` analysis, NLI, scene-authority, compiler, and publisher path ran from the R05 source checkout. The foreground Phoenix window and its workspace were left untouched.

Each process warmed the configured bridge and models before timing the pipeline. The separate Alex probe used the same 86-entity registry, built the Alex lexicon seven times, then ran the R05 scene-authority label/alias, capitalization, and unique-resolution filter 21 times per run. Timings are medians and p95s of those samples. Three run-level observations are reported as median and range; they are not a large benchmark sample.

The source pin is 159,398 bytes, 2,093 lines, and 26,182 whitespace-delimited words. SHA-256: `46e0435a6946baa60b00ba15ea30d222e78c04078cab02095477695bdb3fa7e3`. The committed document BLAKE3 was identical in all three runs: `d840ad2fde76a4985bb56eab9b38aefd696557e8e4eb8325355eaa77264dca38`.

## Timing results

| Stage | Median | Range across 3 runs |
|---|---:|---:|
| Structural chunker | 94.2 ms | 85.0–94.7 ms |
| Dynamic NER | 2,738.4 ms | 2,571.3–2,827.2 ms |
| NLI adjudication | 1,096.5 ms | 1,015.8–2,073.2 ms |
| Scene compiler | 7.9 ms | 7.8–10.0 ms |
| Publisher | 82.7 ms | 78.0–90.0 ms |
| Full kernel pipeline | 4,333.4 ms | 3,983.3–5,192.5 ms |
| Model/bridge warm-up wall time | 5,220.1 ms | 5,065.8–8,067.2 ms |

The model warm-up is outside the pipeline timing. NLI warm-up was also outside the measured adjudication stage; the receipt reported zero NLI load time during each already-warmed run. NLI time varied substantially and accounts for much of the end-to-end spread.

## Dynamic chunking

All three structural receipts had the same shape:

- 2,361 sentences and 394 sentence-aligned chunks.
- Chunk size: 466 source bytes at p50; 502 bytes at p95; 117–512 byte range.
- Sentences per chunk: p50 7, p95 12, range 2–15.
- Tokens per chunk: p50 79, p95 89, range 17–96.
- The chunk membership ranges counted 2,833 sentence memberships, reflecting overlap. Across ranges, 20,598 source bytes were counted again and 112 bytes were not covered by a chunk range.

The bridge separately emitted 20 Dynamic NER inference windows per run (60 total). Their per-window inference latency was 115.7 ms median and 268.0 ms p95, with a 77.7–314.3 ms range. The 20 model windows are a different unit from the 394 structural chunks. Across each run, the bridge logged 136 window spans; those are raw window counters, not the final mention count.

## Dynamic NER, Alex, and graph outputs

| Metric | Result per run |
|---|---:|
| Dynamic NER entities | 86 |
| Dynamic NER mentions | 1,115 |
| NER routes / packets / chunk hints | 20 / 3,132 / 2,921 |
| NER known-surface count | 0 |
| Alex registry entities / lexicon surfaces | 86 / 100 |
| Alex lexicon build | Per-run median 0.544–0.633 ms (median of run medians 0.589 ms); per-run p95 0.645–0.868 ms |
| Alex scan plus native filter | Per-run median 1.507–1.701 ms (median of run medians 1.639 ms); per-run p95 1.591–2.147 ms |
| Alex raw hits / capitalized explicit label-or-alias hits | 1,364 / 1,293 |
| Alex unique resolved mentions / distinct entities hit | 1,158 / 55 |
| Ambiguous Alex hits | 136 |
| Scene-authority verified mentions | 1,115 |
| Scene graph | 5,497 nodes, 6,855 edges |
| NLI | 59 candidates, 59 adjudications, 0 promotions |

The `known_count=0` bridge counter is consistent with Alex and Dynamic NER being separate paths in this run. The 1,158 direct Alex hits and 1,115 scene-authority mentions differ by 43 because the downstream path applies additional overlap and evidence rules; this difference is not an accuracy or error count.

## Interpretation and limits

Dynamic NER dominates local model-stage runtime. Structural chunking and Alex registry matching are comparatively small costs on this document. The observed chunk geometry is tightly centered around roughly 0.5 KB while respecting sentence boundaries and overlap. Output counts and chunk geometry were stable across the three runs.

This probe did not have adjudicated mention labels, so it makes no precision, recall, or correctness claim. It measured the native pipeline, not the UI rendering path. The Kammi Library read-only backend was not called by the tested analysis path; no Library data was read or written during execution. Process-tree peak memory and physical disk I/O were not measured. Three timing runs are useful engineering observations, not a qualification benchmark.

The three successful isolated workspaces retained 64,160,305 bytes total (about 61.2 MiB), roughly 21.4 MB each. This is local diagnostic output, not a production storage estimate.

## Artifacts

- `run-results.json` contains per-run measurements, provenance, and the failure record.
- `failure-ledger.md` records the one harness-only failed attempt.
- `receipts/` contains the raw successful and structural-inspection logs.
- `artifacts/` contains immutable copies of the measured probe executables.
- Scratch workspaces and the raw run logs remain under `C:\phoenix-data\phoenix-shortrun-component-probe-20261205\`.
