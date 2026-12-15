# GEOMETRY-OF-COMMON-DISTINCTIONS · FIREFLY X (`SBP-08 Stage E Annex`)

Exploratory formal annex inspired by OpenAI preprint (*Euclidean geometry in the asymptotic spectrum of tensors*, Nov 24, 2026). External proofs were not independently audited; exact constructions over `R` and `F2` were verified via basis enumeration.

## 1. Exact Constructions (`E1` & `E2`)

| q | Wire W=1 | Equil Tri W=1.5 | Steiner sqrt(3) | Terminal 2 | Disjoint Pair 3 (Diff Target!) | Collinear 0,2,4 | Collinear +D=1 | Spec Incr | Runtime Extra B | Exterior Hull Incr |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 2 | 1.0000 | 1.5000 | 1.7321 | 2.0000 | 3.0000 | 4.0000 | 4.0000 | 0.0 | 24 | 0.5811 |
| 4 | 2.0000 | 3.0000 | 3.4641 | 4.0000 | 6.0000 | 8.0000 | 8.0000 | 0.0 | 24 | 1.1623 |
| 8 | 3.0000 | 4.5000 | 5.1962 | 6.0000 | 9.0000 | 12.0000 | 12.0000 | 0.0 | 24 | 1.7434 |

- **Naive Cut-Rank Counterexample (`3-4-5 right triangle`, `q=2`):** True spectral value `H = 6.0000 bits` vs geometry-blind naive flattening average `1.5000 bits` (`discrepancy = 4.5000 bits`).

## 2. Three Separate Ledgers on `(ID-RES, AUTH-REV, FEAS-GATE)` Triangle (`q=4`)

| Topology | Ledger 1: Spectral H (bits) | Ledger 2: Bit-Dist | Ledger 2: Total Runtime B (w/ Acq+Cache) | Hops | Ledger 3: Known-Stale | Ledger 3: Norm Util |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `path_ID_AUTH_FEAS` | 3.0000 | 4.0000 | 46 | 2 | 0 | +0.0786 |
| `steiner_hub_mediator` | 3.0000 | 3.4641 | 64 | 3 | 0 | +0.0786 |
| `direct_pair_triangle_broadcast` | 3.0000 | 6.0000 | 64 | 3 | 0 | +0.0786 |
| `cached_reuse_entity_version` | 3.0000 | 2.0000 | 64 | 1 | 0 | +0.0786 |

## 3. Dynamic Conflicts & Unseen Invalidations (`E5`)

| Case | Exact Agreement | Assigned H | Status |
| --- | --- | --- | --- |
| `conflicting_entity_versions_ID_vs_AUTH` | False | `unknown` | `SPECTRAL_PRICE_NOT_ESTABLISHED` |
| `entity_reassignment_mid_flight` | False | `unknown` | `SPECTRAL_PRICE_NOT_ESTABLISHED` |
| `unseen_external_invalidation` | False | `unknown` | `SPECTRAL_PRICE_NOT_ESTABLISHED` |
| `partial_noisy_correlation_p_0.7` | False | `unknown` | `SPECTRAL_PRICE_NOT_ESTABLISHED` |
