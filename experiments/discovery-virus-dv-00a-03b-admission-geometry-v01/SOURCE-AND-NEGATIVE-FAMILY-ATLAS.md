# DV-00A.3b-R · Responsibility-Specific Acquisition & Source/Negative-Family Geometry Atlas (Stages R3 & R4)

**Primary Receipts:** `STAGE-R3-RESPONSIBILITIES.json`, `STAGE-R4-NEGATIVE-GEOMETRY.json`, `SUPERVISION-AUTHORITY-RECEIPT.json`

## 1. Stage R3 · Admission-Type Composition Factorial (`AT00..AT21`) & Matched `M1_JOINT_GEOM`

All 6 cells share the EXACT verified acquisition feature universe (`dim = 15,343`, SHA-256 `0000001000000000...`, `AG-NC18` verified).

| Arm | Admission State | Type State | Exposed AP | Exposed eF1 | Exposed jF1 | Gold-Oracle Type | Admitted Cond Type | `AG_DEV_SELECT` AP |
|---|---|---|---:|---:|---:|---:|---:|---:|
| `AT00_S512_ADM__S512_TYPE` | `AT00_S512_ADM` | `S512_TYPE` | **0.3497** | 0.4314 | **0.2589** | 0.5859 | 0.6001 | 0.4166 |
| `AT01_S512_ADM__4096_TYPE` | `AT01_S512_ADM` | `4096_TYPE` | **0.3497** | 0.4314 | **0.2646** | 0.6096 | 0.6134 | 0.4166 |
| `AT10_AG0_ADM__S512_TYPE` | `AT10_AG0_ADM` | `S512_TYPE` | **0.3452** | 0.4169 | **0.2389** | 0.5859 | 0.5731 | 0.3348 |
| `AT11_AG0_ADM__4096_TYPE` | `AT11_AG0_ADM` | `4096_TYPE` | **0.3452** | 0.4169 | **0.2442** | 0.6096 | 0.5858 | 0.3348 |
| `AT20_GEOM_ADM__S512_TYPE` | `AT20_GEOM_ADM` | `S512_TYPE` | **0.3906** | 0.4244 | **0.2443** | 0.5859 | 0.5758 | 0.3819 |
| `AT21_GEOM_ADM__4096_TYPE` | `AT21_GEOM_ADM` | `4096_TYPE` | **0.3906** | 0.4244 | **0.2526** | 0.6096 | 0.5953 | 0.3819 |
| **`M1_JOINT_GEOM`** | Joint 5-class | Joint 5-class | 0.3554 | 0.4127 | 0.1929 | 0.4190 | 0.4675 | 0.3300 |

### Independent Responsibility Learning Curves
- **Conditional Typing (`W_t`, fixed `GE6` admission):** `500` -> `50.10%` oracle (`jF1=0.2022`), `2,000` -> `55.78%` (`jF1=0.2354`), `10,000` -> **`61.91%`** (`jF1=0.2537`), `19,123` (full `4,096`) -> `60.96%` (at `120` iters `AT21`).
- **Ontology Support (`U4` `u(x)`):** `1,000` -> `0.3395` OOO AP, `4,000` -> `0.4444`, `12,000` -> **`0.5122`**, `24,930` -> `0.5032` (flattens near `12,000` entity observations!).
- **Factorized vs Conventional Verdict:** `AT21` beats matched batch `M1_JOINT_GEOM` by **`+0.0352 AP` / `+0.0597 jF1`** on exposed (`+0.0462 AP` / `+0.0785 jF1` on untouched `AG_NATURAL_FRESH`) because `M1` forces 5-class softmax to fight `99k+` negatives while simultaneously separating 4 entity types (`oracle_type` drops to `41.90%` vs `60.96%`!).

## 2. Stage R4 · Per-Source `4,096` Prevalence & Matched-Budget Negative Geometry (`BG0..BG4`, `N = 40,000`)

| Source (`4,096` Acq) | Docs | Aligned Pos | Lawful Distinct `P6` Negs | Max Neg:Pos | Empirical Candidate $\pi$ |
|---|---:|---:|---:|---:|---:|
| `atlas:source:crossner:v1` | 587 | 3,411 | 21,357 | 6.26:1 | 0.1410 |
| `atlas:source:few-nerd:v1` | 2,429 | 6,242 | 46,837 | 7.50:1 | 0.1185 |
| `atlas:source:gum:v12.2.0` | 163 | 10,633 | 73,159 | 6.88:1 | 0.1331 |
| `atlas:source:litbank:v1` | 70 | 4,154 | 60,726 | 14.62:1 | 0.0654 |
| `atlas:source:wnut17:v1` | 847 | 490 | 13,939 | 28.45:1 | 0.0341 |

### Matched-Budget `BG0..BG4` Negative Family Comparison (`40,000` Negatives Each)
| Arm | Boundary Negs | Hard Disjoint Negs | Exposed AP | Exposed eF1 | Exposed jF1 | `AG_DEV_SELECT` AP |
|---|---:|---:|---:|---:|---:|---:|
| `BG0_ORDINARY_BACKGROUND` | 0 | 0 | **0.2487** | 0.3117 | 0.1888 | **0.2379** |
| `BG1_REPRESENTATIVE_MIXTURE` | 16,656 | 5,712 | **0.3693** | 0.4299 | 0.2550 | **0.3596** |
| `BG2_BOUNDARY_FOCUSED` | 20,000 | 0 | **0.3760** | 0.4074 | 0.2391 | **0.3738** |
| `BG3_SOURCE_BALANCED` | 17,554 | 6,493 | **0.3481** | 0.4116 | 0.2475 | **0.3622** |
| `BG4_BACKGROUND_PLUS_HARD_GROUNDED` | 13,333 | 13,333 | **0.3418** | 0.4226 | 0.2543 | **0.3315** |

**Stage R4 Finding (`AG-H07 SUPPORTED`):** Excluding boundary contrasts (`BG0_ORDINARY_BACKGROUND`: `AP = 0.2487, eF1 = 0.3117`) causes catastrophic admission collapse (`-0.1273 AP` vs `BG2_BOUNDARY_FOCUSED` `0.3760 AP`, `-0.1206 AP` vs `BG1_REPRESENTATIVE_MIXTURE` `0.3693 AP`). Boundary contrasts are the single most informative negative family.
