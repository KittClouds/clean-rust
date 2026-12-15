# DV-00A.3b-L · Data-Mechanism Factorial, Annotation-Aware Learning & Negative Supervision Report (Stages L2–L4)

**Campaign:** `discovery-virus-dv-00a-03b-linguistic-acquisition-v01`  
**Primary Receipts:** `artifacts/receipts/STAGE-L2-L4-RESULTS.json`, `artifacts/receipts/STAGE-L5-L7-RESULTS.json`

## 1. Stage L2 Core 2×2 Mechanism × Data Factorial (`S32 = 160` Matched Positive Budget)

Strictly matched on positive exposure (`160` strict-seed examples; masked perturbation invariance verified at `max_w_diff == 0.0`) and `Parent ABI` features, evaluated on the `1,540`-doc natural developmental panel (`5,181` supported typed entities).

| Cell | Arm | Precision | Recall | Exact F1 | Joint F1 | Novel R | Oracle Type | AP | Brier | ECE | L3.3 Precision Interval $[P_{\text{lo}}, P_{\text{hi}}]$ (`U`) |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|
| `L00` | `L00_M1_SYNTH_S32` | 0.4043 | 0.1394 | **0.2073** | **0.0649** | 0.1568 | 0.3392 | 0.2675 | 0.0726 | 0.0580 | `[0.3871, 0.4295]` (`U=79`) |
| `L01` | `L01_M1_NAT_S32` | 0.3024 | 0.3301 | **0.3156** | **0.1667** | 0.3073 | 0.4918 | 0.2539 | 0.0904 | 0.0856 | `[0.2746, 0.3666]` (`U=573`) |
| `L10` | `L10_M2_SYNTH_S32` | 0.3494 | 0.3675 | **0.3582** | **0.1413** | 0.3676 | 0.3754 | 0.2754 | 0.0629 | 0.0335 | `[0.3318, 0.3823]` (`U=290`) |
| `L11` | `L11_M2_NAT_S32` | 0.3680 | 0.3333 | **0.3498** | **0.1669** | 0.3030 | 0.4914 | 0.2818 | 0.0607 | 0.0263 | `[0.3336, 0.4271]` (`U=484`) |

### Exact Factorial Attribution & Paired Document-Level Bootstrap 95% CIs (`200` resamples)
- **Data main effect ($\Delta_{\text{data}} = L01 - L00$):** Exact F1 `+0.1084` (`95% CI [+0.0881, +0.1309]`); Joint F1 `+0.1018`.
- **Mechanism main effect ($\Delta_{\text{mech}} = L10 - L00$):** Exact F1 `+0.1510` (`95% CI [+0.1355, +0.1661]`); Joint F1 `+0.0764`.
- **Mechanism gain on natural data ($L11 - L01$):** Exact F1 `+0.0342` (`95% CI [+0.0255, +0.0430]`), Precision `+0.0656`, AP `+0.0279`, ECE `0.0263` vs `0.0856` (`3.3x` lower), Joint F1 `0.1669` vs `0.1667` (`RV-G5 PASS`).
- **Interaction ($I = (L11 - L10) - (L01 - L00)$):** Exact F1 `-0.1168`; Joint F1 `-0.0762` (sub-additive because both mechanism factorization and natural supervision solve overlapping portions of `L00` synthetic collapse).

## 2. Stage L3 Mechanism Comparators, Partial-Label Loss & Quarantined `K1` Weak Lane

| Arm | Precision | Recall | Exact F1 | Joint F1 | Novel R | Oracle Type | AP | Verified FP | Boundary FP | Scope `U` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `M0_FROZEN` | 0.5215 | 0.1145 | 0.1877 | 0.0453 | 0.1287 | 0.3537 | 0.2675 | 141 | 403 | 62 |
| `M2_GEN_ABI_NAT_S32` | 0.2866 | 0.4360 | 0.3459 | 0.1781 | 0.4059 | 0.5119 | 0.2540 | 2,866 | 2,757 | 565 |
| `M4_BALANCED_NAT_S32` | 0.2883 | 0.4594 | 0.3543 | 0.1804 | 0.4283 | 0.5017 | 0.2614 | 2,929 | 2,945 | 559 |
| `M_PL_PARTIAL_LABEL_S32` | 0.2744 | 0.4451 | 0.3395 | 0.1721 | 0.4157 | 0.5126 | 0.2470 | 3,107 | 2,991 | 584 |
| `K1_WEAK_MULTICONER_LANE` | 0.1156 | 0.4024 | 0.1796 | 0.0852 | 0.4160 | 0.4199 | 0.1173 | 7,373 | 8,581 | 851 |

- **L3.3 Incomplete-Annotation & Boundary Audit:** Across natural arms, **boundary-contract overlaps** (`1,215–2,658` FPs) rival or exceed verified non-overlapping false positives (`1,190–2,408` FPs), while out-of-ontology/non-task scope mismatches `U` (`385–573` spans) shift raw precision by `+6` to `+9 pp` between $P_{\text{lo}}$ and $P_{\text{hi}}$.
- **Quarantined `K1` Weak Lane (`MultiCoNER v2`, `pos=384, neg=798`):** Evaluated strictly separately, `K1` collapses to `P=0.1156`, `eF1=0.1796`, `jF1=0.0852`, `AP=0.1173` — empirically validating LA-01R's quarantine.

## 3. Stage L4 Candidate-Conditioned Negative Supervision (`N0..N4`) & The Pos:Neg Prior Discovery

Evaluated at matched `512`-doc / `1,200`-negative budget (`pos = 3,022`, `neg = 1,200`, `pos:neg = 2.52:1`):

| Negative Policy | Pos | Neg | Precision | Recall | Exact F1 | Joint F1 | AP | Train ms |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `N0_INHERITED` | 3,022 | 1,200 | 0.2216 | 0.4798 | 0.3032 | 0.2016 | 0.2183 | 1199.4 |
| `N1_NATURAL_BACKGROUND` | 3,022 | 1,200 | 0.2320 | 0.4791 | 0.3126 | 0.2025 | 0.2489 | 1209.2 |
| `N2_CAND_CONDITIONED_PARTIAL` | 3,022 | 1,200 | 0.2150 | 0.3731 | 0.2728 | 0.1846 | 0.1831 | 1173.0 |
| `N3_HARD_CAP_DISJOINT` | 3,022 | 1,200 | 0.2193 | 0.4190 | 0.2879 | 0.1957 | 0.1975 | 1194.6 |
| `N4_SOURCE_BALANCED_MIXTURE` | 3,022 | 1,200 | 0.2150 | 0.3731 | 0.2728 | 0.1846 | 0.1831 | 1173.8 |

**Critical Negative Finding (`RV-H05 REFUTED`):** Under a fixed `1,200`-negative cap (`pos:neg = 2.52:1`), simple natural background negatives (`N1`, `eF1=0.3126`, `AP=0.2489`) beat partial-overlap-prioritized `N2`/`N4` (`eF1=0.2728`, `AP=0.1831`). Cross-stage comparison with Stage L5 (`S512` strict-seed `pos=2,048, neg=7,108`, `pos:neg = 1:3.5` -> **`eF1=0.4261, AP=0.3424`** vs `4096` full-doc `pos=24,930, neg=10,822`, `pos:neg = 2.3:1` -> `eF1=0.3507, AP=0.3030`) reveals the underlying law: **training positive-to-negative prior alignment with natural candidate prevalence ($\pi \approx 0.08$) dominates negative-sampling heuristic choice**.

## 4. Natural Boundary Compatibility Activation (`BC0` vs `BC3`)

In synthetic `DV-00A.3b-M`, `BC0` and `BC3` agreed on `8,590 / 8,590` spans (`0` diffs). On natural language (`M4_LARGE_4096`), **`BC0` and `BC3` differed on `1,607` span decisions**:
- **`BC0` (independent):** `P=0.3315`, `R=0.3723`, `eF1=0.3507`, `jF1=0.2615`, `bFP=2,658`.
- **`BC3` (pairwise compat):** `P=0.3878` (**+5.63 pp**), `R=0.3312`, `eF1=0.3573` (**+0.65 pp**), `jF1=0.2680` (**+0.65 pp**), `bFP=1,696` (**-962 boundary FPs**).
