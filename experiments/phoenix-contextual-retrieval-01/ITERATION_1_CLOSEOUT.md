# Phoenix contextual retrieval · Iteration 1 closeout

**Disposition — CLOSED.** Program-owner decision recorded by Chief Kammi on November 22, 2026.

## Results retained

The comparison used 10,363 BEIR development queries. The shared QPS V2.01 literal baseline returned 9,586 relevant documents in the top ten. Ungated transport recovered 130 relevant documents and displaced 161, for **−31 net @10**. The oracles use judged relevance and quantify development opportunity.

| Diagnostic oracle | New relevant @10 | Displaced baseline hits | Net @10 | New qrel-nonpositive pulls |
| --- | ---: | ---: | ---: | ---: |
| Iteration 0, relevance filter before the 15-per-group cap | 230 | 30 | **+200** | 740 |
| Iteration 1, 15-per-source roster cap before oracle filtering | 214 | 25 | **+189** | 689 |

Iteration 1 uses the 318,532 candidate pairs shared with the tested gates. The 11-hit difference comes from candidate-cap ordering. The two oracle results describe different pools with the same literal reference.

**Retire inline single-token neural gating.** At the reported operating point, `L4_lfm3_v3b` produced **+3 net @10**, with zero displaced literal hits and 69 new qrel-nonpositive pulls. All three net gains were on Quora. The 17-parameter CPU reference also achieved **+3 net @10**, with 118 such pulls. The neural result did not justify encoding cost on the QPS search path. UltraBERT and LFM3 remain reusable for other tasks.

**Preserve the production incumbent.** QPS V2.01 remains the unchanged literal baseline at commit `5954cb8604af44b94ac88e2e59035679e22ee4b4`. Validation and held-out partitions remain closed for this line of work.

## Ownership and next objective

**Frizz owns WITNESS.** Claim support, source authority, contradiction, and sufficiency remain in post-retrieval evidence verification.

**Neon owns QPS source discovery.** The next engineering objective is to test bounded alternate-query discovery as a separate candidate route on real development documents. Preserve the primary literal ranking. Measure incremental relevant documents found, extra qrel-nonpositive pulls, and latency or work spent. The existing 4/4 authored phrase test demonstrates routing functionality. Release decisions require real-document evidence.

## Evidence

| Artifact | SHA-256 |
| --- | --- |
| [Iteration 1 comparison report](ITERATION_1_COMPARISON_REPORT.md) | `275cfcaece502c49ad4ba571554ae5d00bcd9b9f14c7c951204901c8adc76039` |
| [Iteration 0 oracle counts](../phoenix-contextual-retrieval-00/artifacts/dev_opportunity_counts.json) | `d803e14d4b7f9d78e9726ddce0474f269e0e18b29a72b9d50349247c7d934761` |
| [Iteration 1 oracle and neural result](results/round3b_qps.json) | `dafdb548ba3c16973419e341cf524bde81905e72067fe467fd5c3aee382dc7e6` |
| [CPU comparison result](results/round1_qps.json) | `0af90c61699d7fad32af4fa6290de4fc4086a6a8632f2d5b33b5581334f01295` |

Closeout verification recomputed both oracle totals from the saved receipts and checked the reported neural operating point. No experiment was rerun. Kammi Library intake of this record requires the protected custody writer.
