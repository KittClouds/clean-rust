# Temporal Reader a002 | CREDIT-LAW

Proposed research, HOLD. The structural reader repaired every observed Top-4 witness failure in this bounded experiment without changing a correct answer or witness. The experiment tests hand-written interventions on a known command language. It does not establish autonomous discovery of causes, unique causal identification or general repair safety.

## Custody and population

A001 and all four tiles are read-only. The reader, attention and Bolmo adapters were copied unchanged from a001. CHRONO-DELTA and CREDIT-LAW are imported from the frozen Odin packages. Outputs are in C:/orraea-odin-target/temporal-reader-a002. The original input is byte-identical to a001. Original cases are 192 streams, three tasks, four lengths through 128 KiB, 16 seeds and eight final questions per stream. The challenge contains 48 further streams from the same generator with four different seeds per cell. It tests transfer within the grammar only. The challenge generator and input were frozen before the repair code. The offline audit reads the Python dictionary interpreter's labels separately. No native reader loads answers.csv or a001 response files.

## Results

Each count is an arm-query pair, so the same underlying question occurs in multiple arms. Correct means the same value and exact causal write offset, or correct absence. Agreement on a value with the wrong witness is a failure.

| Original Top-4 reader | Correct before | Repaired | Correct changed |
|---|---:|---:|---:|
| A1 key-only attention | 960 | 576 | 0 |
| A2 bounded Walsh memory | 932 | 604 | 0 |
| A3 temporal attention | 1536 | 0 | 0 |
| A4 Bolmo temporal attention | 1536 | 0 | 0 |
| Shuffled checkpoint control | 637 | 899 | 0 |
| Total | 5601 | 2079 | 0 |

The five wrong A2 answers and 599 unnecessary abstentions were recovered. Shuffling caused 885 wrong values, 9 unnecessary abstentions and 5 matching values with incorrect witnesses. A1 had 571 wrong values plus 5 incorrect witnesses with matching values. All original predictions were checked against frozen A001 CSVs at K=1,4,8. A0 is the frozen interpreter baseline, independently checked through the visible-stream monitor and Python truth. It is not counted as a repaired arm.

Challenge Top-4 repaired 536 failures and preserved 1384 correct decisions. Top-8 yielded the same totals. Top-1 preserved its cap. It left 512 history questions per original arm and 128 per challenge arm unanswered, with no wrong value after repair. The wider result uses a separate K=4 evaluation. No extra read was added to the strict Top-1 response.

Two injected controls are separate from the totals. Reversing recency while retaining key and scope eligibility caused 1302 original and 314 challenge Top-4 failures. Clearing even key bits in patch masks caused 770 original and 204 challenge failures. All were repaired. This tests key coverage inside a patch index, not arbitrary boundary corruption. The original A4 had no observed segmentation failures.

## How to interpret attribution

1. Inspect only observable structures and bytes. A chronological per-key index rebuilds typed context from the visible motion and scope commands. Missing context and shuffled anchors share a repair family. The trace records whether nonzero stored anchors were observed. That distinction is not universally identifiable.
2. Test an intervention only on a compatible representation. Context repair rebinds write anchors and uses a per-key traversal. Memory repair checks for an actual tag collision on the closest binding, then replays the affected key into a private temporary Walsh matrix. Mask repair reconstructs only the queried key bit using a private descriptor copy. Rank repair restores descending recency under normal key and context eligibility.
3. In the primary structural run the selector sees neither the output of the reference interpreter nor the fault label. A trial earns a binary vote if the structural intervention changes the proposed value or witness. The CREDIT-LAW integer Shapley kernel scores these votes against one unit of requested change. Its five factorial scale is 120. One successful intervention gets 120. Multiple supported alternatives are contested, none remain unchanged. Exhaustive synthetic tests exercise all 32 vote masks, including unresolved and ambiguous cases. Top-1 history exhaustion is a separate hard constraint. It is not a Shapley vote.
4. This credit game is a narrow selection rule. Hand-coded structural checks supply most of the causal information, and a unique vote could also be selected directly. The experiment does not show that Shapley is necessary. The candidate change criterion can fail on unknown faults, compound damage or a corrupt source. The structural path never commits to shared state. The repairs are local to the response and do not restore persistent storage.
5. The monitored comparison recomputes contract validity by replaying visible commands or by caching a direct table. Both produced identical decisions. The monitor can itself answer the questions, so its outcome is a diagnostic control. The monitored CSV's expanded columns are alternative proposals, not admissible Top-1 repairs. In particular its ranking injection may also be removed in the expanded trial. Use the structural path's separate Top-4 observations for budget comparisons.
6. The offline holdout audit uses CREDIT-LAW holdout_repair_certified_v2 with two identity projections over original and repaired error counts per stream. Each odd seed is on the validation side. The five affected modes passed in each population. Both healthy modes declined a change and no reverse repair passed. This is retrospective evaluation and never feeds the reader. The Python verifier independently checks held-out counts, positive wins, native credit via permutation enumeration and zero collateral damage.

## Economics

All timing windows failed the 15% gate. CPU utilization approached saturation. Treat latency and throughput as diagnostics only. At 128 KiB on the original cohort, paired memory construction fell from 44.169 ms median to 0.362 ms. The median within-stream ratio was 117.8x. Across 240 streams the optimized build matched the entire final Walsh matrix, including the imaginary part and metadata, plus temporal state, stack, raw responses and repaired responses. It folds overwrites in 16 tagged lane registers and issues a single rank-16 update at end of stream. It is unsuitable for reads interleaved with writes. Rank-16 construction and the original were counterbalanced in each pair.

For the original 128 KiB streams the optimized memory path took 0.695 ms median for construction, index, eight Top-4 queries and repair, about 12,190 queries/s from aggregate time. The direct table control took 0.189 ms median in a separate run. Retain direct lookup for this small grammar when the only requirement is the answer. Rebuilding provenance can cost more than solving the query. The maximum sampled working set of the optimized original-data process was 5,222,400 bytes. Per-mode estimates in report.json cover allocated reader structures and arrays, excluding input, transient stack copies, runtime and file I/O. Do not add per-query repetitions of a stream construction metric.

## Evidence and reproduction

Preserve the target directory before rerunning scripts. Copy frozen streams.bin into a fresh target. challenge.py creates the additional inputs exclusively. Run build.ps1, blind.ps1, python -B audit.py, race.ps1 and python -B verify_race.py, then seal.ps1. The monitored-source directory preserves the first harness. main-before-race.odin.txt preserves the pre-benchmark selector. The compiler uses native speed optimization, strict vet flags and bounds checks. CPU and sampled working sets are in usage*.json. Runtime scripts write fixed names.

- report.json contains mode, K, counts, timing distributions and capacity. Modes 1 through 5 are A1 through A4 and shuffle. 10 and 11 are ranking and mask injections. Code 0 is context, 1 eviction, 2 budget, 3 patch coverage, 4 ranking, 5 unchanged, 6 unresolved, 7 contested.
- failures.csv lists individual Top-4 failures and repaired witnesses. Native CSV layouts follow the print statements in main.odin, blind.odin and compact.odin. Native credit roots describe aggregate conservation and are not unique per-query identifiers.
- gate.csv contains stream count, mode, old and new odd-seed error counts and admission. race-report.json contains construction medians, paired ratios and repaired throughput by length. The logs and raw outputs remain available.
