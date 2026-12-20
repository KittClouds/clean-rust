# A004 · F01-R paired economics closeout (partial)

**Disposition:** `F01_R_PHASE_H_PARTIAL__QUIET_HOST_BLOCKED`  
**Qualification:** HOLD  
**Campaign / attempt:** `abyss-chiasma-folded-eye-f01-r-v01` / `phase-h-a003-a004`

## Scope and stop

The run compared the pinned A002 and A003 executables only. No Rust source or binary was changed, no rebuild occurred, and no exact parity suite was rerun. The A003 predecessor's recorded 1,728/1,728 Fraction/RN32 parity result remains inherited evidence. All five recorded pair attempts have matching inline digests across the six arms; one pair was contaminated by a post-cell host reading of 20.902% and was retained with its successful reversed-order retry.

Tier 1 required 36 pairs under the three-replicate contract. Four valid pairs across four unique cells were recorded; 32 planned replicate slots remain unrun. Six quiet-window refusals were logged. The final refused window measured mean host CPU 22.553% against the 15% limit. Tier 2 did not run. The A004 cap remains respected in the successor ledger: 58.95 / 300 CPU s and 862.95 / 900 wall s, including a conservative post-stop sealing and registration reserve.

The request's “24 paired child runs total” note conflicts with its 12 cells × 3 replicates schedule (36 paired runs / 72 children). The run followed the explicit three-replicate schedule and stopped early.

## Q1 · Did A003 reduce E3/E1 latency and allocations versus A002?

Across the four valid but heterogeneous pairs, median paired A003/A002 **per-arm p50** ratios were E1 **0.584** and E3 **0.428**. Median paired **complete-lifecycle** ratios were E1 **0.709** and E3 **0.749**. A ratio below 1 favors A003. These are medians across unlike cells, not a population-weighted estimate.

The per-arm allocation records show fewer allocations and bytes for A003 in each recorded E1/E3 pair; exact per-pair counts and bytes are in `paired_cell_summaries` and `raw_pair_records`. Only one pair is present for DEV cold M1 and M64, while STRESS warm M1 has two valid replicates. This does not establish a full-cell distribution or stable cross-population effect.

## Q2 · Does E3/E1 beat E0 in warm resident RAM?

Only STRESS warm M1 was observed (two valid replicates). Within A003, E3/E0 complete-lifecycle ratios were 0.928, 0.979; E3 was faster than E0 in both observed pairs. E1/E0 ratios were 1.011, 1.044; E1 was slower in both. No conclusion is available for DEV/SELECT, M=4/16/64, or the warm matrix overall.

## Q3 · Where does cold file-backed E3 cross E0?

Only DEV cold M1 and M64 were observed, one valid replicate each. E3/E0 complete-lifecycle ratios were M1=0.897, M64=0.052. In these cells E0 requested 786432, 50331648 file bytes per round, while E3 requested zero direct-file bytes; producer, receipt delivery, invalidation, fallback, and emission remain represented in the complete lifecycle totals. The observed DEV cold cells favor E3, but two points do not identify a general crossover boundary. Device-level physical I/O traffic was not established by these logical direct-file byte counters.

## Q4 · F01-R routing law for the F02 design handoff

Keep F01-R's frozen single-anchor populations unchanged. On these fixtures, E2 and E4 are exact-fallback paths because no admitted multi-anchor lineage exists; E5 remains the prior operation-count selector. Do not claim a multi-anchor victory here. Multi-anchor worlds and their evidence belong in F02. A004 did not satisfy the full Tier 1 gate, so this is a partial economic closeout, not the authorized `READY_FOR_F02_DESIGN` terminal disposition. No F02 execution is authorized by this result.

## Custody and artifacts

The original final-summary assembly failed on a bare `false` token; its failure receipt is retained. The successor closeout was derived from the flushed pair and usage journals, without rerunning timed children. `A004-RESOURCE-LEDGER-V02.json` supersedes the runner ledger with the terminal partial status and conservative spend reserve. Manifest verification is recorded separately; the manifest does not hash itself or the later ORRÆNIX readback receipt.
