# HOMEO-LAW-A001

Gen-2 Layer 6 standalone research library for Windows x64. Status proposed. Scientific qualification HOLD.

## Reproduction

Use PowerShell 7, Odin dev-2026-12 and Python 3.10+ with their standard libraries. From this source directory run

```powershell
pwsh -NoProfile -File .\build-homeo-law.ps1
```

The driver uses speed optimization, native architecture, bounds checks, strict vet and two compiler threads. It stages deterministic inputs in two run directories, executes the native harness twice, compares raw JSON and binary snapshots by SHA-256, invokes the independent oracle, exercises corruption modes, attempts timing and verifies every manifest entry. All build and run outputs are under C:\orraea-odin-target\homeo_law. Rerunning the driver refreshes that target. The absolute-path manifest excludes itself.

```powershell
Set-Location C:\orraea-odin-target\homeo_law
foreach ($line in Get-Content HOMEO-LAW-A001-MANIFEST.sha256) {
    if ((Get-FileHash -LiteralPath $line.Substring(66)).Hash -ne $line.Substring(0,64)) { throw $line }
}
Set-Location run1
..\law.exe --byte-flip > $null
# Expected exit 4
..\law.exe --tamper-sweep > $null
..\law.exe --timing > $null
```

Default mode requires inputs.bin in the working directory. It prints deterministic JSON to stdout, writes homeo_law_snapshot.bin and compares the reload against the original bytes and expected root. The additional modes expect that saved snapshot. Diagnostics use stderr. Timing records 41 batches of eight calls for each of six operations, with p50 and p95 in integer ns per call. The consolidation and spoof measurements include fixture copying. A one-second preflight and a block-wide CPU check must each stay at or below 15 percent. Discard all timing if QUIET_HOST_BLOCKED appears. The resource receipt covers one driver invocation. CPU and sampled peak working sets refer to directly launched processes. Separate compiler descendants and earlier development runs are outside that measurement.

## API and invariants

Import src as homeo. A Law_Atom holds six integers in order of grammar, axis, two gate parameters, slope or interval height, and intercept. For C0 the gate parameters are direction (1 for less than, 0 for greater than or equal) and threshold. C1 uses an inclusive lower and exclusive upper limit. C2 uses a context bit mask and expected parity. The interval intercept is unused. Keep it zero.

A Bank holds 16 physical slots. The exact Shapley path supports at most eight active players after consolidation. A Ledger holds up to 128 points with y, g and e arrays. Initialize it once after supplying observations and the initial bank. Update y and e by the same target delta on a change of world. The independent watchdog checks both the active sum and g + e = y. Each atomic_state_transition applies an exact prediction delta and its opposite residual delta. Atomicity here is a single-owner logical transaction. Callers serialize updates. The low-level transition is for already authorized edits. For new arrivals use dual_tier_admit, which checks both capacities and the sentinel quota before writing. Keep active capacity positive and total capacity at most 16. Use small integer inputs as in the harness, with signed 64-bit intermediate products and sums in range. Stability matrix entries are signed 16-bit Q10. The Jury products use i128.

A live nonzero matching sentinel probe blocks demotion. Expire a probe by clearing expected_y or updating it to a mismatching observation. The role quota counts retained sentinels across both tiers. The all-locked refusal control starts from a deliberately preloaded bank outside the ordinary quota. The ordinary admission path cannot create that fixture. Capacity ties use least recent use and then physical order. Active and sheltered counts pack into the lower and upper 16 bits of the result when applicable. A shelter eviction reports the old slot in aux. Declared utilities rank ordinary pressure victims. Use verified_holdout_utility_evict for measured odd-row leave-one-out utility. The spoof audit selects the most negative verified contribution.

consolidate_transitive_exact groups non-sentinel active slots by all four gate fields. It preserves the first slot and retires the remaining members, then retires the representative if the total is zero. The merge count includes absorbed members of annihilated classes. The pair bank therefore records four absorptions, three surviving merges and one annihilation. Matching only by observations could combine distinct gates and is deliberately avoided.

consolidate_and_govern_bank checks conservation, operates on a private bounded copy, folds identical gates, scores exact factorial-scaled Shapley contributions, evicts negative non-sentinels, shelters zero-credit dormant laws with nonpositive utility and enforces both caps. Pressure leaves unexplained values in the residual. A hard-full failure leaves the original bank and ledger unchanged. Coalition scoring evaluates each law once per point, then adds one player to a previously computed subcoalition. govern_cached reuses only an unchanged successful decision with full bank and ledger equality. The cache stores one complete input and adds a comparison cost. Hit counts quantify skipped governor evaluations. The validation run also executes a full reference pass on every tick.

Pass the preceding Receipt as prev to chain operations. Low-level predicates, evaluators and simulators return direct values. The persistence format is a contiguous sequence of 64-byte little-endian receipts followed by SHA-256. Each fixed field word induces a permutation of the prior 64-bit chain state. The entire message space cannot be injected into 64 bits. Keep the trusted terminal root separately. There is no keyed authentication. The sweep flips one bit at each byte position, recomputes the digest after each payload change, and attempts every shorter prefix.

## Fixtures and interpretation

The supplied Pass III corrected diagonal generator uses seed 303030. The separately constructed Schur set uses seed 202602 across four unstable regimes. The first 64 rows of matrices describe 2D and the last 64 describe 3D. Each row gives pre-governance stability, damping iterations, final infinity norm and row-major governed entries. Both simulators start with 512, 256 and optionally -256. They use arithmetic right shift and clip at plus or minus 2^24. The 200-tick endpoint is a finite experiment. Strict ideal linear stability alone does not rule out fixed-point limit cycles.

The 240-tick stream uses thresholds 3 and 4 and twelve short glitches. The returning stream switches every 60 ticks across three regimes and injects two two-tick glitches per regime. The independent noise control uses eight seeded families and one C0 candidate on odd rows. The adaptive stream uses the Pass III burst positions. Each adaptive row gives flips, correct ticks and peak hysteresis, in order of fixed, relaxation 40 and relaxation 64. A first short whipsaw is required before widening. The regenerated relaxation-64 accuracy is 294 of 300. One supplied comment says 295.

The 400-tick experiment uses the first 32 seeded observations. It applies the tick-120 poison and tick-200 twins as live edits. The sentinel can have negative credit outside a crisis and keeps its role protection. The separate 100-mutation control covers every point in the 128-point ledger. Python independently evaluates the matrix inequalities, damping and simulation, folds, permutation credits, burst schedule, noise responses, spoof contribution, conservation traces, one-bit corruption cases and receipt chain. Native assertions also cover admission, refusal, quota, expiry, parking, wake and cache invalidation. No external laboratory is imported or modified.
