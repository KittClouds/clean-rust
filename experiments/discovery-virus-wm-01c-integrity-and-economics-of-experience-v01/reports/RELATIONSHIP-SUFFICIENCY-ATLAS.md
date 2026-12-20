# Relationship Sufficiency Atlas (`AQ-R0..R4` & `DD2..DD4`)

- **Protocol (Binding Refinement 5):** All relationship tiers (`AQ-R0..R4`) and `DD4` were screened strictly on `DA-REG (326)` (`226 GUM + 100 LitBank`), frozen prospectively, and evaluated **once** on clean `DA-SELECT (160)` (`154 Re-DocRED + 6 CRAFT`; 4 tainted CRAFT excluded; 1,285 Re2 M1 edges stripped).
- **Exposure Discipline:** Exact-parity arms (`DD3_CAP3`, `0` diffs vs Phase B `DR7_SP7_RG3`) cannot overfit; all changed-policy arms (`DD2/AQ-R0`, `AQ-R1`, `DD4/AQ-R2`, `AQ-R4`) are explicitly labeled **`EXPOSED_DEVELOPMENTAL_SELECT`** until Phase E `DA-FRESH`.
- **Bootstrap:** Paired independent document-component bootstrap, `B = 2,000`, `seed = 20261206`.

## 1. Screening on `DA-REG (326)` (Prospective Selection Split)
| Arm | Mode | J_F1 (%) | dJ vs Frozen (pp) | 95% CI vs Frozen | Regret vs `DD3_CAP3` (pp) | `r / l / a / f` | `D` | Postings | Rels Derived |
|---|---|---:|---:|---|---:|---|---:|---:|---:|
| `AQ_R0_DD2_EXACT_SURFACE_OFFLINE` | Offline | 29.69 | +0.80 | [+0.60, +0.99] | +0.050 | 127/16/34/129 | 50 | 17086 | 11054 |
| `AQ_R1_EXACT_PLUS_CONTRADICTION_OFFLINE` | Offline | 29.69 | +0.80 | [+0.60, +0.99] | +0.050 | 127/16/34/129 | 50 | 17086 | 12435 |
| `AQ_R2_DD4_EXACT_ALIAS_CONTRADICTION_OFFLINE` | Offline | 29.76 | +0.87 | [+0.66, +1.07] | -0.019 | 136/14/45/140 | 59 | 19089 | 14621 |
| `AQ_R3_DD3_CAP3_FULL_EXACT_OFFLINE` | Offline | 29.74 | +0.85 | [+0.64, +1.05] | +0.000 | 133/14/49/144 | 63 | 48121 | 15636 |
| `AQ_R3_DD3_CAP2_UNCAPPED_OFFLINE` | Offline | 29.74 | +0.85 | [+0.65, +1.04] | -0.002 | 135/14/58/143 | 72 | 66377 | 17258 |
| `AQ_R4_PROGRESSIVE_DEMAND_OFFLINE` | Offline | 29.77 | +0.88 | [+0.67, +1.07] | -0.030 | 141/16/63/151 | 79 | 33726 | 14771 |
| `AQ_R0_DD2_EXACT_SURFACE_CAUSAL` | Causal | 29.40 | +0.51 | [+0.36, +0.67] | +0.335 | 89/18/28/91 | 46 | 5615 | 5615 |
| `AQ_R2_DD4_EXACT_ALIAS_CONTRADICTION_CAUSAL` | Causal | 29.50 | +0.61 | [+0.43, +0.78] | +0.243 | 103/19/33/106 | 52 | 6688 | 7676 |
| `AQ_R3_DD3_CAP3_FULL_EXACT_CAUSAL` | Causal | 29.49 | +0.60 | [+0.43, +0.77] | +0.246 | 103/19/36/106 | 55 | 15500 | 8179 |

## 2. Single-Pass Frozen Evaluation on `DA-SELECT (160)`
| Arm | Exposure Label | J_F1 (%) | dJ vs Frozen (pp) | 95% CI vs Frozen | Regret vs `DD3_CAP3` (pp) | 95% CI vs `DD3_CAP3` | `r / l / a / f` | `D` | CRAFT FP+ | Postings | Rels |
|---|---|---:|---:|---|---:|---|---|---:|---:|---:|---:|
| `AQ_R0_DD2_EXACT_SURFACE_OFFLINE` | `EXPOSED_DEVELOPMENTAL_SELECT` | 35.32 | +0.72 | [+0.31, +1.15] | +0.066 | [-0.283, +0.168] | 28/6/10/28 | 16 | 0 | 3558 | 1734 |
| `AQ_R1_EXACT_PLUS_CONTRADICTION_OFFLINE` | `EXPOSED_DEVELOPMENTAL_SELECT` | 35.32 | +0.72 | [+0.31, +1.15] | +0.066 | [-0.283, +0.168] | 28/6/10/28 | 16 | 0 | 3558 | 2047 |
| `AQ_R2_DD4_EXACT_ALIAS_CONTRADICTION_OFFLINE` | `EXPOSED_DEVELOPMENTAL_SELECT` | 35.42 | +0.82 | [+0.39, +1.25] | -0.030 | [-0.143, +0.218] | 30/5/10/30 | 15 | 0 | 3764 | 2304 |
| `AQ_R3_DD3_CAP3_FULL_EXACT_OFFLINE` | `EXACT_IMPLEMENTATION_PARITY` | 35.39 | +0.79 | [+0.32, +1.28] | +0.000 | [+0.000, +0.000] | 31/6/18/34 | 24 | 0 | 12505 | 2747 |
| `AQ_R3_DD3_CAP2_UNCAPPED_OFFLINE` | `EXACT_CAP0_UNCAPPED_POLICY` | 35.43 | +0.83 | [+0.37, +1.31] | -0.040 | [+0.000, +0.116] | 31/5/17/35 | 22 | 0 | 14490 | 2980 |
| `AQ_R4_PROGRESSIVE_DEMAND_OFFLINE` | `EXPOSED_DEVELOPMENTAL_SELECT` | 35.35 | +0.75 | [+0.30, +1.20] | +0.040 | [-0.185, +0.106] | 32/8/21/36 | 29 | 0 | 9584 | 2702 |
| `AQ_R0_DD2_EXACT_SURFACE_CAUSAL` | `EXPOSED_DEVELOPMENTAL_SELECT` | 34.64 | +0.04 | [-0.26, +0.37] | +0.745 | [-1.307, -0.283] | 10/9/9/11 | 18 | 0 | 835 | 835 |
| `AQ_R2_DD4_EXACT_ALIAS_CONTRADICTION_CAUSAL` | `EXPOSED_DEVELOPMENTAL_SELECT` | 34.78 | +0.18 | [-0.14, +0.51] | +0.609 | [-1.115, -0.163] | 13/8/8/14 | 16 | 0 | 943 | 1159 |
| `AQ_R3_DD3_CAP3_FULL_EXACT_CAUSAL` | `EXACT_IMPLEMENTATION_PARITY` | 34.82 | +0.21 | [-0.09, +0.54] | +0.571 | [-1.032, -0.163] | 14/7/11/15 | 18 | 0 | 3090 | 1395 |

## 3. Rule-Level Demand Derivation Breakdown (`DD3_CAP3 + AT1 + AT2` Offline, 486 Docs)
| Rule | Derived On-Demand (`486` Docs) | Share (%) |
|---|---:|---:|
| `AQ0_EXACT_SURFACE` | 12754 | 69.38% |
| `AQ1_CASE_NORMALIZED` | 30 | 0.16% |
| `AQ2_EXPLICIT_ALIAS` | 2173 | 11.82% |
| `AQ3_INTRO_DEFINITION` | 98 | 0.53% |
| `AQ4_STRUCTURAL_CONTAINMENT` | 0 | 0.00% |
| `AQ5_SUPER_ENTITY_RELATION` | 786 | 4.28% |
| `AQ6_REPEATED_CONTEXTUAL_COMPAT` | 535 | 2.91% |
| `AQ7_COMPETING_CONTRADICTORY` | 2007 | 10.92% |
