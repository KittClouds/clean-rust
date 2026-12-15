# Causal Prefix-Only vs Offline Symmetric Integrity Comparison (`DV-WM-01C` · Stage C2)

> **Exposure Label:** `DA-SELECT (160)` changed-policy evaluations are explicitly labeled **`EXPOSED_DEVELOPMENTAL_SELECT`** until Phase E `DA-FRESH`.

## 1. Natural Corpus Comparison (`CausalPrefixOnly` vs `OfflineSymmetric`)
| Population | Arm | Mode | Joint F1 (%) | Delta vs Frozen (pp) | r | l | a | f | Damage D | CRAFT Added FP | Non-Empty Bundles | Cross-Class Overlap Bundles | Causal Violations | Paired B=2,000 CI vs Frozen (pp) |
|---|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|
| DA-REG (326) | DR7_SP7_RG3 (Phase B) | OFFLINE | 29.74 | +0.85 | 133 | 14 | 49 | 144 | 63 | 0 | 6728 | 1 | 0 | — |
| DA-REG (326) | DR7_SP7_RG3 (Phase B) | CAUSAL | 29.49 | +0.60 | 103 | 19 | 36 | 106 | 55 | 0 | 4731 | 1 | 0 | — |
| DA-REG (326) | DR7_SP7_RG3_PROVENANCE (C2) | OFFLINE | 29.74 | +0.85 | 133 | 14 | 49 | 144 | 63 | 0 | 6728 | 1 | 0 | +0.844 [+0.644, +1.046] (P>0=1.000) |
| DA-REG (326) | DR7_SP7_RG3_PROVENANCE (C2) | CAUSAL | 29.49 | +0.60 | 103 | 19 | 36 | 106 | 55 | 0 | 4731 | 1 | 0 | +0.602 [+0.428, +0.784] (P>0=1.000) |
| DA-SELECT (160) [EXPOSED_DEV] | DR7_SP7_RG3 (Phase B) | OFFLINE | 35.39 | +0.79 | 31 | 6 | 18 | 34 | 24 | 0 | 2075 | 0 | 0 | — |
| DA-SELECT (160) [EXPOSED_DEV] | DR7_SP7_RG3 (Phase B) | CAUSAL | 34.82 | +0.21 | 14 | 7 | 11 | 15 | 18 | 0 | 1482 | 0 | 0 | — |
| DA-SELECT (160) [EXPOSED_DEV] | DR7_SP7_RG3_PROVENANCE (C2) | OFFLINE | 35.39 | +0.79 | 31 | 6 | 18 | 34 | 24 | 0 | 2075 | 0 | 0 | +0.784 [+0.319, +1.276] (P>0=1.000) |
| DA-SELECT (160) [EXPOSED_DEV] | DR7_SP7_RG3_PROVENANCE (C2) | CAUSAL | 34.82 | +0.21 | 14 | 7 | 11 | 15 | 18 | 0 | 1482 | 0 | 0 | +0.213 [-0.077, +0.519] (P>0=0.921) |

- **Direct Paired Causal minus Offline Delta (`B=2,000` grouped-component bootstrap, `DR7_SP7_RG3_PROVENANCE`):**
  - `DA-REG (326)`: -0.246 [-0.375, -0.117] (P>0=0.000)
  - `DA-SELECT (160)` (`EXPOSED_DEVELOPMENTAL_SELECT`): -0.564 [-1.047, -0.135] (P>0=0.001)

## 2. Scope & Retention Policy Comparison Across Causal vs Offline
| Population | Policy | Mode | Joint F1 (%) | Delta vs Frozen (pp) | r | l | a | f | Damage D | Resets | Scope-Attenuated Witnesses |
|---|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| DA-REG (326) | PERSISTENT_EXACT | OFFLINE_SYMMETRIC | 29.74 | +0.85 | 133 | 14 | 49 | 144 | 63 | 0 | 0 |
| DA-REG (326) | GLOBAL_RESET_ON_SECTION | OFFLINE_SYMMETRIC | 29.05 | +0.16 | 33 | 10 | 20 | 34 | 30 | 12722 | 14370 |
| DA-REG (326) | SCOPE_CONDITIONED_RETENTION | OFFLINE_SYMMETRIC | 29.60 | +0.71 | 108 | 8 | 39 | 116 | 47 | 0 | 14898 |
| DA-REG (326) | COMPETING_BINDING_RETENTION | OFFLINE_SYMMETRIC | 29.74 | +0.85 | 133 | 14 | 49 | 144 | 63 | 0 | 0 |
| DA-REG (326) | SELECTIVE_EVICTION_BOUNDED_R2 | OFFLINE_SYMMETRIC | 29.51 | +0.62 | 99 | 12 | 43 | 111 | 55 | 0 | 0 |
| DA-REG (326) | SELECTIVE_EVICTION_R2_MOST_RECENT | OFFLINE_SYMMETRIC | 29.54 | +0.64 | 109 | 18 | 53 | 121 | 71 | 0 | 0 |
| DA-REG (326) | PERSISTENT_EXACT | CAUSAL_PREFIX_ONLY | 29.49 | +0.60 | 103 | 19 | 36 | 106 | 55 | 0 | 0 |
| DA-REG (326) | GLOBAL_RESET_ON_SECTION | CAUSAL_PREFIX_ONLY | 28.99 | +0.10 | 24 | 10 | 13 | 23 | 23 | 12722 | 0 |
| DA-REG (326) | SCOPE_CONDITIONED_RETENTION | CAUSAL_PREFIX_ONLY | 29.40 | +0.51 | 85 | 14 | 28 | 87 | 42 | 0 | 9594 |
| DA-REG (326) | COMPETING_BINDING_RETENTION | CAUSAL_PREFIX_ONLY | 29.49 | +0.60 | 103 | 19 | 36 | 106 | 55 | 0 | 0 |
| DA-REG (326) | SELECTIVE_EVICTION_BOUNDED_R2 | CAUSAL_PREFIX_ONLY | 29.38 | +0.49 | 87 | 18 | 35 | 91 | 53 | 0 | 0 |
| DA-REG (326) | SELECTIVE_EVICTION_R2_MOST_RECENT | CAUSAL_PREFIX_ONLY | 29.48 | +0.59 | 102 | 19 | 38 | 105 | 57 | 0 | 0 |
| DA-SELECT (160) [EXPOSED_DEV] | PERSISTENT_EXACT | OFFLINE_SYMMETRIC | 35.39 | +0.79 | 31 | 6 | 18 | 34 | 24 | 0 | 0 |
| DA-SELECT (160) [EXPOSED_DEV] | GLOBAL_RESET_ON_SECTION | OFFLINE_SYMMETRIC | 35.40 | +0.80 | 31 | 6 | 16 | 34 | 22 | 441 | 2388 |
| DA-SELECT (160) [EXPOSED_DEV] | SCOPE_CONDITIONED_RETENTION | OFFLINE_SYMMETRIC | 35.40 | +0.79 | 31 | 6 | 17 | 34 | 23 | 0 | 2389 |
| DA-SELECT (160) [EXPOSED_DEV] | COMPETING_BINDING_RETENTION | OFFLINE_SYMMETRIC | 35.39 | +0.79 | 31 | 6 | 18 | 34 | 24 | 0 | 0 |
| DA-SELECT (160) [EXPOSED_DEV] | SELECTIVE_EVICTION_BOUNDED_R2 | OFFLINE_SYMMETRIC | 35.08 | +0.48 | 23 | 7 | 18 | 25 | 25 | 0 | 0 |
| DA-SELECT (160) [EXPOSED_DEV] | SELECTIVE_EVICTION_R2_MOST_RECENT | OFFLINE_SYMMETRIC | 35.22 | +0.62 | 28 | 8 | 19 | 30 | 27 | 0 | 0 |
| DA-SELECT (160) [EXPOSED_DEV] | PERSISTENT_EXACT | CAUSAL_PREFIX_ONLY | 34.82 | +0.21 | 14 | 7 | 11 | 15 | 18 | 0 | 0 |
| DA-SELECT (160) [EXPOSED_DEV] | GLOBAL_RESET_ON_SECTION | CAUSAL_PREFIX_ONLY | 34.82 | +0.21 | 14 | 7 | 11 | 15 | 18 | 441 | 0 |
| DA-SELECT (160) [EXPOSED_DEV] | SCOPE_CONDITIONED_RETENTION | CAUSAL_PREFIX_ONLY | 34.82 | +0.21 | 14 | 7 | 11 | 15 | 18 | 0 | 1984 |
| DA-SELECT (160) [EXPOSED_DEV] | COMPETING_BINDING_RETENTION | CAUSAL_PREFIX_ONLY | 34.82 | +0.21 | 14 | 7 | 11 | 15 | 18 | 0 | 0 |
| DA-SELECT (160) [EXPOSED_DEV] | SELECTIVE_EVICTION_BOUNDED_R2 | CAUSAL_PREFIX_ONLY | 34.82 | +0.21 | 14 | 7 | 11 | 15 | 18 | 0 | 0 |
| DA-SELECT (160) [EXPOSED_DEV] | SELECTIVE_EVICTION_R2_MOST_RECENT | CAUSAL_PREFIX_ONLY | 34.82 | +0.21 | 14 | 7 | 11 | 15 | 18 | 0 | 0 |

## 3. Corruption Propagation: Causal vs Offline (`DA-REG 60` Subset, `DR7_SP7_RG3_PROVENANCE`)
| Channel | Rate | Offline $D_{\text{prop}}$ | Offline Delta JF1 (pp) | Causal $D_{\text{prop}}$ | Causal Delta JF1 (pp) |
|---|---:|---:|---:|---:|---:|
| INCORRECT_VALUES | 0% | 9 | +0.97 | 9 | +0.76 |
| INCORRECT_VALUES | 10% | 6 | +0.68 | 5 | +0.60 |
| INCORRECT_VALUES | 20% | 12 | +0.47 | 11 | +0.42 |
| INCORRECT_VALUES | 35% | 10 | +0.18 | 9 | +0.16 |
| DUPLICATED_EVIDENCE | 0% | 9 | +0.97 | 9 | +0.76 |
| DUPLICATED_EVIDENCE | 10% | 9 | +0.89 | 9 | +0.66 |
| DUPLICATED_EVIDENCE | 20% | 9 | +0.76 | 9 | +0.51 |
| DUPLICATED_EVIDENCE | 35% | 4 | +0.52 | 9 | +0.38 |
| MISLEADING_CONFIDENCE | 0% | 9 | +0.97 | 9 | +0.76 |
| MISLEADING_CONFIDENCE | 10% | 36 | +0.23 | 33 | +0.23 |
| MISLEADING_CONFIDENCE | 20% | 57 | -0.28 | 41 | -0.12 |
| MISLEADING_CONFIDENCE | 35% | 55 | -0.50 | 43 | -0.17 |
