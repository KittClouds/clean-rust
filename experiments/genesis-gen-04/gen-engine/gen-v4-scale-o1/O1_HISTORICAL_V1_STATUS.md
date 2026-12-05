# O1 historical v1 measurements (unqualified)

**Status:** preserved as unqualified historical evidence. Not overwritten. No missing provenance is inferred.

## What is v1

Measurements produced before the build-identity repair, from binaries whose receipts do not carry `build_identity` (verified by search: no `build_identity` key in the population, timing or allocation JSON files).

| Evidence | v1 location | Qualification |
|---|---|---|
| Population digests and shadow / defect counts | `gen-engine-scale-o1/raw/o1_*.json` (106 files) | unqualified; not repeated |
| Timing matrix (three-plus-three grouping) | `gen-engine-scale-o1/raw/timing/` | unqualified; superseded for decisions by V02 |
| Allocation (SCALE populations) | `gen-engine-scale-o1/raw/alloc/` | unqualified; V02 rerun reproduces it exactly |
| Fixture v00 (camelCase, no fallback) | `raw/o1_fixture_v00_*.json` | failed attempt; no identity |
| Fixture v01 (corrected queries, no identity) | `raw/o1_fixture_v01_*.json` | superseded; no identity |
| Fixture v02 (identity, pre-final source tree) | `raw/o1_fixture_v02_*.json` | identity present; source tree differs from final; digests reproduced exactly by the final receipts |

## What was not repeated

- Shadow and defect-control population runs (v1 only). Retrieval source hashes are unchanged since the manifest (`direct_runtime.rs`, `pipeline.rs`), so the repair did not change retrieval behaviour. These counts are reported as unqualified historical evidence for Scientist review.
- Feature test suites (67/67 in four configurations, run before the repair). Not repeated per the owner's instruction.

## What is qualified (V02)

- Fixture v2 receipts with feature switches, executable path and SHA-256, and build-time source identity: `O1_FIXTURE_V2_FINAL_*.json`.
- Lifecycle with observation: `O1_LIFECYCLE_V3_*.json`.
- Timing matrix: `O1_TIMING_RESULTS_V02.json`.
- Parity from the timing matrix: `O1_QUALIFIED_PARITY_V02.json`.
- Allocation: `O1_ALLOCATION_RESULTS_V02.json`.
- Golden verification rerun on the final binaries: 7,120 checked, 0 mismatches (reference and compact).
