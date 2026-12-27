# Temporal reader a003 | FORAGE-LAW V02 and CREDIT-LAW

Proposed synthetic experiment, HOLD. No deployment or persistent patch.

## Question and design

A002 did not naturally yield contested tickets. Here we withhold the profile and internal trace. For each frozen question the observer receives the public stream, requested key and first (offset, byte) witness including absence. It builds a version space of all mechanisms agreeing on both fields. It may ask the hidden device for one additional byte or absence on a different permitted key under the same task. Only a singleton authorizes profile-specific CREDIT repair. An unresolved case preserves the proposal without certifying it. A unique diagnosis can still lack authority to expand Top-1 to Top-4.

The seven equally represented profiles are healthy Top-4, content only, slot collision, shuffled checkpoints, reversed recency, missing even-key coverage and Top-1. We evaluate each profile on every question. These are correlated counterfactuals, not independent field failures. The 192 original and 48 challenge streams are the same A002 fixtures. Each contains eight questions. No new unseen population. The device is separately instantiated. Preparation models all 16 keys for seven public hypotheses using the whole visible stream. One probe limits device reads only. Synthetic tariffs of 1, 2, 4 or 8 per key are independent of profile and are not latency or physical I/O.

## Policy choices and pooled results on ambiguous tickets

| Policy | Calls | Price | Unique of 9,292 | Newly repaired |
|---|---:|---:|---:|---:|
| No probe | 0 | 0 | 0 | 0 |
| FORAGE clean cost-aware | 7,498 | 8,411 | 3,574 | 1,379 |
| Ignore prices during selection | 7,498 | 27,413 | 3,597 | 1,379 |
| Maximize singleton outcomes then minimize price | 7,498 | 10,554 | 3,893 | 1,379 |
| Repair only, skip if healthy remains possible | 1,697 | 1,886 | 1,697 | 1,379 |

FORAGE hard posterior and pick_probe_v3 maximize worst-case elimination per price. The singleton variant attains the one-read ceiling under equal profile weights by enumerating every permitted partition and counting its singleton members. There were 1,794 tickets with no informative split. The repair-only variant was designed after inspecting the four-policy pilot, so its savings are exploratory. It leaves healthy-compatible profile ambiguity unresolved. The original and challenge groups have 1,340 and 357 initially wrong ambiguous witnesses. Repairs comprise 699 coverage, 384 eviction, 281 context and 15 ranking cases. All 318 remaining failures were previous-distinct Top-1 budget refusals. Zero damage to 7,595 initially correct ambiguous witnesses. The 4,148 already unique cases are excluded from this table. CREDIT alone already repairs 3,826 of those.

## Verification and limits

The optimized implementation compiles candidate predictions by key in one traversal per applicable reader and caches response partitions as bit masks. Every prediction and choice is compared to exhaustive native queries and the original picker. Python reconstructs public models, compares A002 outputs and independent answers, and checks choices, calls, witnesses and collateral damage. Repeated trials compare both outcome fields. Zero-budget and no-alternative controls block reads. An out-of-bank sentinel must empty the posterior. A spoof returning another plausible byte or an unmodeled mechanism can defeat this design. The noisy multi-pin FORAGE session is outside this one-read test.

## Reproduction

Use PowerShell from this folder with Odin dev-2026-12 and Python 3. Run ./seal.ps1 to verify frozen files. For a fresh execution use an isolated copy of this tree and the A002 streams.bin files under original target root and challenge subdirectory, changing the A003 output root in build.ps1 and verify.py together before running ./build.ps1 then python -B verify.py. Keep assertions enabled. Preserve the sealed target C:\orraea-odin-target\temporal-reader-a003. Its pilot folder preserves the earlier four-policy variants. Raw CSV rows G describe model grids, S describe setup in ns and T describe individual trials in the field order decoded in verify.py. report.json splits all counters by phase and policy. usage.json covers the successful compiler and native processes only. The failed first compile log is retained. Both host windows exceeded the quiet threshold. Timings are diagnostics only. The picker timing includes all selection policies together and excludes model construction.

