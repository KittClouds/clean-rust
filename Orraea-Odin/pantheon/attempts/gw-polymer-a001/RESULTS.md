# PANTHEON-GW-POLYMER-a001 · Results Summary

**Authority / Qualification / Review:** `proposed` · `HOLD` · `ai_only_self_audit`  
**Receipt Chain:** `656` receipts · `41,984 B` · `chain_root = 0x215bb51c49d3beef`  
**Determinism:** `run1 == run2` byte-identical (`SHA-256 D3A92F945064995D47B1DB96C5A2919F5E820B99A0693C737C6CE200B6170BF6`)  
**Donor Custody:** `0/12` files changed in `glasswing-tempest-a002/src/`

## GWP-G1 · Conflict-Gated Series Cascades (`32` seeds/row, `2,048` clean test ticks)

| Case | Mean Accuracy | Mean Escalation | Note |
|---|---:|---:|---|
| `OOV7_0pct_SINGLE_GW` | `88.2%` | `0.0%` | Baseline 6-of-7 truncation |
| `OOV7_0pct_SERIES_2_SAFE` | **`100.0%`** | `23.3%` | Matches exact tie rate `15/64 = 23.4%` |
| `OOV7_5pct_SERIES_2_SAFE` | **`100.0%`** | `23.6%` | `1/2` gate noise-invariant |
| `OOV7_5pct_SERIES_2_STRICT` | `97.5%` | `41.0%` | `7/8` gate over-escalates |
| `OOV7_10pct_SERIES_2_SAFE` | **`100.0%`** | `23.3%` | `1/2` gate noise-invariant |
| `OOV7_10pct_SERIES_2_STRICT` | `89.2%` | **`95.9%`** | False-escalation collapse |
| `OOV9_0pct_SINGLE_GW` | `90.9%` | `0.0%` | Baseline 6-of-9 truncation |
| `OOV9_0pct_SERIES_2_SAFE` | `97.0%` | `12.4%` | `+6.1%` over single tile |
| `OOV9_0pct_SERIES_3_SAFE` | `97.0%` | `12.4%` | Tied with 2-stage (see `NEGATIVE-RESULTS.md`) |

## GWP-G2 · Projective Fano/Steiner Lattices (`32` held-out trials)

| Topology | Pair Coverage | 56-bit `2-XOR` | 56-bit `AND(a^b, c^d)` | 64-bit `2-XOR` |
|---|---:|---:|---:|---:|
| `2x2x2` Octant | `224 / 2,016` (`11.1%`) | — | — | — |
| `4x4x4` Axis-Slice | `1,152 / 2,016` (`57.1%`) | — | — | — |
| `PYRAMID_3_APEX` | `708 / 1,540` (`46.0%`) | `15/32` (`73.6%`) | `6/32` (`79.7%`) | — |
| `FANO_7_1W_APEX` | `1,540 / 1,540` (`100.0%`) | `32/32` (`100.0%`) | `28/32` (`96.8%`) | — |
| **`FANO_7_2W_APEX`** | **`1,540 / 1,540` (`100.0%`)** | **`32/32` (`100.0%`)** | **`32/32` (`100.0%`)** | — |
| **`STEINER_11_64B`** | **`2,016 / 2,016` (`100.0%`)** | — | — | **`32/32` (`100.0%`)** |

## GWP-G3 · Degree-Doubling Stack (`16` trials, pure i.i.d. `XOR_4`)

| Variant | Exact | Mean Accuracy | Supervision |
|---|---:|---:|---|
| `STACK_BLIND_XOR4` | `0/16` | `49.6%` | None (`WALL_NO_SIGNAL`; oracle proved `M1 = C2 = 0`) |
| **`STACK_COUPLED_XOR4`** | **`16/16`** | **`100.0%`** | `GWP_FLAG_AUX_SUPERVISED` |

## GWP-G4 · Temporal Delay-Series & Recurrent Delta-Rings (`16` trials, `4,096`-tick autonomous)

| Variant | Exact | Mean Accuracy | Note |
|---|---:|---:|---|
| `RING_DELAY_24B` | **`16/16`** | **`100.0%`** | vs stateless `49.9%` |
| `RING_RAW_FB` (`FSM-1`) | — | `100.0%` | Active-bit masked 9b deg-2 `AND` flip solvable |
| `RING_RAW_FB` (`FSM-2`) | — | **`62.4%`** | Deg-3 `(u1^u4)&u6` symmetry wall |
| **`RING_DELTA_FB` (`FSM-1`)** | **`16/16`** | **`100.0%`** | `65,536/65,536` ticks |
| **`RING_DELTA_FB` (`FSM-2`)** | **`16/16`** | **`100.0%`** | `65,536/65,536` ticks |
| `RING_DELTA_FB` perturbed (`t=1024`) | `0/16` | `25.0%` | Exact permanent parity inversion without resync |

## GWP-G6 · Struct Sizes & Native Timings

| Struct | Size (B) |
|---|---:|
| `Gw_Poly_Receipt_64` | `64` (`#align(64)`) |
| `GW_BoolTensor12` (donor) | `1,204` |
| `GW_SupportLut6` (donor) | `202` |
| `Gw_Series_Stage` | `432` |
| `Gw_Series_Cascade` | `1,300` |
| `Gw_Fano_Lattice` | `10,016` |

- `series_2_predict`: **`p50 = 9 ns`**, **`p95 = 15 ns`** (single-host measurement, shared desktop caveat)
- `fano_7_2w_eval`: **`p50 = 32 ns`**, **`p95 = 32 ns`** (single-host measurement, shared desktop caveat)
