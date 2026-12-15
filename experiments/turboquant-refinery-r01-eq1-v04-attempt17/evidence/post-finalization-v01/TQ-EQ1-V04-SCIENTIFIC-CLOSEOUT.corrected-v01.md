# TurboQuant Refinery R01 EQ1 V04: Corrected Scientific Closeout (v01)

**Supersedes:** the generated text in `evidence/TQ-EQ1-V04-SCIENTIFIC-CLOSEOUT.md`, which is preserved unchanged. See `CORRECTION-NOTE-v01.md`.
**Evidence class:** developmental, proposed. AI-only review. Metadata-only retention. Scientific promotion: false. Production and integration authority: none. EQ1B authority: none.
**Basis:** `execution-finalizer-v04.json` (Freeze A and Freeze B bound) and the raw records in `evidence/raw/`. The stratified figures below were computed after finalization by `analysis-timing-stratify-v04.py` and `analysis-timing-confounds-v04.py` (outputs `.txt` alongside).

## Disposition: INCONCLUSIVE (recommended; AI-only, not independently reviewed)

- **Equivalence: established.** Fixture 336/336, numeric boundary 48/48, invalid-input 6/6, zero failures. Output parity: 342 timing pairs, 42 allocation pairs, 12 lifecycle pairs, all zero failures.
- **Construction-memory advantage: reproduced.** Median requested-allocation reduction 48.86% (V03: 49.26%). Median peak-live-increment reduction 48.67% (V03: 48.72%). Requested allocation fell in all 14 cells.
- **Construction-latency result: not established.** V04 shows direct construction faster (median cell ratio 0.929, 40 of 50 cells faster). V03 reported the opposite (median +3.34%, 43 of 50 cells slower). The two runs disagree in sign, and the V04 interval excludes V03's point estimate. The cause of the disagreement is not identified in this evidence.

Why not the other labels:
- `SUPPORTED_MEMORY_SPECIALIZED` requires a documented latency tradeoff. V04 shows no latency penalty, so this label is not assigned.
- `SUPPORTED_EQUIVALENT_REFINEMENT` would require accepting the V04 latency gain as the operative measurement. The sign disagreement with V03 does not support that.

Owner decision point: if the V04 latency measurement is accepted, the framework reading becomes `SUPPORTED_EQUIVALENT_REFINEMENT`. If V03's is accepted, it becomes `SUPPORTED_MEMORY_SPECIALIZED`. This closeout does not choose between them.

## Answers to the directive's closeout questions

1. **Dependency identities reconciled before freeze?** Recorded in `dependency-reconciliation-v04.json` (status `PREPARED_FOR_FREEZE_A`). The incumbent root was renamed in the V04 copy only; V03 was not modified. This closeout did not independently re-derive effective resolutions against V03.
2. **Source-write protection actually established?** Read-only, read-shared file handles on frozen inputs, qualified on synthetic files (`guard-synthetic/source-guard-wrapper-smoke-v04-attempt17-r1.json`, PASS). Inventory verification ran before and after protected commands. The guard is file-level; the inventory detects additions, removals and hash changes.
3. **Every frozen source file and executable reconciled at completion?** Yes. 3,105 bound inputs; missing, changed and added lists all empty at finalization. Executables match the archived copies: `eq1-runner-v04.exe` `ef6f5a23…`, `eq1-alloc-v04.exe` `b7dd58c3…`.
4. **Incumbent/candidate equivalence reproduced?** Yes (see Disposition). Lifecycle artifacts are byte- and hash-equal for both precision widths.
5. **Construction-memory advantage survived clean qualification?** Yes. Retained output: cell medians are unchanged in all 14 cells. Two individual baseline calls differ from their cell's other values (4,096-row/4-bit/1-worker: 1,590,372 vs 1,601,660 bytes; 16,384-row/4-bit/1-worker: 6,367,100 vs 6,369,404 bytes). Direct construction was constant in those cells.
6. **Latency penalty reproduce?** No. V04 median cell change −7.08%; aggregate −6.03% (32.80 s baseline, 30.82 s direct). Cells: 40 faster, 10 slower; sign test p = 2.4×10⁻⁵. 95% bootstrap intervals: over cells [−13.6%, −4.5%]; over repetitions within cells [−9.9%, −6.5%]. Paired observations: direct faster in 262 of 342 (76.6%); median paired ratio 0.912.
7. **Economics by stratum.** See the table below.
8. **Developmental specialization warranted?** The memory property warrants continued developmental study. The speed property is unresolved, so no specialization label is assigned.
9. **Debug stack overflow?** Unresolved. V04 ran frozen release tests only. The inherited intermittent debug allocation-test behavior was not retested.
10. **Does the evidence justify block-local staging (EQ1B) next?** Not on this evidence. The premise for staging is a construction cost to recover, and the latency penalty that premise rests on did not reproduce. This is an owner decision with fresh identity if pursued.

## Stratified timing (median cell ratio direct/baseline; "slower" = cells with ratio > 1)

| Stratum | Cells | Median change | Slower cells | Aggregate change |
|---|---|---|---|---|
| Population 256 rows | 16 | −4.08% | 5 | −4.74% |
| Population 4,096 rows | 16 | −8.12% | 2 | −5.74% |
| Population 16,384 rows | 16 | −9.65% | 3 | −5.13% |
| Population 65,536 rows (extension) | 2 | −19.69% | 0 | −18.13% |
| Precision 2-bit | 25 | −6.56% | 6 | −6.08% |
| Precision 4-bit | 25 | −8.23% | 4 | −5.98% |
| Workers 1 | 24 | −2.80% | 8 | −3.35% |
| Workers 8 | 26 | −14.47% | 2 | −15.89% |
| Geometry isotropic | 14 | −6.79% | 4 | −9.07% |
| Geometry clustered | 12 | −10.48% | 0 | −5.29% |
| Geometry anisotropic | 12 | −5.97% | 4 | −3.11% |
| Geometry near-tied | 12 | −5.34% | 2 | −5.72% |

Lifecycle (12 pairs, median direct/baseline): encode+serialize+reopen −9.85%; end-to-end verified lifecycle −11.45%; file hash and cross-open −12.49%.

Allocation (14 cells): requested-allocation reduction by population 256 rows 56.8%, 4,096 rows 53.8%, 16,384 rows 47.6%, 65,536 rows 48.8%. Peak-increment reduction is 31.0% at 256 rows and about 48–49% at larger populations. Workers 1: 48.5% requested, 49.0% peak. Workers 8: 54.0% requested, 48.3% peak.

## Limits that bound the latency reading

- **Single V04 run.** No repetition on the same binaries and conditions.
- **Small cells are noise-dominated.** Example: near-tied, 256 rows, 2-bit, 8 workers. Baseline calls ranged 1.0 to 9.1 ms, and the cell ratio of 0.53 sits beside only 4 of 7 paired wins. Small-population strata are weak evidence for magnitude.
- **Drift across the run.** Median ratio by time quartile: 0.929, 0.918, 0.899, 0.891. The effect is larger later in the run. This is an observed trend. Its cause was not tested, and it is not attributed to cache, scheduling or environment.
- **Order not balanced but not biasing.** 146 direct-first and 196 baseline-first pairs. Medians: 0.906 and 0.924.
- **Cause of the V03/V04 sign reversal not identified.** Not tested here. Candidate explanations (build or dependency differences, machine state, run conditions) are not established by this evidence.
- **Memory measures are logical allocator bytes**, not physical memory traffic. Process memory was sampled coarsely; no RSS or private-bytes reduction is claimed.
- **Run-time memory floor:** the free physical-memory guard (2 GiB) never tripped. Minimum free memory recorded across protected timing commands was 4.74 GiB.

## Relationship to V03

V03 remains non-promotable, unmodified, and is linked as historical context only. V03 figures appear here as reference comparisons, not pooled measurements. No integration, deployment, production qualification or EQ1B authority is granted.
