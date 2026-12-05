# RG01 Native Developmental Census · Closeout V01

Status: **EXECUTED ONCE PER PASS (A, B, C; 288 invocations). Stage 7 DEFERRED. Mechanical stages 1 to 6 complete. Not a confirmatory result, intervention qualification, B1 audit or G1/G2/G3 pass.**

## 1. Execution

- Reference: `ROB04-NATIVE-W1H32-R0-RG01` (bounded functional parity; historical identity unresolved, as recorded).
- Native binding: `build_v3(passages, true, V3Config::v3_ab())`, `AcqV01Config::gen_acq_v02()`, `ExactLimit(150)`, menu depth 24, delivery 24 items / 32,768 bytes / 1,500 tokens, IDX-R0 `NestedIdx`.
- Workload: 12 development roots, 96 development formulations per pass, 96 × 3 = 288 invocations. Each pass ran once. No retries and no reruns.
- Packet: `packets/v02/census_runtime_dev_v02.json` (fixed 256-token windows, zero overlap). Identities in `execution_receipt.json`.
- Executable: `census_run.exe`, `census_packet_v02.exe`, `census_w1h32.exe`, all from locked offline release builds. Hashes in `execution_receipt.json`.

## 2. Parity and determinism

- Declared comparison (qid, refusal, menu, delivered): A vs B 0 mismatches; A vs C 0 mismatches; 96 queries in each pass.
- Stronger check, measured but not declared: A and B agree on every field except timing.
- Pass C stage fields are recorded only in C. Pass A and B stage fields are empty.

## 3. Resource measurement (unisolated, single run each)

- Index construction (12 roots): about 101 ms in Pass A.
- Query time in Pass A: acquisition about 4.3 ms, select and pack about 0.75 ms, across 96 queries.
- Pass C total wall time was lower than Pass A (97 ms against 109 ms). This is run-to-run variance. No instrumentation-overhead claim is made.
- The counting allocator is present in all passes. Its overhead is unisolated and is reported as such.
- Private and resident memory are unavailable. Not inferred.

## 4. Boundary atlas (observed, not causal)

- **Refusals:** none in the 96 formulations. Empty and over-32-token refusals were exercised only in the synthetic smoke test.
- **Delivery budget:** the normalised 1,500-token budget is the binding constraint. Every answer's raw delivered tokens are at most 1,487. The mean is 1,287. Each answer delivers 2 to 6 windows, and most deliver 5 or 6.
- **Not binding:** the 24-item menu and delivery limits, and the 32,768-byte limit. The largest delivery is 10,886 bytes.
- **Candidate and admission stages:** touched, scored, admitted inventory and structural selection all have the same mean size. The admitted inventory is about 16 items on average.
- **Evidence (mechanical):** of 78 quote-by-formulation evaluations (39 quotes, two formulations each), 50 had every covering window delivered. 10 were lost at the scored stage and 18 at the delivered stage.
- **Cross-window evidence:** 6 of the evaluations span multiple windows. 2 of those were not fully delivered.

## 5. Negative-data ledger

- 28 quote-by-formulation rows where the covering windows were not all delivered. Full list in `negative_data_ledger.json`.
- Mechanical only. No row is a semantic judgment.

## 6. Stage 7 (evidence assessment): DEFERRED

- No semantic assessment has been prepared or made. The evaluator contract in `contracts/EVALUATOR_CONTRACT_DEV_V02.md` is unchanged.
- The owner directive made Stage 7 non-blocking for Stages 1 to 6. Garage Claudia's assessment was not prepared before execution, so it is deferred.
- **Mechanical delivery is not semantic sufficiency.** The 50 fully delivered evaluations do not show that the evidence supports the obligation. Obligations `q1` and `q2` remain unassessed.

## 7. Scientific findings (observed)

1. At native V3-AB settings with 256-token windows, the delivery budget, not the item count, limits the native reference. Most answers saturate the 1,500-token budget at 5 or 6 windows.
2. Mechanical evidence delivery is incomplete for roughly one third of the quote-formulation pairs in this developmental set (28 of 78).
3. Losses occur at two points: 10 before the scored stage, and 18 after scoring at delivery.
4. Two of six cross-window spans are only partly delivered. This is a limitation of the windowed representation for these spans.

These are boundary observations. They do not identify causes. Whether the budget or the window size produces the losses is not tested here.

## 8. Recommended follow-up (separate authorisation required)

- A dedicated analysis of the 18 delivered-stage losses and the 10 scored-stage losses, to see whether they track budget saturation or window boundaries.
- A semantic assessment of the 78 evaluations under Stage 7, once an assessor is available. Report it separately from mechanical results.
- Any change to window size, delivery budget or formulation is a new experiment and is not authorised here.

## 9. Disposition

`EXECUTED_CENSUS_MECHANICAL_COMPLETE__STAGE7_DEFERRED__B1_AUDIT_HOLD`

No B1 audit, V04, new intervention, NAMR, protected evaluation, canonical or production change. G1, G2 and G3 remain unpassed.

## 10. Library registration

Registered once (no retry), metadata-only, AI-only review:
- Run key: `research:run:genesis-gen-04-rob-04:20261204-rg01-native-census-v01:a001`
- 10 artifact receipts, all durable. Read-back returns all 10 artifacts with their hashes (`library-readback.json`).
- Manifest: `library-registration-rg01-census-v01.json`. Its config and source hashes are in the summary text. The schema does not accept them as object fields.
