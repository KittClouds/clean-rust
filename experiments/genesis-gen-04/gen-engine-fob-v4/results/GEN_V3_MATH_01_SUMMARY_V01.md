# GEN-V3-MATH-01 (Flight 03) — compact diagnostic summary

Exposed developmental material. AI-only, single operator. Full numbers are in `GEN_V3_MATH_01_RESULTS_V01.json` and the narrative is in `ARMORFORGE_GEN_V3_MATH_01_REPORT_V01.md`.

## Part A — the 32 recovered V02 deliveries

- **Attribution:** candidate removal relieving menu oversubscription, 32/32. Normalization attribution: 0.
- **Shape of every case:** native pool 28, menu capacity 24, witness at pool position 26 (0-based). The retained 24 fit the menu, with bit-identical features, and `max_v2` and `m_pool` are unchanged in 32/32.
- **Replays:**
  - R1 (native pool, native normalization) reproduces the native menu: 64/64.
  - R2 (retained subset, own normalization) and R3 (retained subset, full-pool normalization) both complete 32/32.
  - R4 (native pool, subset normalization) completes 0/32.
- **Frozen-GEN control:** frozen GEN with an ExactLimit(24) pool completes 32/32, against 0 natively.
- **Controls:** all 32 unchanged.

## Part B — S01 delivery (common V3-AB menu)

| Arm | Relevant / items | Precision | Evidence recall | Sets | Same-count prefix: relevant / sets |
|---|---|---:|---:|---|---|
| V3-AB | 130 / 880 | 0.148 | 0.839 | 3/4 | — |
| V3-ABC | 35 / 41 | 0.854 | 0.393 | 0/4 | 36 / 0 |
| V3-ABC-R | 65 / 196 | 0.332 | 0.551 | 2/4 | 76 / 3 |
| V3-ABC-N | 36 / 45 | 0.800 | 0.397 | 0/4 | 37 / 0 |
| V3-ABC-RN | 98 / 413 | 0.237 | 0.680 | 3/4 | 98 / 3 |

Factorial on relevant passages delivered: main effect R +46, main effect N +17, interaction +32.

## Historical complete delivery

| Set | GEN | V3-AB | V3-ABC | V3-ABC-R | V3-ABC-N | V3-ABC-RN |
|---|---:|---:|---:|---:|---:|---:|
| V02 / 1,200 | 904 | 936 | 736 | 792 | 792 | 792 |
| G-E / 144 | 135 | 135 | 120 | 121 | 120 | **135** (924 items vs V3-AB 1,957) |

- **V02 multi-witness families:** 0/144 for every utility arm, because coverage saturates after the first witness.
- **Role-swap:** R, N and RN deliver 48/48; V3-ABC delivers 44. Positive margins are 48/48 in every arm.
- **Insufficient-evidence queries:** every arm delivers on 16/16; there is no abstention.

## Main miss reasons for witnesses

| Arm | Main reasons |
|---|---|
| Bounded-score arms | insufficient relevance (S01, G-E); coverage saturation (V02) |
| R | redundancy penalty, then saturation |
| RN | saturation |

## Containment

- Golden digests: 7,120/0. Parity: 7,200/7,200.
- Flight-02 arms reproduce exactly, and V3-ABC-WU equals V3-ABC.
- Delivery and packing allocations: 0. Warm scratch is stable.
- `StageTelemetry` is unchanged at 512 B.
