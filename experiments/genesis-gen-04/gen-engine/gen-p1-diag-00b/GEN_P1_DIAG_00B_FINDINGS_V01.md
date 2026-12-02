# GEN-P1-DIAG-00B — locality microscope, findings (V01)

**Authority:** OWNER:GO. Observational replay in an isolated tree (`gen-engine-p1b-instr/`). No canonical source changed, no retrieval scoring changed, no capacities changed, no parameter tuned. Relevance judgments were joined offline only.

**Labels:** VERIFIED (checked against frozen records or replay parity), MEASURED (computed here), CORRECTED, INFERRED, UNOBSERVABLE, BLOCKED_BY_TELEMETRY, NOT_TESTED.

## 0. Disposition

**LOCALITY_SIGNAL_MIXED**, with a redundancy caveat. Locality (L1 at 64 tokens) does not show a consistent incremental signal across populations. The sign of the coverage-matched signal reverses between S01 and R23, and the signal does not translate into fixed-budget admission headroom. Redirect effort toward the Tier-2 admission budget, which is the constraint the six named failures actually sit behind (§6). **No operator is nominated.** No qualification or adoption is implied.

## 1. Replay integrity

| Check | Result |
|---|---|
| R23 menus and deliveries, four arms, 60 questions, against frozen Gate 4 run | 0 mismatches (VERIFIED) |
| R23 candidate tier sets, four arms | 0 mismatches (VERIFIED) |
| S01 top-10 lists, four arms, 40 queries, against registered S01 results | 0 mismatches (VERIFIED) |
| Historical golden digests (`gen-golden verify`) | 7,120 checked, 0 mismatches (VERIFIED) |
| Instrumented versus uninstrumented | The export is taken after acquisition and before menu selection. Equality with the uninstrumented frozen outputs above shows no behavioural change. |
| Diagnostic overhead | **NOT_TESTED.** The whole replay (eight population-arm passes including export) ran in 0.9 s on one host. Overhead was not timed separately. |

## 2. Observations

- 52,508 candidate observations (`GEN_P1_DIAG_00B_OBSERVATION_LEDGER_V01.json`): every touched candidate, with grades, tiers, eligibility, inventory, selection, menu, delivery, L1–L4 at 32, 64 and 128 tokens, and ledger features.
- Positions are canonical (`DensePos`: field, position, segment). No new tokenizer was used.

**Coordinate deviations (CORRECTED vs the directive):**
- **L1 is in credit units, not normalised.** The engine's coverage denominator is not reproduced by the exported credits. The implied denominator (total credit ÷ coverage) varies within a query by a median relative spread of 0.89 (S01) and 0.92 (R23). The engine's per-group weights are not exported, so coverage-normalised L1 is BLOCKED_BY_TELEMETRY. Within a query, the ordering in credit units is what Tests A–D use.
- **Existing positional coherence components are not exported.** Test B therefore cannot test incremental information against coherence (BLOCKED_BY_TELEMETRY).
- **Identifier correspondence** is recorded as winner kind (compound, alias, morph, stem, lexical). It is not separately stratified (NOT_TESTED).

## 3. Measurements

### Test A — witness reversal (primary: L1 at 64 tokens)

Witnesses: eligible-but-not-admitted relevant candidates (GEN-ACQ v02: Tier-2 eligible under the frozen gates, not admitted). Competitors: admitted Tier-2 candidates in the same query.

| Population | Relevance | Pairs | Favorable (witness higher) | Unfavorable | Ties | Pooled favorable rate |
|---|---|---:|---:|---:|---:|---:|
| S01 | ≥ 1 | 151 | 24 | 127 | 0 | 0.16 |
| S01 | ≥ 2 | 44 | 12 | 32 | 0 | 0.27 |
| R23 | ≥ 1 | 225 | 25 | 197 | 3 | 0.11 |
| R23 | ≥ 2 | 19 | 4 | 15 | 0 | 0.21 |

Most comparisons go the wrong way. Locality would rank the excluded witness above its competitor in only 11–27% of pairs. Sample sizes at ≥ 2 are small (19 and 44 pairs).

### Test B — incremental information

- **Marginal concordance** (relevant versus non-relevant candidates): L1 is comparable with global coverage (S01 ≥ 2: L1 0.927, coverage 0.938; R23 ≥ 2: L1 0.967, coverage 0.973). **L1 is largely redundant with coverage on marginal comparisons.** (MEASURED.)
- **Coverage-matched concordance** (pairs whose coverage differs by ≤ 0.01, the stratification that matters for incremental value):

| Population | Relevance | Pairs | L1 at 64 | L1 at 32 | L1 at 128 | L2 at 64 |
|---|---|---:|---:|---:|---:|---:|
| S01 | ≥ 2 | 179 | **0.335** | 0.358 | 0.330 | 0.503 |
| S01 | ≥ 1 | 634 | 0.463 | 0.476 | 0.461 | 0.502 |
| R23 | ≥ 2 | 243 | **0.634** | 0.634 | 0.630 | 0.424 |
| R23 | ≥ 1 | 1,818 | 0.583 | 0.609 | 0.582 | 0.367 |

Concordance above 0.5 favours the relevant candidate. **The sign reverses between S01 and R23 at every window length.** On S01, locality orders matched-coverage relevant candidates below non-relevant ones. On R23 it orders them above. No single direction holds across populations, so the result is mixed (MEASURED; sensitivity stable across 32, 64 and 128 tokens).

Matched-group strata (1, 2, 3+) are in the locality results file; the matched-group count is a separate observed property and was not used to adjust the coverage-matched result.

### Test C — preservation controls

Threat rate: the fraction of (successful relevant witness, admitted non-relevant candidate) pairs in which the non-relevant candidate has higher L1.

| Population | Relevance | Pairs | Threat rate |
|---|---|---:|---:|
| S01 | ≥ 1 | 648 | 0.16 |
| S01 | ≥ 2 | 442 | 0.13 |
| R23 | ≥ 1 | 1,571 | 0.28 |
| R23 | ≥ 2 | 602 | 0.13 |

If L1 were used for ordering, between 13% and 28% of successful witnesses would be outranked locally by non-relevant admitted candidates. **Locality would threaten successful decisions as often as it recovers failures.** (MEASURED.)

### Test D — fixed-budget shadow selection (GEN-ACQ v02 only; offline)

Gates, tier boundaries and capacity are preserved. The eligible Tier-2 set is ordered by L1 at 64 tokens, with ties broken by pool key and then by document. The actual candidate capacity per query is used. Capacity invariant: **0 violations** in all four populations (reconstruction of the engine's admission verified).

| Population | Relevance | Strong recovered | Strong displaced | Net strong | Non-relevant admissions (actual → shadow) | Regressions | Unchanged queries |
|---|---|---:|---:|---:|---|---:|---:|
| S01 | ≥ 2 | 2 | 2 | **0** | 215 → 215 | 1 | 6 / 40 |
| S01 | ≥ 1 | 3 | 2 | +1 | 204 → 203 | 1 | 6 / 40 |
| R23 | ≥ 2 | 1 | 1 | **0** | 178 → 178 | 1 | 25 / 59 |
| R23 | ≥ 1 | 4 | 12 | −8 | 156 → 164 | 9 | 25 / 59 |

**The shadow ordering does not increase strong admissions.** Net strong change is zero on the strong definition in both populations. The ≥ 1 result on R23 is negative. Admission from locality alone is not a delivery improvement, and no end-to-end claim is made.

**The six named R23 failures** (all eligible, none admitted by the actual policy): the shadow ordering admits **one** of them (Q30 / G4V2-DOC-027). The other five remain excluded (Q05 / 027, Q10 / 057, Q51 / 009, Q55 / 037, Q56 / 199). Q30 / 027 is a recovery, and it is the only strong recovery on R23 (MEASURED).

## 4. Interpretation

- **Locality is redundant with coverage on marginal comparisons** (Test B, first table).
- **Where coverage is held level, its sign is inconsistent across populations** (Test B, second table). Neither population supports a positive operator.
- **The incremental signal does not survive fixed-budget admission** (Test D). Net strong change is zero.
- **Locality threatens successful decisions** about as often as it helps failed ones (Test C).
- **The actual failures are capacity and eligibility outcomes** (B1–B4 classes, Stage A), which locality ordering does not touch.

## 5. Preservation of negative and mixed results

Negative (Test A: most comparisons unfavourable), mixed (Test B3: sign reverses), and null (Test D: net zero) results are all kept. None was dropped.

## 6. Where the evidence points

- The binding constraint for the six named failures is the **Tier-2 slot budget**. Ordering by any feature within the same budget recovers at most one of six, and it displaces others. The G0 finding that raising capacity alone is inefficient still holds.
- **Smallest justified intervention:** none to implement as a retrieval operator. The results do not justify a locality operator (LOCALITY_SIGNAL_MIXED, not OPPORTUNITY). The next engineering step that the evidence supports is an **admission-budget investigation** on fresh material with the three-arm Tier-2 test already recommended in G0 (cap 0, cap 10, cap at the delivery budget, frozen gates). That is a separate authorization.
- If locality is to be reconsidered, the measurement gaps come first: export the existing positional coherence components (for Test B), and the engine's per-group coverage weights (for a normalised L1). Both are additive read-only accessors and are Stage B work.

## 7. Limitations

1. Two populations, one engine family, with small n at the strong level (S01 179 coverage-matched pairs; R23 243). Results describe these populations only.
2. The coverage denominator is not reproduced, so L1 is in credit units (§2).
3. Coherence and identifier-correspondence strata are not tested (§2).
4. Test D reconstructs the Tier-2 gates and capacity from the exported ledger. The capacity invariant holds in every population, which validates the reconstruction for the arms tested.
5. R23 is an exposed, AI-annotated population. S01 is exposed developmental material. The six-failure check is not independent validation: the failures were selected because they were failures.
6. Relevance was joined offline. The replay did not read judgments.
