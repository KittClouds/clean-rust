# SYNAPSE-LAW-A002 closeout

Qualification HOLD. The original A001 executable SHA-256 remains C6F86C4FC946CCDEB10BF1E06F35AAAFC75B6A9603C3E410EC2B778743DD4B6C. The final R4 candidate and R5 replay share SHA-256 02FE2C814A4D70B2FC7466F4BE5E8E3BB1DA5B7B77B42508783710513F1F8239. Their combined benchmark executable SHA-256 is 27FD36C3352D320387E6106F9668BDC8879C19A534C0BC810D4DE00C22F126DE.

## Interleaved comparison

R4 had no admitted windows in 70 attempts. R5 used the same executables and admitted 4 of 125 windows. Rows give medians across these four windows, in ns per call. The speedup column uses the median of ratios computed inside each window. See r5/paired-summary.json for the sample pairs and r5/paired-{43,44,49,52}.txt for batch measurements.

| Kernel | A001 p50 | A002 p50 | A001 p95 | A002 p95 | Speedup | Wins |
|---|---:|---:|---:|---:|---:|---:|
| SwiGLU | 649.5 | 690.5 | 893.5 | 962 | 0.94x | 0/4 |
| Top-2 | 568.5 | 318 | 768 | 471.5 | 1.80x | 4/4 |
| Feistel | 3096.5 | 2418 | 4649.5 | 4290 | 1.28x | 4/4 |
| Interval | 125 | 100 | 200 | 162 | 1.25x | 4/4 |
| LoRA fold | 384 | 259 | 581 | 362 | 1.54x | 4/4 |
| Pursuit | 104984 | 4971.5 | 174024.5 | 8534 | 21.53x | 4/4 |

The earlier R3 combined trial admitted 5 windows. It had 0/5 wins on routing and SwiGLU and 5/5 on the other four kernels. R4 changed both the byte transpose and Top-2 selector. The experiment cannot attribute the change to either edit alone. Retain A001 for standalone SwiGLU. The fast fit exploits a zero-error training candidate and cannot be extrapolated to noisy or late-matching tasks.

## Separate executable runs

The original frozen executable and R3 each passed both windows for two direct pairs. See r3/direct-summary.json. R3 Feistel was slower in both separate process pairs despite its combined wins. Other R3 kernels had lower p50s in both direct pairs. Final R4/R5 had no fully admitted separate process pairs. The table describes recompiled original source and candidate kernels sharing a process. There is no final standalone binary speedup claim.

## Checks

All 549 Python-checked records and snapshot bytes matched the baseline. The final candidate additionally checked 1,024 routes, 8,192 dots and 1,024 overflow refusals using native scalar controls. Both runs reported zero tracked warm allocations, leaks and bad frees. All 35,168 single-byte positions passed the tamper sweep. Cumulative measured script usage through R5 was 71.22 child CPU seconds and 471.53 wall seconds. See README for limitations. No promotion or integration.
