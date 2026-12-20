# HISTORICAL-SEAM-RECONCILIATION · FIREFLY X (`SBP-08 Stage 0`)

## 1. Stage 0A — Closure of FIREFLY IX Propagation Seam (`2x2` Factorial)

Paired trace SHA-256 across all 4 arms: `bbd3700dbd42451b41b62cde1c44002bb5e5609e1d557a62fee2a26fd2609ef3` (identical public trace verified: `True`).

| Arm | Accuracy | Misroute Rate | Raw Utility | Norm Utility | Mean Msg Bytes |
| --- | ---: | ---: | ---: | ---: | ---: |
| `direct_full` | 0.6250 | 0.3750 | -0.5000 | -0.1250 | 78.0 |
| `direct_sufficient` | 0.8417 | 0.1583 | +0.3667 | +0.0917 | 30.0 |
| `typed_full` | 0.8917 | 0.1083 | +0.5667 | +0.1417 | 92.9 |
| `typed_sufficient` | 1.0000 | 0.0000 | +1.0000 | +0.2500 | 44.9 |

- Payload effect under Direct (`norm_util`): `+0.2167` (95% CI [+0.1250, +0.3083])
- Route effect under Sufficient (`norm_util`): `+0.1583` (95% CI [+0.0917, +0.2250])
- 2x2 Interaction: `-0.1083`

## 2. Stage 0B — Temporal Authority Lifecycle Audit

| Arm | State Bytes/Entity | Valid Cov | Known-Stale | Global-Stale | Dup Commits | Delivered Correct | Global Fresh |
| --- | ---: | ---: | ---: | ---: | ---: | --- | --- |
| `T2_version_dedup_12B` | 12 | 1.0000 | 0 | 1 | 0 | True | False |
| `T5_bounded_fence_16B` | 16 | 1.0000 | 0 | 1 | 0 | True | False |
| `exact_replay` | -1 | 1.0000 | 0 | 1 | 0 | True | False |
| `T3_lease_ack_16B` | 16 | 1.0000 | 1 | 2 | 0 | False | False |

- Finding: T2 (12B), T5 (16B bounded fence), and Exact Replay achieve 1.0000 valid coverage and 0 known-stale/dup commits across duplicates, reissue, rollback, retirement, and version ceiling exhaustion, whereas T3 lease admits known-stale commit. Crucially, ALL local arms suffer 1 unseen global_stale_commit when invalidation occurs outside the delivered lane between ACK and commit.

## 3. Stage 0C — FIREFLY V Control Preservation & Exact Chain

- Imported `C5_unified` vs `C8_indep_IVF_feasibility`: identical sym utility `0.2167` / asym `0.1833`, Brier `0.0058` vs `0.0465`; no modular superiority.
- Parity fixture `C8 - C5`: `0.00000000` (exact match under identical public gates).
- Anchor reassignment (`V05` vs `V06`): wrong commit rate `1.0000` (`V05`) -> `0.0000` (`V06`).
- Exact chain `P(I,V,F|H)`: `0.3417` == chain `0.3417` (err `0.0e+00`), whereas naive marginal product `0.1209` injects bias `-0.2208`.

## 4. Stage 0D — Instrument Isolation & ABI Receipt

- Forbidden latent fields blocked (`AttributeError`): `12/12` (`True`).
- Arm-order invariance: `True`; Independent per-arm RNG streams: `True`.
- Stage 0 overall disposition: `PASS`.
