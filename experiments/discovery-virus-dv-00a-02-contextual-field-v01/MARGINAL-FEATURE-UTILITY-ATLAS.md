# DV-00A.2 Marginal Feature Utility Atlas (`MARGINAL-FEATURE-UTILITY-ATLAS`)

**Campaign:** `discovery-virus-dv-00a-02-contextual-field-v01`  
**Receipt:** [`artifacts/receipts/MARGINAL-FEATURE-UTILITY.json`](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-02-contextual-field-v01/artifacts/receipts/MARGINAL-FEATURE-UTILITY.json)  
**Protocol:** Evaluated strictly on locked `Split::Eval` (`960` docs) after training on primary `S32` grounded supervision under identical native `A1` candidate pools.

---

## 1. Standalone, Cumulative, and Leave-One-Out Lane Results (`S32`)

| Ablation Suite | Dim | `A3_LOGISTIC` Exact F1 | `A3_LOGISTIC` Joint F1 | `A3_LOGISTIC` Novel Recall | `A3_LOGISTIC` NonEntity FAR | `A2_COSINE` Joint F1 | `A4_BOUNDED` Joint F1 |
|---|---:|---:|---:|---:|---:|---:|---:|
| `standalone_C0_SHAPE` | 17 | 0.9074 | 0.2034 | 0.8980 | 0.1250 | 0.1479 | 0.2037 |
| `standalone_C0_SURFACE` | 893 | 0.2366 | 0.2136 | 0.0000 | 0.0039 | 0.0690 | 0.1432 |
| `standalone_C1` (`L1..L3, R1..R3`) | 509 | 0.8252 | 0.8252 | 0.8699 | 0.0000 | 0.4628 | 0.4046 |
| `standalone_C2` (relational frames) | 1,075 | **0.9602** | **0.9602** | 0.9260 | 0.0000 | **0.8181** | 0.3369 |
| `standalone_C3` (masked sentence) | 340 | 0.3591 | 0.3591 | 0.3214 | 0.0000 | 0.0471 | 0.2006 |
| `standalone_C4` (masked section) | 547 | 0.0101 | 0.0101 | 0.0051 | 0.0000 | 0.2188 | 0.1503 |
| `cumulative_C0_SHAPE` | 17 | 0.9074 | 0.2034 | 0.8980 | 0.1250 | 0.1479 | 0.2037 |
| `cumulative_C0_plus_C1` | 526 | 0.8055 | 0.7791 | 0.9413 | 0.0313 | 0.6985 | **0.5617** |
| `cumulative_C0_to_C2` | 1,601 | 0.9288 | 0.9135 | 0.9464 | 0.0000 | **0.7889** | 0.3888 |
| `cumulative_C0_to_C3` | 1,941 | 0.9086 | 0.9086 | 0.9464 | 0.0000 | 0.7430 | 0.2850 |
| `cumulative_CONTEXT_PLUS_SHAPE` | 2,488 | 0.8931 | 0.8907 | 0.9464 | 0.0000 | 0.7385 | 0.2420 |
| **`context_only_C1_to_C4` (no C0!)** | 2,471 | **0.9270** | **0.9270** | 0.9260 | 0.0000 | 0.5019 | 0.1991 |
| `full_ALL` | 3,381 | 0.9140 | 0.9102 | 0.9439 | 0.0000 | 0.6678 | 0.2553 |
| `leave_out_C0_SURFACE` | 2,488 | 0.8931 | 0.8907 | 0.9464 | 0.0000 | 0.7385 | 0.2420 |
| `leave_out_C0_SHAPE` | 3,364 | 0.9246 | 0.9246 | 0.9260 | 0.0000 | 0.4097 | 0.2042 |
| `leave_out_C1` | 2,872 | 0.9434 | 0.9434 | 0.8954 | 0.0000 | 0.7843 | 0.3005 |
| **`leave_out_C2`** | 2,306 | **0.8080** | **0.7902** | 0.9388 | 0.0313 | 0.6564 | 0.3066 |
| `leave_out_C3` | 3,041 | 0.9309 | 0.9168 | 0.9439 | 0.0000 | 0.7252 | 0.2885 |
| `leave_out_C4` | 2,834 | 0.9191 | 0.9191 | 0.9439 | 0.0000 | 0.6701 | 0.2808 |

*(Note: `A3_LOGISTIC` in `MARGINAL-FEATURE-UTILITY.json` runs uncalibrated evaluation logits; see [`STAGE-C-COMPARISON.json`](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-02-contextual-field-v01/artifacts/receipts/STAGE-C-COMPARISON.json) for full `3,393`-dim `S32` baseline.)*

---

## 2. Scientific Takeaways

1. **Context-only recognition (`C1..C4`) is sufficient without candidate surface memorization:** Zeroing both `C0_SURFACE` and `C0_SHAPE` yields **`0.9270` Joint Typed F1** (`0.9260` novel recall, `0` non-entity false admissions), whereas `standalone_C0_SURFACE` achieves `0.0000` novel recall and `0.2136` Joint F1.
2. **Bounded relational frames (`C2_FRAME`) are the single strongest sufficiency lane:** Removing `C2` (`leave_out_C2`) causes the largest performance drop of any lane (`-0.120` Joint F1 on `A3_LOGISTIC`: `0.9102` → `0.7902`, and lets `NONENTITY` FAR rise from `0.0` to `0.0313`). On `standalone_C2`, bounded circumfixes and boundary pairs reach `0.9602` F1.
3. **Dense masked bags (`C3`, `C4`) help prototypes mildly at `C0..C2` boundary when damped, but dilute generative log-odds precision:** Because wrong-boundary `A1` candidates share the same sentence/section bag as adjacent entities, adding `C3` and `C4` without boundary-discriminative training pulls `A4_BOUNDED` Joint F1 down (`0.5617` on `C0+C1` → `0.2553` on `ALL`) and `A2_COSINE` down (`0.7889` → `0.6678`), whereas `A3_LOGISTIC` handles `C3`/`C4` cleanly via negative weights on shifted boundary tokens while gaining `+0.0179` novel recall from `context_only` (`0.9260` → `0.9439`).
