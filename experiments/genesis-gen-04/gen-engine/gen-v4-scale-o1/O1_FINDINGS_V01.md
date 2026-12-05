# GENESIS O1 findings (V01)

**Status:** evidence for Scientist review. Proposed, not promoted. No candidate adopted as canonical. Parent: O-SEL-1. Canonical GEN untouched (25 of 25 files match pre-run manifest, post-run check).

## 1. What was built

Authoritative compact winner storage: one `u8` ordinal per winner slot (`0` = unmatched, `k+1` = expansion position `k`) plus per-query descriptors (`desc_kind`, `desc_qual`) built once per query from the group items. Queries with any additive group (M04.1b fragment credit) fall back to the historical `WinnerKind` / `f32` arrays for the whole query, allocated on demand and reclaimed by the next compact query. Source: `experiments/genesis-gen-04/gen-engine-scale-o1/src/direct_runtime.rs`.

## 2. Correctness

| Check | Result |
|---|---|
| Authoritative parity, reference vs compact (`counting_pass_rows` digests) | 72,520 fields, 0 mismatches (8 populations, both admissions where run) |
| Shadow compact transitions vs historical storage | 782,128,360 checks; 0 kind, occupancy, score or quality mismatches; shadow digests equal reference in 72,520 of 72,520 fields |
| `gen-golden verify` (canonical golden record) | 7,120 checked, 0 mismatches, reference and compact builds |
| Feature test suites | 67 passed, 0 failed in each of default, `o1_compact`, `o1_shadow,o1_counters`, `o1_compact,o1_counters` |
| Lifecycle fixture (v02, 9 steps, 6 builds) | 180 digest fields, 0 mismatches. Fallback exercised on 4 queries; compact on 3; refused oversize query refused with no winner state change |

## 3. Defect controls (partial; one control not detected)

- **C1 (ordinal offset, `k` instead of `k+1`):** detected in 14 of 14 population runs, with kind mismatches on every population that contains groups with winners (e.g. ubiquitous 53,724,245; R23 180,860). Detection is population-specific in magnitude but present everywhere it could be.
- **C2 (kind-only quality decode):** **not detected on any population (0 of 14 runs).** No population produced a group where two same-kind expansions carry different qualities with the later one winning. No engine-level trigger was built in this flight. The C2 instrument has therefore not been shown to fire. This is an open gap, not a pass.

## 4. Fallback

No SCALE, R23, S01 or LONGPROSE population contains additive groups, so fallback never runs on them. The lifecycle fixture is the only engine-level evidence for fallback. Its first version (v00, `dataSource` camelCase) formed no compound span, because the compound scanner admits only `-`/`_` separators, so it exercised no fallback; that run is kept as `O1_FIXTURE_v00` evidence and is not a pass. v02 uses `data-source`.

## 5. Resources

- **Per-query allocation:** identical between reference and compact on all 5 populations, for both retrieval and observation paths (10 rows; calls and bytes equal). Compact storage does not add churn.
- **Resident winner state:** historical 12 bytes per slot (8 `WinnerKind` + 4 `f32`) versus compact 1 byte per slot. The 8-document fixture confirms the layout exactly: predicted saving 2,816 bytes, measured 2,816 bytes.
- **Projected resident saving:** 11 bytes per slot, i.e. 3,520,000 bytes (3.36 MiB, 3.52 MB) at 10,000 documents and 35,200,000 bytes (33.6 MiB, 35.2 MB) at 100,000. These are layout projections, not measurements at scale.
- **Fixed cost:** descriptors 3,840 bytes per workspace.

## 6. Timing (six paired blocks, continuous admission, five sweeps per process)

Statistic: mean over five arms of per-arm acquisition p50. Reduction is reference minus compact over reference (positive = faster). Classifier stated in `O1_TIMING_RESULTS_V01.json`.

| Population | Median reduction | Blocks + / − | Reference spread | Compact spread | Disposition |
|---|---:|---:|---:|---:|---|
| 10K moderate | −1.45% | 2 / 4 | 19.0% | 29.8% | NO_RESOLVABLE_REGRESSION |
| 10K ubiquitous | +1.16% | 4 / 2 | 20.9% | 26.7% | NO_RESOLVABLE_IMPROVEMENT |
| 10K mixed | +6.27% | 3 / 3 | 18.9% | 32.3% | MEASUREMENT_INCONCLUSIVE |
| 10K rare | −12.03% | 2 / 4 | 52.7% | 37.2% | MEASUREMENT_INCONCLUSIVE |
| 100K mixed | +26.88% | 6 / 0 | 39.9% | 18.9% | NO_RESOLVABLE_IMPROVEMENT |

Interpretation:

- No population is a resolved change under the classifier.
- The 100K mixed block medians are positive in all six blocks, but the reference spread (39.9%) is larger than the median, so the rule does not resolve it. The direction is recorded, not claimed.
- Contemporaneous spreads (19–53%) are far above the 11% spread of the DFG flight. The cause was not measured. Background load on this machine was not controlled or recorded during the run, and the spread is the main limit on this timing evidence.
- The classifier is a reconstruction. The O1 lock text is not on disk, and the consolidated appendix was used as the controlling text as directed. The thresholds (3.6%) match the reused DFG rule; the rule that maps spread to disposition is stated explicitly in the results file so it can be audited or replaced.

## 7. Verification boundaries that carry forward

- Rule-level encode/decode and boundary fixtures were not built in this pass.
- Engine-level trigger for C2 was not built.
- Fallback is not exercised on any SCALE population. Its only engine evidence is the 9-step fixture.
- Payload bytes, attachment decisions and adaptive delivery profiles are not separately digested (inherited gap).
- Notebook provenance for the O1 lock was not accessible; this is recorded as a discrepancy, not resolved.

## 8. Discrepancies recorded

1. The O1 consolidated lock text is not present on disk. The consolidated appendix was used as the controlling text, per the owner's direction.
2. Output location: the flight tree is `gen-engine-scale-o1` (sibling of `gen-engine`). Deliverables are in `gen-engine/gen-v4-scale-o1/` as the owner specified. Raw population outputs (176 files, 139 MB) stay in the flight tree and are hashed in the manifest.
3. The lifecycle fixture was rewritten on disk during the run (v1 to v2, adding build identity via `build.rs`). All six fixture binaries were rebuilt from the current source; v02 results are the ones reported. v00 and v01 raw outputs are retained for audit.
4. Some per-scratch counters from the earlier O1 analysis were read from the wrong JSON level; the corrected read is the one used here.

## 9. Disposition (for Scientist review)

Correctness: pass on every check that ran. Defect coverage: C1 yes, C2 no. Resource: per-query neutral, resident saving exact on fixture and projected at scale. Timing: no resolved change. Recommend the Scientists decide whether O1 is accepted as a correctness-and-memory result with C2 open, or whether a C2 trigger and a quiet-machine timing repeat are required before disposition. See `O1_NEXT_FLIGHT_PROPOSAL_V01.md`.
