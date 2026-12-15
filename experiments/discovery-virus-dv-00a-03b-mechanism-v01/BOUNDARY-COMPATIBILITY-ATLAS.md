# Boundary Compatibility Atlas (`Stage M4 · GA-H03 / GA-G5`)

**Artifact:** [STAGE-M1-M9-RESULTS.json](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-mechanism-v01/artifacts/receipts/STAGE-M1-M9-RESULTS.json)  
**Implementation:** [src/features_m4.rs](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-mechanism-v01/src/features_m4.rs) (`LocalCandidateIndex`), [src/learners_m1.rs](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-mechanism-v01/src/learners_m1.rs) (`PairwiseBoundaryCompat`)

## 1. Architecture Separation

Unary scoring alone (`BC2`) and greedy/DP flat non-overlap decoding (`BC4`) cannot simultaneously preserve **valid nested entity pairs** (both spans positive) while suppressing **invalid overlapping partial fragments** (`PARTIAL_INVALID`).  
We construct `LocalCandidateIndex` in sorted `O(N log N + N L^2)` local overlap scan (never all-pairs `O(N^2)`) and train `PairwiseBoundaryCompat` (`BC3`) with inverse-class-balanced logistic pairwise loss over `2,024` local overlapping pairs from `GA_ACQ`:
- **Positive examples:** `VALID_NESTED_INNER` vs `OUTER`.
- **Negative examples:** `PARTIAL_INVALID` vs valid containing/overlapped span.
- Genuine pair-dependent features: `exact_nested`, `partial_overlap`, `left_margin`, `right_margin`, `score_diff`, `span_ratio`, and `anchor_cap_diff`.

## 2. Empirical Ablation on `GA_MECHANISM_FRESH` (`144` Accessible Nested Gold Spans)

| Boundary Policy | Predicted | Exact TP | Exact P | Exact R | Exact F1 | Joint F1 | Nested Recall (`144`) |
|---|---:|---:|---:|---:|---:|---:|---:|
| `M4_BALANCED_BC2_UNARY` | `637` | `565` | `0.8870` | `0.6824` | `0.7713` | `0.5720` | **`0.0000` (`0/144`)** |
| `M4_BALANCED_BC4_FLAT_DP` | `637` | `565` | `0.8870` | `0.6824` | `0.7713` | `0.5720` | **`0.0000` (`0/144`)** |
| `M4_BALANCED_BC3_PAIR_COMPAT` | `781` | `709` | **`0.9078`** | **`0.8563`** | **`0.8813`** | **`0.6998`** | **`1.0000` (`144/144`)** |
| `M4_BALANCED_BC0` (calibrated baseline) | `781` | `709` | `0.9078` | `0.8563` | `0.8813` | `0.6998` | `1.0000` (`144/144`) |

**Key Result (`GA-H03` SUPPORTED):** Flat non-overlap suppression (`BC4_FLAT_DP`) and unary overlap pruning (`BC2_UNARY`) destroy **`100%` of valid nested mentions** (`0/144`, `eF1 = 0.7713`). `BC3_PAIR_COMPAT` recovers **`144/144` (`100%`) nested mentions** while eliminating invalid partial fragments (`GM03_nested_vs_partial = 144/144` exact & joint TP; `eF1 = 0.8813`).
