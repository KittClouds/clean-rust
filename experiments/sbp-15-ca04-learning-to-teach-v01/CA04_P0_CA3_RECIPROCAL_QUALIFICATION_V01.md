# CA-4 Phase P0 · CA-3 Reciprocal Operational Qualification (`sbp-15-ca04-learning-to-teach-v01`)

- **Split:** `EVAL` | **Seeds:** `[404, 505, 606]` | **Episodes per dim:** `120` (`d in {3, 4}`)
- **Gate G0 Disposition:** `PASS`
- **Cross-Process IPC Parity (`--ipc-worker`):** `d=3`: `6/6` (`102` RPC calls), `d=4`: `6/6` (`102` RPC calls)

## 1. Independent Control Forks (`A0 -> B1 -> A2 -> B3`)

| dim | arm | B3 rec rate (95% CI) | escape | B1 succ | defer | wire bytes | cal q |
|---:|---|---:|---:|---:|---:|---:|---:|
| 3 | `F0_full_reciprocal` | 1.0000 [0.9690, 1.0000] | 1.0000 | 1.0000 | 0.0000 | 712.0 | 6.34 |
| 3 | `F1_withheld_selector_A0` | 0.9583 [0.9062, 0.9821] | 0.9500 | 0.8667 | 0.1333 | 397.8 | 2.79 |
| 3 | `F2_withheld_bridge_A2` | 0.0000 [0.0000, 0.0310] | 0.0000 | 1.0000 | 1.0000 | 259.0 | 3.13 |
| 3 | `F3_stale_alignment` | 0.5583 [0.4690, 0.6440] | 0.5750 | 1.0000 | 0.4417 | 459.0 | 6.34 |
| 3 | `F4_sham_retaining_accidental` | 0.6667 [0.5783, 0.7447] | 0.5655 | 1.0000 | 0.3333 | 459.0 | 6.34 |
| 3 | `F5_malformed_incompatible` | 0.0000 [0.0000, 0.0310] | 0.0000 | 1.0000 | 1.0000 | 267.0 | 6.34 |
| 3 | `F6_rank_only_no_canonical_prior` | 0.6000 [0.5106, 0.6832] | 0.5774 | 1.0000 | 0.4000 | 280.0 | 3.21 |
| 3 | `F7_forward_only_alignment` | 0.7000 [0.6128, 0.7747] | 0.6667 | 1.0000 | 0.3000 | 459.0 | 6.34 |
| 3 | `F8_ordinary_centralized` | 1.0000 [0.9690, 1.0000] | 1.0000 | 1.0000 | 0.0000 | 0.0 | 6.34 |
| 3 | `F9_withheld_selector_B3_defer` | 0.0000 [0.0000, 0.0310] | 0.0000 | 1.0000 | 1.0000 | 445.0 | 6.34 |
| 4 | `F0_full_reciprocal` | 1.0000 [0.9690, 1.0000] | 1.0000 | 1.0000 | 0.0000 | 766.7 | 9.07 |
| 4 | `F1_withheld_selector_A0` | 0.8333 [0.7565, 0.8894] | 0.8000 | 0.6417 | 0.3583 | 317.2 | 2.87 |
| 4 | `F2_withheld_bridge_A2` | 0.0000 [0.0000, 0.0310] | 0.0000 | 1.0000 | 1.0000 | 278.3 | 4.47 |
| 4 | `F3_stale_alignment` | 0.5333 [0.4444, 0.6202] | 0.5300 | 1.0000 | 0.4667 | 494.4 | 9.07 |
| 4 | `F4_sham_retaining_accidental` | 0.4667 [0.3798, 0.5556] | 0.5367 | 1.0000 | 0.5333 | 494.4 | 9.07 |
| 4 | `F5_malformed_incompatible` | 0.0000 [0.0000, 0.0310] | 0.0000 | 1.0000 | 1.0000 | 286.4 | 9.07 |
| 4 | `F6_rank_only_no_canonical_prior` | 0.4750 [0.3878, 0.5637] | 0.5311 | 1.0000 | 0.5250 | 299.4 | 4.60 |
| 4 | `F7_forward_only_alignment` | 0.5833 [0.4939, 0.6676] | 0.5756 | 1.0000 | 0.4167 | 494.4 | 9.07 |
| 4 | `F8_ordinary_centralized` | 1.0000 [0.9690, 1.0000] | 1.0000 | 1.0000 | 0.0000 | 0.0 | 9.07 |
| 4 | `F9_withheld_selector_B3_defer` | 0.0000 [0.0000, 0.0310] | 0.0000 | 1.0000 | 1.0000 | 480.3 | 9.07 |

## 2. Lifecycle Verification: Rank Validity vs Canonical Validity & Drift Reacquisition

| dim | episodes | pre-drift 100% | rank preserved under drift | canonical invalid under drift | detected & invalidated | reacquired 100% | prior W intact |
|---:|---:|---:|---:|---:|---:|---:|---:|
| 3 | 120 | 120 | 91 | 120 | 120 | 120 | 120 |
| 4 | 120 | 120 | 68 | 120 | 120 | 120 | 120 |

## 3. G0 Integrity Predicates

- `d3_f0_exact_100`: `True`
- `d4_f0_exact_100`: `True`
- `d3_f8_central_exact_100`: `True`
- `d4_f8_central_exact_100`: `True`
- `d3_f5_malformed_100_rejected`: `True`
- `d4_f5_malformed_100_rejected`: `True`
- `d3_f9_withheld_100_deferred`: `True`
- `d4_f9_withheld_100_deferred`: `True`
- `d3_f4_f6_below_f0`: `True`
- `d4_f4_f6_below_f0`: `True`
- `ipc_d3_all_passed`: `True`
- `ipc_d4_all_passed`: `True`
- `drift_d3_detected_and_reacquired_100`: `True`
- `drift_d4_detected_and_reacquired_100`: `True`
- `prior_maps_preserved_100`: `True`
