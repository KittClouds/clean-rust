# Temporal Reader a001

Proposed research, HOLD. This isolated Odin harness tests whether observable context helps key retrieval on a small synthetic byte language. The strongest finding is that correct context separates same-key distractors. The grammar also permits a simpler exact table. Nothing here demonstrates learned memory, natural-language comprehension, a unique need for a particular tile, or a production speedup.

## Evidence

Under C:/orraea-odin-target/temporal-reader-a001 see report.json, population.json, answers.csv, streams.bin, usage.json, fixed-usage.json, arm*.csv, fixed*.csv, round1/ and MANIFEST.sha256. Preserve those outputs before reproducing. fixtures.py exclusively creates the frozen stream and oracle files in an empty target. Run build.ps1, control.ps1, python -B audit.py, then seal.ps1. The code uses Odin dev-2026-12 with native speed optimization, strict vet and bounds checks. No predecessor build scripts run. The first compile stopped on a reserved identifier. first.log preserves that diagnostic. Round 1 preserves the unguarded result and original implementations.

## Frozen design

- 3 tasks x 4 input lengths (1, 8, 32 and 128 KiB) x 16 independent deterministic seeds = 192 streams. Each ends in eight queries on distinct keys. Histories contain 4-byte commands (opcode, key, value, newline). All 16 keys are initialized. Three room queries have no local binding. There are 1,533 answerable questions and 3 correct absence decisions. Repetitions and K settings are not new examples.
- Rooms move with visible + and - commands on a four-room line. Bindings belong to the current room only. History asks for the previous distinct value before the current run of values. Nested blocks use brackets, shadowing and nearest active lexical scope, up to depth six. No future write, oracle label or hidden room or scope identifier is supplied. The parser assumes the frozen valid grammar and lengths. It is not an untrusted input parser.
- The reader derives room position by integrating signed unit motion. It derives a unique opening offset on push and restores the parent on pop. Both use CHRONO-DELTA checked token translations, with a small explicit stack. This deliberately uses the translation subset of the rotary law. The scope convention and command parser are hand coded. This is not autonomous discovery of scoping rules.
- A0 interprets the full stream once per question. A1 uses ATTENTION-LAW exact scoring on four signed key bits, with a dot product of four required, followed by its top-k insertion and recency. This is the content-only subkernel, not every faculty in the attention tile. A2 writes tagged latest and previous distinct values plus offsets into 16 orthogonal Walsh slots via hardened Delta writes. Address collisions can evict a binding. A3 augments content attention with admissible active checkpoint matching, depth priority and recency. Shuffle permutes only stored A3 write anchors by deterministic Fisher-Yates, preserving keys, values, positions and the current context. History has only one context, making it a negative control.
- A4 adds Bolmo deferred patch decisions over consecutive write records with feature [key-8,4], threshold zero, maximum 16 writes and a forced cut at context changes. Each patch stores a key membership mask and anchor. A query skips missing keys and replays matching patches. This is a record-aligned adaptation of Bolmo, not the prior raw-byte patch benchmark.
- Top-1, Top-4 and Top-8 cap retrieved candidates, not total scoring work. A previous distinct value needs two observations, so the limited readers abstain on all Top-1 history questions. A0 and the direct table retain explicit previous values and have no retrieval cap. A2 counts the historical value as a second observation. The caps are shared output constraints, not equal work or storage budgets.
- Independent Python dictionaries generate expected values and exact write offsets separately. The native program opens only streams.bin. The audit checks hashes, returned source positions, values, K-specific equivalence of A3, A4, postings, packed and both fixed controls, agreement with the reference interpreter and direct table, patch counts and round-to-round output stability. Exact witness counts exclude absence. Predictions are experimental proposals, not certified facts.

## Results at K=4

| Reader | Rooms /509 | History /512 | Nested /512 | Exact witnesses /1533 | Wrong values | Abstentions on answerable queries |
|---|---:|---:|---:|---:|---:|---:|
| A0 |509|512|512|1533|0|0|
| A1 |212|512|236|960|571|0|
| A2 |211|512|206|929|5|599|
| A3 |509|512|512|1533|0|0|
| A4 |509|512|512|1533|0|0|
| Shuffle |99|512|25|636|885|9|
| Guarded A2 |211|512|206|929|0|604|

Wrong values include answers on absent keys. A1 returned the correct value from a different write five times, shuffle also five times. A3 and A4 returned all three absence decisions correctly. Top-8 added no correct witnesses over Top-4. The tested streams are finite, and more than four repeated assignments can exhaust a four-candidate history search.

## Economics and optimization

Diagnostics only. Host CPU exceeded the 15% gate on every measured arm and approached saturation. Arm processes ran separately, so scheduling and host drift limit timing comparisons. At 128 KiB and K=4 the table aggregates all three tasks, 16 seeds per task and three repetitions. Throughput is eight queries divided by mean build plus batch time. Memory is the median logical occupied reader and index size, excluding the shared input buffer. Reserved size includes unused capacity. Peak process working set is sampled separately and includes runtime and output buffers.

| Reader | Build median us | Batch of 8 median us | End-to-end queries/s | Live bytes | Reserved bytes |
|---|---:|---:|---:|---:|---:|
| A0 |0.3|1044.8|6542|7464|7464|
| A1 |221.25|2210.75|3066|337716|400584|
| A2 |30226.3|2.5|261|7464|7464|
| A3 |281.7|2092.7|3227|337716|400584|
| A4 |416.75|9.2|11203|112560|400584|
| Per-key postings |270.9|2.4|21971|337716|400584|
| Packed A4 |408.95|4.0|16640|77528|269544|
| Fixed packed |335.55|3.75|21525|45052|269544|
| Direct table |255.65|0.2|25949|7464|7464|

The common reader reserves a matrix and table even when unused. Memory is not a minimal per-arm implementation claim. Construction includes index allocation and parsing. Query timing includes retrieval and returning value plus source offset. File reads, serialization, external verification and teardown are outside timing. Very short warm timings approach timer resolution. CSV rows repeat batch metrics for each of the eight answers. Aggregate once per batch. Columns are stream, arm, K, replicate, query, offset, value, selected rank, logical query byte counter, build ns, batch ns, reserved bytes, occupied bytes and index entry count. Byte counters exclude metadata and are not physical I/O.

The packed implementation combines an eight-byte descriptor with active key masks and earlier stopping. Its gains cannot be assigned to packing alone. The paired fixed controls remove adaptive cuts while retaining context and length cuts. Their accuracy ties A4 and their indexes use fewer descriptors. There is no evidence of a need for adaptive segmentation in these tasks. A2 originally returned an outer binding after losing an inner one. The guarded variant records only observed key presence by active level and refuses when the nearest binding is missing. The same five incorrect predictions become abstentions. Preserve A3 as the interaction reference and the direct table as a strong baseline for this bounded language.
