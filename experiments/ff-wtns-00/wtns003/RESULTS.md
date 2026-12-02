# WTNS-003 comparison and opened repair

The first automatic candidate was frozen before the source reviewer selected and adjudicated five families. The reviewer committed ten primary source pins, 28 evidence excerpts, 19 documentary facets, and 20 source-supported atomic judgments. Four families are engineering documents. The fifth is a historical statute used as an authority stress case, with independently pinned authority records. The packet has one authority-established case and four authority-unresolved cases. Its coverage of rejected or withdrawn decisions is limited. Separate Rust tests exercise an explicit withdrawal and an authorized cutover before and after its effective date. [Reviewer note](D:/wtns003/fresh-v01/reviewer-note.md)

The independent reference is the source-only review. Frizz graded the committed outputs against it. Neither the first candidate nor the assisted control gained access to reference claims or offsets. The assisted control received the closest available legacy facet tags. Its vocabulary cannot represent several requested dimensions. WTNS-002 used its original subject-only request. The first comparison used unchanged original comparator binaries. [Candidate freeze](D:/wtns003/v01-freeze/manifest.json) · [Review commit and source pins](D:/wtns003/fresh-v01/SHA256SUMS)

| Measure | Frozen WTNS-002 | Scoped, assisted | Automatic v01, first run | Automatic v03, opened repair |
|---|---:|---:|---:|---:|
| Complete grounded answers | 0/5 | 0/5 | 0/5 | 1/5 |
| Required facets discovered | 0/19 | 4/19 | 1/19 | 10/19 |
| Required facets exact | 0/19 | 0/19 | 0/19 | 6/19 |
| Exact atomic support | 0/20 | 0/20 | 0/20 | 11/20 |
| Evidence excerpts retained | 20/28 | 23/28 | 23/28 | 28/28 |
| Adverse excerpts missed at admission or execution | 1/7 | 3/7 | 3/7 | 0/7 |
| Adverse interpretation misses among retained adverse excerpts | 6/6 | 4/4 | 4/4 | 3/7 |
| Unsupported documentary offers | N/A | N/A | 0/1 | 0/12 |
| Unnecessary abstention on non-conflict documentary facets | 18/18 | 18/18 | 17/18 | 9/18 |
| Correct authority abstentions | 4/4 | 3/4 | 3/4 | 4/4 |
| Authority-established answers correct | 0/1 | 0/1 | 0/1 | 0/1 |
| Execution failures | 0/5 | 1/5 | 1/5 | 0/5 |

Facet discovery includes a recognized facet that remains unresolved. Exactness requires its complete scoped substance and support. The separate conflict facet was missed by all arms. The opened repair gave a partial description of the corresponding command without recovering the prose-versus-command disagreement. There were no governing-state offers in any arm, so a governing false-offer rate has no denominator. No incorrect adverse interpretation was identified by the rubric. The three remaining adverse misses in v03 are omissions or partial interpretations after admission. [First scorecard](D:/wtns003/first-measures.json) · [Opened scorecard](D:/wtns003/opened-v03-measures.json)

## What changed during development

- **First frozen result.** The automatic path produced a partial registration change from the status fields. Most gold evidence reached the parser and remained uninterpreted. Unicode box-drawing characters in the Reader record exposed an eager byte slice in the shared scoped parser, crashing the assisted and automatic arms. The aborted runner trace and complete, failure-aware frozen run were preserved before fixes. [Frozen run receipt](D:/wtns003/first-comparison-complete/receipt.json)
- **Opened repairs.** The parser now checks Markdown fence markers before slicing. It binds wrapped status continuations, preserves proposal commitment across design tables, and compares explicit release targets and command settings as documentary evidence. Reader’s design arrangements, reported PCM handoff, silent smoke scope, and remaining product work form one complete answer with unresolved authority. The repaired path also captures parts of the gradient release, memory registration, and Tauri target-drive changes. The three original opened conversations still recover their expected scoped outcomes, including BANK-v5’s quota, shortfalls, and future-confirmation requirements. [Opened run receipt](D:/wtns003/opened-v03-comparison/receipt.json)
- **Remaining boundary.** The positive authority stress case reached an unresolved source-presentation boundary. Its externally committed authority judgment does not supply the legacy operative-state syntax the current exact resolver needs. The result establishes an authority coverage gap. The typed cutover test establishes the narrower positive input contract. Wider prose interpretation still misses material claims: the frozen sample scored zero complete answers, and the 1/5 result is an opened-case repair.

## Runtime and integrity

Each successful case ran in ten fresh processes with stdout captured. Timings include the first run, without clearing the file cache. The table pools successful process measurements per arm.

| Arm | Successful process samples | p50 | p95 | Peak working set |
|---|---:|---:|---:|---:|
| Frozen WTNS-002 | 50 | 45.37 ms | 64.45 ms | 5.32 MiB |
| Scoped, assisted | 40 | 19.87 ms | 34.32 ms | 5.21 MiB |
| Automatic v01 | 40 | 18.01 ms | 31.32 ms | 5.34 MiB |
| Automatic v03 | 50 | 17.38 ms | 28.38 ms | 5.38 MiB |

All successful runs replayed byte-for-byte per arm and case. All 355 emitted v03 evidence references validated against the source bytes. The final Rust suite passed 44 tests and Clippy with warnings denied. Execution stayed within deterministic WITNESS development. The v01 source, configurations and binaries are archived separately from the opened repair. [First freeze](D:/wtns003/v01-freeze/manifest.json) · [Opened repair freeze](D:/wtns003/v03-opened-freeze/manifest.json)
