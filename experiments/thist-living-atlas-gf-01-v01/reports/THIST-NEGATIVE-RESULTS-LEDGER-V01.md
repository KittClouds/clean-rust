# THIST-NEGATIVE-RESULTS-LEDGER-V01

Campaign `thist-living-atlas-gf-01-v01` · Authority: proposed · Review: single AI engineer, exploratory.

Each entry is kept as a result, not cleaned away.

| # | Hypothesis / attempt | Outcome | Evidence |
|---|---|---|---|
| N-01 | The certified Residual Atlas prunes enough rows to beat exact search | **Rejected within measured scope.** It refined 95–100% of rows at every rank ≤ 192 and every chart count, and was 2.6× slower than the f32 scan | Residual atlas §3, certificate economics |
| N-02 | Chart envelopes skip whole regions | **Rejected within measured scope.** Charts opened = 1.0 in every run; `cert_noenv` = `cert` | Grid selection metrics |
| N-03 | A rank 96–192 shared or regional projection preserves top-10 | **Rejected.** Best held-out FOX TQ Recall@10 is 0.678; the rank-10 margin (p50 0.002) is 5–9× the true score error | Decision-margin atlas §2 |
| N-04 | A single Shared Atlas across Hall, Library and Notebook | **Rejected.** Cross-habitat top-32 overlap 0.29–0.51; transfer loses 11–47% Recall@10 | Subspace-overlap atlas |
| N-05 | Query-aware representation fixes reduced-rank retrieval | **Not supported.** −45% in-sample dev loss, but held-out RMS score error equals PCA (0.0175 vs 0.0173) and Recall@10 gains +5 points only | Query participation §3 |
| N-06 | Shared+chart basis (B8) beats plain charts (B4) | **Not supported.** B8 m08 r96 0.448 vs B4 0.488 held-out | Baseline frontier §2 |
| N-07 | Regional charts are admissible at Library/Notebook scale | **Unavailable.** All LIB/NB m4 configurations fail the 2r rows-per-chart rule (smallest chart 21–43 rows) | Fit receipt |
| N-08 | Document-as-query (DQ) is a fair stand-in for real queries | **Rejected as a benchmark proxy.** DQ captures 2× more document-subspace energy than TQ and gives 12–30 points higher Recall@10 on the same atlas arm | Query participation §1, frontier |
| N-09 | First Breath reconstruction carries a usable error bound for certification | **Unavailable.** The served score includes an unexposed 8-bit query-LUT error and the codebook is a Gaussian approximation; no bound exists in code | First Breath contract |
| A-FIT-01 | First B6 fit | **Implementation failure, recorded.** The gradient lacked a factor of 2, so the optimizer stalled at PCA. Fixed and finite-difference checked before any evaluation | Lock addendum A, `t01_refit_b6.py` |
| A-GRID-01 | First grid run (best-of-3 dev timing) | **Aborted** after about 18 FOX dev arms: projected 2.7 h. Restarted with D-01. No metric was produced | Lock addendum A |
| A-RUN-01 | First runner build | **Failed.** Windows rejected scratch filenames containing ":" (OS error 87). Filename sanitised | Attempt ledger |

## Positive side-findings (kept here so they are not lost)

- The production query role (`EmbedQuery`) beats the document role for known-item hit@10 on FOX (0.733 vs 0.558) and LIB (0.983 vs 0.884); NB is tied (0.996 vs 0.998).
- int8 coordinates with an exact ‖z−ẑ‖ certificate cost no ranking quality against fp32 at 4× fewer bytes.
- Book-level drift inside Foxglove is measurable (top-32 overlap 0.54–0.77) and may matter for a future per-book index.
