# Native developmental census · finalized execution manifest V01

Status: **SUBMITTED FOR OWNER REVIEW. NOT EXECUTED. HOLD.** Census execution requires (1) owner acceptance of a new reference generation (`reference-recovery/REBUILD_RECEIPT_V01.json`), (2) freezing the instrumentation described in section 5, and (3) separate owner authority to execute. Audit hold remains.

Basis: `proposals/NATIVE_DEVELOPMENTAL_CENSUS_CONTRACT_V02.md`, with the owner's Round-3 decisions (288-invocation ceiling; passes A, B and C; development-only scope).

## 1. Population (frozen, development only)
- 12 development roots (exact identities as in the V02 contract §1).
- 48 development needs: 36 SUPPORTED-expected, 12 UNRESOLVED-expected.
- 96 development query formulations.
- Sources of truth: `b1/manifests/B1_QUERY_MANIFEST_V01.json` (partition `development`), `b1/needs/needs_T{1..4}_v01.json`.
- Excluded: audit roots, audit queries and judgments, undrawn reserves, rejected sources, protected evaluation material.

## 2. Reference
- Rebuilt parent `W1-H32 / IDX-R0`, `--features w1_active`, rustc 1.96.0, `--locked --offline`.
- Index format: IDX-R0 (`NestedIdx`); no `idx_p*` substitution.
- Historical source identity: **not reconciled**. Executable identity: **not matched to the G0 record**. Functional reference: golden 7,120 of 7,120, zero mismatches.
- Census may only run on a reference generation the owner has accepted.

## 3. Native configuration (frozen)
Feature `w1_active`; acquisition capacity 150; structural depth 24; menu depth 24; item limit 24; byte limit 32,768; normalised token limit 1,500; raw query-token limit 32; continuous admission, GAMMA and tier-2 backfill as in the parent. No NAMR, no overlay, no V03 or other feasible overlay.

## 4. Workload (exact, 288 ceiling)

| Pass | Content | Invocations | Instrumentation | Purpose |
|---|---|---|---|---|
| A | all 96 formulations, uninstrumented | 96 | none | canonical outputs |
| B | all 96 formulations, uninstrumented repeat (deterministic) | 96 | none | determinism and clean wall-time |
| C | all 96 formulations, instrumented | 96 | frozen instrumentation (section 5) | computational boundaries and resource measurement |
| **Total** | | **288** | | Ceiling. No further passes without owner authority. |

- Output parity: A and B must produce identical declared outputs per formulation; C must produce the same declared outputs as A. Any parity failure stops the census and is recorded, not repaired.
- Applicable frozen golden checks are outside this ceiling and are run as reference integrity, not as census invocations.

## 5. Instrumentation (to be frozen before execution; NOT YET FROZEN)
Not yet written or hashed. Must specify, before execution:
- counting allocator (live and peak allocations), source file and hash;
- monotonic timer source;
- memory readings (private and resident) and their availability on this platform;
- disclosed overhead: pass C versus pass A/B on the same formulations;
- explicit "unavailable" markers for any metric not measurable.

## 6. Measurements and reporting
Separate reports for: index construction, index opening, native execution, source reads, evaluator overhead, allocation, private and resident memory where available. The observation stages and first-failure-boundary rules are those of V02 §5. Unavailable internal observations stay unavailable.

## 7. Receipts (three, hashed)
Reference receipt (`REBUILD_RECEIPT_V01.json`, to be re-hashed at freeze); evaluator receipt (classification rules written before pass C); resource receipt (timings, allocations, memory, overhead, unavailability markers).

## 8. Not authorised
Execution of any pass; census on any reference not accepted by the owner; audit roots; reserves; NAMR; feasible overlays; V04; canonical or production change.
