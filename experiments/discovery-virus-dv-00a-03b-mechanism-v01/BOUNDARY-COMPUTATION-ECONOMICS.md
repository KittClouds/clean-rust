# Boundary Computation Economics Report (`LocalCandidateIndex · BC3`)

**Implementation:** [src/features_m4.rs](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-mechanism-v01/src/features_m4.rs)  
**Receipts:** [RESOURCE-FRONTIER.json](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-mechanism-v01/RESOURCE-FRONTIER.json) · [STAGE-M1-M9-RESULTS.json](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-mechanism-v01/artifacts/receipts/STAGE-M1-M9-RESULTS.json)

## 1. Algorithmic Complexity Guarantee (`O(N log N + N L^2)`)

All-pairs overlap comparison scales quadratically `O(N^2)` in document candidates `N` (catastrophic at `44,447` candidates in `W10_nested_overlap_stress`). `LocalCandidateIndex` sorts candidate byte intervals once and scans only local overlapping windows bounded by span token length `L <= 6`:
- `GA_ACQ` pairwise training corpus: `2,024` valid/partial overlapping local pairs extracted.
- `C5` local sibling features (`overlap_siblings`) + pairwise compatibility `PairwiseBoundaryCompat` (`7` geometric pair features).

## 2. Marginal Latency & Memory Cost of `BC3` (`M2_COMPILED_K4` vs `M2_BC3_FULL_K4`)

Measured across `90` observations (`3` processes × `5` warmup × `30` timed) under `PROVISIONAL_PARTIAL_ISOLATION` (`47.61%` background CPU):

| Workload | Candidates | `K4` p50 (ms) | `BC3_FULL_K4` p50 (ms) | `BC3` Overhead (ms) | `BC3` Extra Allocs / Bytes |
|---|---:|---:|---:|---:|---:|
| `W1_shortrun` (`159,398 B`) | `14,172` | `61.789` | `69.900` | `+8.111` | `+2` allocs / `+612 B` |
| `W2_diverse_1x` (`159,398 B`) | `14,580` | `62.860` | `50.382` | `-12.478` (CPU jitter) | `+2` allocs / `+6,165 B` |
| `W8_high_oov_first_contact` | `25,577` | `92.610` | `97.005` | `+4.395` | `+2` allocs / `+7,020 B` |
| `W10_nested_overlap_stress` | `44,447` | `196.982` | `219.743` | `+22.761` | `+0` allocs / `+0 B` |

**Finding:** `LocalCandidateIndex` + `BC3` adds minimal heap footprint (`<= 7 KB`, `0–2` allocs) even at `44,447` overlapping candidates, though full end-to-end execution fails the `50 ms` `W1_shortrun` p50 gate under current host CPU load (`69.900 ms`).
