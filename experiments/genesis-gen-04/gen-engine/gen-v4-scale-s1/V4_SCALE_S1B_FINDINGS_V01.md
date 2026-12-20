# GEN-V4-SCALE-S1b: sub-stage metrology (findings)

**Status:** S1b complete for its declared populations. Stop for Scientist 1 and Scientist 2 review. No optimization was implemented or promoted.
**Parent:** `research:run:genesis-v4-scale-s0:state-anatomy:20261201T161351Z` (S0). S1a accepted within shadow-equivalence scope.
**Tree:** `gen-engine-scale-s1b-bound/` (V4-01B tree `a71af90d…`, plus feature-gated stage marks `s1_timers` and counters `s1_counters`; both features off in C0). Diff: `diagnostics/S1B_INSTRUMENTATION_PATCH_V01.diff`.

## 1. Dispositions

| Question | Qualification | Exploration |
|---|---|---|
| Acquisition stage attribution (exhaustive and depth-limited arms, 8 populations) | PARTIAL | Mechanism characterized |
| Posting traversal decomposition (first-touch reset vs accumulation vs reads) | NOT TESTED (not separable without new timers) | Preliminary |
| Instrumentation overhead | Characterized as not separable from run-to-run variation (C1); small positive shift for C2 counters on SCALE | Mechanism characterized |
| Titled R23 baseline | ESTABLISHED (reference, not a qualification) | Mechanism characterized (reference) |
| O1 authoritative compact representation | NOT TESTED | Mechanism characterized (S1a) |
| Singleton specialization | NOT TESTED | Preliminary (coverage and traversal share measured; benefit not) |
| Q1 bounded acquisition selection | NOT TESTED | Preliminary (sort share small) |
| Minimum-df fold | NOT TESTED | Preliminary (eligibility share measured; min-df split not) |
| Active-width allocation | NOT TESTED | Mechanism characterized (memory only) |
| Windowed traversal | NOT TESTED | Preliminary |
| Lossless index representation | NOT TESTED | Unexplored |

Qualification and exploration are reported independently. A characterized cost attribution does not qualify an optimization.

## 2. Input identity

- Titled R23: corpus file `G4V2_CORPUS_V01.json` (200 documents, 200 titled), loaded with titles and texts from the same file as the correctness verifier. Passage digest FNV-64 `a3ab173195f53fa1`, recomputed identically by the harness and by Python.
- Queries: `QUESTION_SET_R23_FROZEN.json`, 60 queries, Q43 refused (`QueryTooLarge`) in every arm and build.
- Historical title-stripped V4-01B timing (`gen-v4-01b/raw/timing/timing_r23.json`) is unchanged and is **not** merged with these measurements.

Detail: `V4_SCALE_S1B_INPUT_IDENTITY_V01.json`.

## 3. Titled R23 baseline (C0 clean build; two replicates; rotated arms; 5 repeats × 31 sweeps)

Acquisition p50 (µs), replicate 1 / replicate 2; end-to-end p50 (acquisition + select + pack):

| Arm | Acquire p50 | End-to-end p50 | Acquire p95 (rep 1) | Acquire p99 (rep 1) |
|---|---|---|---:|---:|
| A0 V3-A, depth 10 | 57.4 / 57.8 | 68.3 / 69.5 | 124.5 | 334.9 |
| A1 V3-AB, depth 24 | 73.8 / 71.7 | 105.2 / 103.1 | 224.4 | 607.9 |
| A2 exhaustive | 98.7 / 103.6 | 147.0 / 155.0 | 257.2 | 662.2 |
| A3 competitive top-10 | 75.3 / 72.2 | 105.2 / 101.4 | 193.0 | 494.7 |
| A4 competitive top-24 | 95.5 / 97.8 | 138.9 / 143.5 | 186.3 | 428.8 |

Candidate counts: 590 / 1,414 / 3,268 / 1,452 / 2,522, identical to the correctness verifier. Cold first-query times and the full percentile set are in `V4_SCALE_S1B_R23_TITLED_BASELINE_V01.json`.

The titled acquisition medians are higher than the historical title-stripped medians (for example A2 81.1 µs historical, about 99 µs titled), consistent with the additional title tokens in the index. The historical figures remain as recorded.

Acquisition cost follows the number of structurally scored candidates: about 57 µs for A0 (590 scored), 73 µs for A1 (1,414) and 99 µs for A2 (3,268) on the first replicate's medians. Competitive arms return scalar prefixes; delivery is measured identically for every arm, and matched-delivery performance is not claimed.

## 4. Stage attribution (C1 stage-timed build, exhaustive arm A2, paired share of acquisition, median)

| Stage | R23 titled | S01 | LONGPROSE | SCALE 10K rare | SCALE 10K moderate | SCALE 10K mixed | SCALE 10K ubiquitous | SCALE 100K mixed (preflight) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Query parsing and group construction | 15.7% | 35.3% | 7.4% | 13.1% | 2.5% | 1.3% | 0.5% | 0.2% |
| Posting traversal and winner accumulation | 11.0% | 9.9% | 5.4% | 11.7% | 26.7% | 45.1% | 50.8% | 67.6% |
| Eligibility and candidate construction | 11.3% | 10.9% | 3.7% | 8.9% | 35.8% | 29.3% | 28.2% | 29.0% |
| Structural scoring, bound and competition | 57.7% | 35.7% | 79.8% | 55.5% | 29.3% | 20.5% | 19.4% | 2.7% |
| Acquisition sort (pool_scored) | 1.2% | 1.4% | 0.7% | 0.5% | 1.3% | 0.6% | 0.3% | 0.0% |
| Structural finish and ordering | 1.6% | 1.7% | 1.0% | 8.3% | 3.2% | 1.4% | 0.7% | 0.1% |
| Unassigned (per-sample remainder) | 0.9% | 2.5% | 0.5% | 0.9% | 0.3% | 0.1% | 0.1% | 0.0% |

Method: each sample's stage interval divided by that sample's acquisition time; the table reports the median of those paired shares. Stage absolute distributions are in `V4_SCALE_S1B_STAGE_MEASUREMENTS_V01.json`. Menu selection and packing are harness-level and lie outside acquisition.

Reading the table:

- **Structural scoring dominates exhaustive acquisition on R23, S01, LONGPROSE and the rare regime** (36 to 80%). It is small on the dense regimes (3 to 29%), where posting work and candidate construction dominate.
- **Posting traversal and accumulation dominate the dense regimes** (27 to 68%) and the 100K mixed preflight. This stage is not separated into its first-touch reset, accumulation and read components, so its internal split is unknown.
- **Eligibility and candidate construction** is large on the moderate, mixed, ubiquitous and 100K regimes (28 to 36%). It includes the pool-candidate sort and min-df evaluation inside `v3_build_pool`, which are not separated from it.
- **The pool sort after scoring is at most 1.4%** of exhaustive acquisition in every regime. Bounded selection's direct target in this position is therefore small. The pre-scoring candidate sort inside the eligibility stage is not separated, so this statement covers only the post-scoring sort.
- **Query parsing and group construction is 35% on S01**, where long compound queries are common. It is minor on the synthetic regimes.

Depth-limited arms follow the same pattern with the structural share scaled by their scored count (see the artifact).

## 5. Physical workload coordinates (C2 counters; exhaustive arm; one replicate; refused Q43 excluded)

| Population | P (postings) | T (touched first-events) | H (occupied slots) | W (winner updates) | E (eligible) | A (admitted) | S (scored) | singleton posting share |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| R23 titled (59 queries) | 40,799 | 10,311 | 36,172 | 36,351 | 3,268 | 3,268 | 3,268 | 0.747 |
| S01 (40) | 5,822 | 2,816 | 4,481 | 4,557 | 1,161 | 1,161 | 1,161 | 0.473 |
| LONGPROSE (36) | 20,989 | 3,364 | 11,162 | 11,370 | 1,570 | 1,570 | 1,570 | 0.008 |
| SCALE 10K rare (200) | 34,020 | 21,600 | 24,308 | 24,310 | 21,600 | 21,600 | 21,600 | 0.429 |
| SCALE 10K moderate (200) | 627,763 | 522,577 | 627,763 | 627,763 | 373,697 | 30,000 | 30,000 | 1.000 |
| SCALE 10K mixed (200) | 3,483,216 | 1,685,872 | 3,482,888 | 3,482,892 | 242,125 | 28,746 | 28,746 | 0.9998 |
| SCALE 10K ubiquitous (200) | 10,744,849 | 1,999,586 | 10,744,849 | 10,744,849 | 1,318,601 | 30,000 | 30,000 | 1.000 |
| SCALE 100K mixed (200, preflight) | 37,232,735 | 17,052,887 | 37,230,525 | 37,230,525 | 2,336,613 | 30,000 | 30,000 | 0.9999 |

Derived: `T/N` 0.87 (R23), 0.93 (LONGPROSE), 0.84 (mixed), 1.00 (ubiquitous); `A/E` 1.00 (R23 and LONGPROSE, cap not binding), 0.12 (mixed), 0.023 (ubiquitous), 0.013 (100K). Winner updates per occupied slot are 1.00 (within 0.5% on R23, where one replacement path is active).

Consistency: the R23 counters equal the S0 probe (P 40,799, H 36,172, W 36,351). The first-touch count equals the engine's touched diagnostic on all 59 accepted queries. For Q43 the engine diagnostic is stale from the previous query; refused rows are therefore excluded from every sum.

Not exported for competitive arms A3 and A4: structural attempts and exclusions (their scored counts are exported).

## 6. Instrumentation overhead

Same harness and protocol in C0, C1 (stage marks) and C2 (counters). Differences of the acquisition p50 relative to C0:

| Population | C1 − C0 (acquire p50, A2) | C2 − C0 (acquire p50, A2) | C2 − C0 (A0) |
|---|---:|---:|---:|
| R23 titled (2 replicates) | −3.5% | +2.5% | −11.5% |
| S01 | −9.1% | −11.8% | −2.5% |
| LONGPROSE | +2.3% | +0.1% | −0.9% |
| SCALE 10K rare | −0.6% | +2.4% | +10.6% |
| SCALE 10K moderate | +1.1% | +4.5% | +2.8% |
| SCALE 10K mixed | +0.4% | +5.8% | +5.7% |
| SCALE 10K ubiquitous | +2.0% | +6.9% | +9.0% |
| SCALE 100K mixed (preflight) | −5.4% | +0.1% | +7.2% |

Findings:

- **C1 (stage marks) is not separable from run-to-run variation.** Its differences range from −9% to +2% on A2 with mixed signs, and the R23 C0 replicates themselves differ by about 5% at A2 and by up to 12% between C0 and C1 at A0. The overhead cannot be reported as a positive number from these data.
- **C2 (physical counters) shows a small positive shift on the dense SCALE regimes** (+4.5 to +7% on A2; +3 to +9% on A0), and no clear shift on R23, LONGPROSE or S01. This is the only overhead signal above the noise floor, and it is confined to the regimes with the highest per-posting counter density.
- Compile-time disabled instrumentation (C0) is the reference. Monomorphization is not treated as zero overhead; the measured C1 and C2 differences above are the evidence.

Single replicates for SCALE populations give no measured noise floor for those rows; the R23 replicate spread is the only direct estimate.

## 7. 100K mixed preflight

- Index and workspace resource preflight: the host has 34 GB of RAM. The 100K index (FOB 249.84 MB) and the scratch (54.72 MB) fit comfortably. The run used the reduced protocol (1 repeat, 5 sweeps, 200 queries).
- Result: posting traversal is 68% and eligibility 29% of exhaustive acquisition; structural scoring is 2.7%. Retrieval digests are equal across C0, C1 and C2.
- Treat the 100K row as a single reduced-protocol measurement. It is not an overhead baseline.

## 8. Limits

- Posting traversal, first-touch reset, accumulation and reads are one stage. Their split needs new per-stage timers, and the next flight proposes that measurement.
- The pre-scoring candidate sort is inside the eligibility stage and is not separated.
- Allocation calls and bytes were not measured in the S1b harness (no counting allocator). S1a's allocation-only probe covers scratch bytes.
- Hardware counters were not attempted; no authorized unprivileged interface was verified. Cache residency and bandwidth were not measured, and nothing is inferred about them from the posting-stage dominance.
- R23 latency is titled; the historical title-stripped results remain as recorded and are not merged.
- Competitive-arm structural attempts and exclusions were not exported.
- LONGPROSE is developmental only.
- The historical 7,200 assertion count was not recounted.

## 9. Decision-relevant reading

The measured costs say where time goes. They do not say what an optimization would save.

- **Structural scoring is the largest measured stage on the sparse and small-document-set populations** (R23, S01, LONGPROSE, rare). Optimizations aimed at posting traversal would not address that cost on those populations.
- **Posting traversal plus eligibility dominate the dense populations** (moderate, mixed, ubiquitous and 100K). Those populations are where singleton specialization and winner-state work would act, but the traversal stage's internal split is unmeasured.
- **Pool sort after scoring is negligible**, so Q1 and Q2 have a small measured target at the position measured here.

The predicted saving of any candidate remains a prediction and is labelled as such in the next-flight proposal.

## 10. Artifacts

`V4_SCALE_S1B_INPUT_IDENTITY_V01.json`, `V4_SCALE_S1B_STAGE_BOUNDARIES_V01.json`, `V4_SCALE_S1B_STAGE_MEASUREMENTS_V01.json`, `V4_SCALE_S1B_WORK_COUNTS_V01.json`, `V4_SCALE_S1B_INSTRUMENTATION_OVERHEAD_V01.json`, `V4_SCALE_S1B_R23_TITLED_BASELINE_V01.json`, `V4_SCALE_S1B_PARITY_V01.json`, `V4_SCALE_S1B_HARDWARE_CONTEXT_V01.json`, `V4_SCALE_S1B_RECEIPT_V01.json`. Raw measurements in `raw/final/`. Reproduce with `scripts/run_s1b_final.sh` and `scripts/s1b_build_final.py`.
