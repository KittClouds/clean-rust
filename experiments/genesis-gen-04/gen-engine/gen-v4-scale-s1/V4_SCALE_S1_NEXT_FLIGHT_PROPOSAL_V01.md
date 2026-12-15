# GEN-V4-SCALE: evidence-ranked next-flight recommendation (for Scientist 1 and Scientist 2 review)

**Status:** recommendation only. Not authorized, not executed. No automatic promotion.
**Basis:** S1b cost attribution (`V4_SCALE_S1B_FINDINGS_V01.md`), S1a shadow equivalence (`V4_SCALE_S1A_FINDINGS_V01.md`), and the opportunity matrix v02 (`V4_SCALE_S1_OPPORTUNITY_MATRIX_V02.json`).

Two kinds of statement are kept apart below. **Measured** cost attribution is what S1b observed. **Predicted** benefit is an expectation about what an optimization would save, and nothing in S1 measured it.

## 1. Measured cost attribution (what the evidence supports)

- Exhaustive acquisition is dominated by **structural scoring** on R23 (58%), S01 (36%), LONGPROSE (80%) and the rare regime (56%).
- It is dominated by **posting traversal and accumulation** on the dense regimes (moderate 27%, mixed 45%, ubiquitous 51%, 100K mixed 68%).
- **Eligibility and candidate construction** is 28 to 36% on moderate, mixed, ubiquitous and 100K, and 11% on R23.
- **The post-scoring pool sort is at most 1.4%** in every regime.
- **Singleton posting share** is 0.75 on R23 and 0.99 to 1.00 on the dense regimes.
- The traversal stage is **not** split into first-touch reset, accumulation and reads, and the pre-scoring candidate sort is inside the eligibility stage. Neither split is measured.

## 2. Candidate ranking

| Rank | Candidate | Measured attribution that bears on it | Predicted benefit (not measured) | Risk and blocker |
|---|---|---|---|---|
| 1 | **Traversal decomposition metrology** (measurement-only): separate first-touch reset, accumulation arithmetic and posting reads inside the traversal stage; split the eligibility stage into min-df evaluation and candidate construction | Traversal is 27 to 68% on dense regimes; eligibility 28 to 36%; neither split is known | None (it is a measurement). It decides which of ranks 2 to 4 has a target | Instrumentation perturbs the path; must be feature-gated, parity-checked, and overhead-measured against C0 |
| 2 | **Singleton specialization** (isolated, single change) | Singleton posting share 0.75 (R23), 0.99 to 1.00 (dense); the S0 proof conditions hold on every tested singleton; the `cand_sc > 0` guard is required | Reduction of the traversal arithmetic on dense populations. Magnitude unknown until rank 1 splits traversal | Must not change first-touch reset or winner writes; exceptional values open; not free (reset remains) |
| 3 | **Min-df fold** (isolated) | Min-df evaluation sits inside eligibility (28 to 36% dense), split unknown | Removes a per-candidate scan of group kinds on dense populations. Magnitude depends on the min-df share, which rank 1 measures | Integer sentinel and conversion equivalence to be shadow-checked first; S1a-style shadow is cheap |
| 4 | **Q1 bounded selection** (isolated) | Post-scoring sort ≤ 1.4% everywhere; A/E small on dense regimes | Little on the measured stage. Possible effect on the pre-scoring sort, unmeasured | Ranks beyond K_A must remain available to diagnostics; the full-inventory constraint applies |
| 5 | **O1 authoritative compact representation** | Memory: 54.7 MB to 19.5 MB at 100K (allocation only). Structural scoring reads winner kind per candidate and group, and structural is 58 to 80% on sparse and small-set populations | No measured speed benefit. The decode on the structural path is a possible **cost**, not a saving | Ranks after rank 1 because decode cost on structural scoring is unknown; additive and exceptional domains still open |
| 6 | **Active-width allocation** | Memory only (about 12% at g = 28). Winner loops already iterate the active width | None measured on traversal | Low evidence of time benefit; keep as a memory-only option |
| 7 | **Windowed traversal** | Traversal is largest at 100K (68%); locality not measured | Not inferred. Posting-stage dominance does not establish bandwidth saturation or cache benefit | Tier-2 two-stream reduction and the rev-max pre-pass remain unproved; defer |
| 8 | **Lossless index representation** | Index retains 249.84 MB, 82% of total retained allocation at 100K; no index-level time measured | Unknown | No index build or decode cost measured; start with an index-only measurement |

## 3. Recommended next experiment (single, attributable)

**Rank 1: traversal and eligibility decomposition metrology (measurement-only).**

- Feature-gated timers inside the traversal loop at three boundaries: the first-touch reset branch, the accumulation arithmetic, and the posting list reads (counting by posting list, not per posting). Split the eligibility stage at the min-df call.
- Build C0 (no timers) and C1 (decomposed timers). Verify retrieval digests equal across both on every population, as in S1b.
- Measure overhead against C0 with repeats and a noise floor on every SCALE population (S1b had single replicates there).
- Output: the internal split of the 27 to 68% traversal share and the 28 to 36% eligibility share on the dense regimes.

**Why this first:** it changes no retrieval behaviour, it is cheap to run on the existing matrix, and every candidate in ranks 2 to 4 depends on which component dominates. Choosing a mechanism before this split would repeat the memory-projection reasoning that S1 was designed to avoid.

## 4. Not executed; decisions required

1. Scientist 1 and Scientist 2 disposition of S1a and S1b.
2. Authorization for the rank-1 measurement-only experiment, if the review accepts it.
3. Whether hardware counters should be attempted through an authorized unprivileged interface (currently NOT_MEASURED).
4. Whether a 100K full-protocol timing run is wanted (the preflight used a reduced protocol).

Nothing in this proposal authorizes an authoritative O1, singleton, Q1, Q2, min-df, windowed execution, index compression, or any promotion.
