# lst-a003 · Results

Six arms ran on the same streams: a two-label counter with no phases, sealed lst-a001, sealed lst-a002, and lst-a003 with plasticity off, without quarantine (*relearn*) and complete. There are 11 scenarios × 4 noise levels × 400 streams, so 17,600 streams per arm. Noise is the share of wrong labels. All tables, with every arm, are in [RESULTS-TABLES.md](RESULTS-TABLES.md).

Settings were chosen on seeds 10001–10200 and fixed before seeds 20001–20400 were run. After that run only tests, reporting columns and scripts were added; the 31 result columns that already existed stayed byte-identical.

## Learning a change
Streams, of 400, that end with the right rule:

| Change | Noise | counter | a001 | a002 | **a003** | only a003 / only a002 |
|---|---|---|---|---|---|---|
| 1 of 16 | 5% | 364 | 61 | 197 | **400** | 203 / 0 |
| 1 of 16 | 10% | 289 | 273 | 293 | **390** | 99 / 2 |
| 2 of 16 | 5% | 362 | 335 | 397 | **400** | 3 / 0 |
| 4 of 16 | 5% | 360 | 396 | 397 | **400** | 3 / 0 |
| whole rule | 5% | 368 | 390 | 393 | **400** | 7 / 0 |
| 1 of 16, seen once in 128 ticks | 5% | 374 | 122 | 124 | **396** | 273 / 1 |
| 1 of 16, then noise bursts (old rule 15/16 right) | 5% | 367 | 384 | 299 | **400** | 101 / 0 |

## Noticing it and learning it, separately
One answer of 16 changes. Median / 95th percentile. *Seen* counts observations of the changed address:

| Noise | | Noticed, ticks | Noticed, seen | Learned, ticks | Learned, seen |
|---|---|---|---|---|---|
| 5% | a002 | 231 / never | 15 / never | 368 / never | 22 / never |
| 5% | **a003** | **64 / 146** | **4 / 6** | **64 / 146** | **4 / 6** |
| 5% | counter | – | – | 31 / 88 | 2 / 4 |
| 10% | a002 | 171 / 907 | 11 / 56 | 281 / never | 18 / never |
| 10% | **a003** | **62 / 159** | **4 / 8** | **69 / 174** | **4 / 8** |
| 10% | counter | – | – | 38 / 114 | 2 / 7 |

a003 flips the answer when it notices, so the two usually happen on the same tick. Freezing it again takes at least 4 more observations.

Noticing is measured only on streams where the old rule was frozen and right when it changed. At 5% that is 390 streams for a002 and 400 for a003.

## Keeping the rest
- **Unchanged answers** after a one-answer change: 100.00% right at 5% noise (a002 99.76%, counter 99.48%) and 99.81% at 10% (99.35%, 97.90%).
- **Whole-rule melts** over all scenarios and noise levels fell from 39,155 to 31,982. The melts that went away were of rules that really had an error. **False ones rose**; see the negative results.
- **Wrong wakes**, where the shelter brings back an answer that is not true, fell from 6,696 to 2,008.
- **Local freezes** were right in all but 10 of 18,388 cases at 5–20% noise, leaving out the lifecycle streams.

## Lifecycle
| Noise | counter | a002 | a003 | Lowest score, a002 → a003 | All G5 conditions, a002 → a003 |
|---|---|---|---|---|---|
| 0% | 96.31% | 96.16% | 96.35% | 2,375 → 2,436 | 350 → 365 |
| 5% | 95.59% | 95.92% | 96.00% | 2,389 → 2,424 | 345 → 357 |
| 10% | 93.91% | 95.27% | 95.25% | 2,343 → 2,381 | 254 → 257 |
| 20% | 87.66% | 91.40% | 91.40% | 2,245 → 2,245 | 27 → 26 |

**The average barely moves.** Paired, a003 gains 1.9 ± 1.3 answers of 2,560 at 5% noise and loses 0.5 ± 1.2 at 10%. The worst streams get better up to 10% noise.

## Envelope
- **Recall is unchanged**, because those streams never freeze: 85.0% at delay 3, 83.8% at 4, 75.5% at 5, 71.5% at 6 and 63.1% at 8. The rule alone gets 49.8%.
- **It adds almost nothing to the lifecycle.** It never answered at 0% or 5% noise. At 20% it answered 901 of 1,024,000 ticks and was right on 639, where the rule would have been right on 552.

## Size and speed
The cell is still 640 bytes and the receipt 64, with no allocation while running. Both programs were built from source and timed in turn; each figure is the median of three rounds. These come from a build on a quiet host. `LST-A003-RECEIPT.json` holds the figures of the build that sealed the package, and says whether the host was quiet then:

| Tick | a002 p50 / p95 | a003 p50 / p95 |
|---|---|---|
| crystal, right labels | 32.0 / 48.5 ns | 34.7 / 57.7 ns |
| crystal, 1 in 16 labels wrong | not measured | 35.1 / 60.4 ns |
| liquid | 43.2 / 70.4 ns | 44.3 / 67.2 ns |

A crystal tick costs about 8% more at the median. Rounds differ by more than that, so treat it as a rough figure.

## Reproducible or mathematically correct?
**Reproducible.** Two runs of the gates and of the whole experiment give identical bytes. The Python model recomputes 111 gate values and 139,392 experiment values (the first 16 streams of every scenario and noise level, all arms) with no mismatch. That shows the code does what is described here. It does not show that the design is right, and the same AI wrote both.

**Mathematically correct, under a stated assumption.** Suppose labels at one address are wrong independently, at a fixed rate *p* below one half.
- Wrong labels minus right ones, times log((1−p)/p), is exactly the log-likelihood ratio of "this answer is reversed" to "it is unchanged". So the counter is a standard CUSUM test and needs no logarithm.
- From an empty start, freezing at a lead of 4 picks the wrong answer with probability 1 / (1 + ((1−p)/p)⁴): 0.015% at 10% noise and 0.39% at 20%.
- The same walk predicts how often a right answer melts by mistake. On unchanged streams it gives 5.1 at 5% noise (**5 measured**) and 79 at 10% (**62 measured**). At 20% whole-rule melts get there first, and it does not apply.

**Not proven.** The limits 4, 4, 4 and 2 are choices made by measurement, not optimal values. The assumption fails during noise bursts and gradual changes. Nothing here says how the cell behaves on real data: every stream is synthetic, and uses 16 of the 64 addresses.

## Checks
| Check | Result |
|---|---|
| lst-a001 gates G0–G5 and the lst-a002 repair gate | pass |
| Plasticity off gives the same receipts as lst-a002, byte for byte | pass, over 900,000 ticks |
| Ablations: 12 parts taken out one at a time | each fails at least one test; the unchanged control passes |
| Cold store: every single-byte change | 4,304 of 4,304 refused |
| Cold store written by lst-a002 | loads: 15 receipts, 4 rules, none dropped |
| Sealed files of lst-a001 and lst-a002 | 28 unchanged, before and after |

The gate streams (seeds 6001–6200 and 7001–7200) had been looked at once before the last setting was changed, so only the experiment counts as held-out.
