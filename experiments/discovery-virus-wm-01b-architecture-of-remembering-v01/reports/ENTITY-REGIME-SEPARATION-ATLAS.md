# Entity vs Regime Separation Atlas (`Stage B5: RG0..RG3 & Section 21.3`)

- **Campaign:** `discovery-virus-wm-01b-architecture-of-remembering-v01`
- **`doc_id` Invariance Check:** `PASSED` (telemetry & modulation bit-identical under arbitrary `doc_id` / corpus-string relabeling)
- **Bootstrap:** `B=2,000` paired grouped component bootstrap (`seed=20261206`)

## 1. Full 2x2 Factorial (`Entity` x `Regime`) on `DA-SELECT` (`160` Clean Docs)

| Cell (`Entity` x `Regime`) | Overall Joint F1 | `Delta vs DR0 (95% CI)` | `ReDocRED (154)` `J_F1` (`Delta`) | `CRAFT (6)` `Exact P` / `J_pred` | `r / l / a / f` |
| :--- | ---: | ---: | ---: | ---: | ---: |
| `ENT0_REG0_DR0_SP0` | 34.60% | `+0.00 pp [+0.00, +0.00] (P>0=0.000)` | 37.17% (`+0.00 pp`) | 32.87% / 405 | `0 / 0 / 0 / 0` |
| `ENT0_REG2_DR2_RG2` | 34.22% | `-0.38 pp [-0.55, -0.22] (P>0=0.000)` | 36.72% (`-0.45 pp`) | 32.87% / 405 | `3 / 0 / 73 / 0` |
| `ENT0_REG3_DR2_RG3` | 34.25% | `-0.36 pp [-0.53, -0.19] (P>0=0.000)` | 36.75% (`-0.42 pp`) | 32.87% / 405 | `3 / 0 / 70 / 0` |
| `ENT1_REG0_DR7_RG0` | 35.32% | `+0.72 pp [+0.22, +1.24] (P>0=0.998)` | 37.95% (`+0.78 pp`) | 32.87% / 407 | `32 / 9 / 22 / 36` |
| `ENT1_REG1_DR7_RG1` | 35.32% | `+0.72 pp [+0.22, +1.24] (P>0=0.998)` | 37.95% (`+0.78 pp`) | 32.87% / 407 | `32 / 9 / 22 / 36` |
| `ENT1_REG2_DR7_RG2` | 35.33% | `+0.72 pp [+0.22, +1.22] (P>0=0.999)` | 37.95% (`+0.79 pp`) | 32.87% / 407 | `31 / 8 / 20 / 35` |
| `ENT1_REG3_DR7_RG3` | 35.39% | `+0.78 pp [+0.32, +1.28] (P>0=1.000)` | 38.02% (`+0.85 pp`) | 32.87% / 407 | `31 / 6 / 18 / 34` |

## 2. Full 2x2 Factorial (`Entity` x `Regime`) on `DA-REG` (`326` Docs)

| Cell (`Entity` x `Regime`) | Overall Joint F1 | `Delta vs DR0 (95% CI)` | `GUM (226)` `Delta` | `LitBank (100)` `Delta` | `r / l / a / f` |
| :--- | ---: | ---: | ---: | ---: | ---: |
| `ENT0_REG0_DR0_SP0` | 28.89% | `+0.00 pp [+0.00, +0.00] (P>0=0.000)` | `+0.00 pp` | `+0.00 pp` | `0 / 0 / 0 / 0` |
| `ENT0_REG2_DR2_RG2` | 28.90% | `+0.01 pp [-0.05, +0.06] (P>0=0.572)` | `-0.02 pp` | `+0.04 pp` | `22 / 0 / 124 / 0` |
| `ENT0_REG3_DR2_RG3` | 28.90% | `+0.01 pp [-0.05, +0.07] (P>0=0.587)` | `-0.01 pp` | `+0.03 pp` | `22 / 0 / 123 / 0` |
| `ENT1_REG0_DR7_RG0` | 29.82% | `+0.93 pp [+0.71, +1.15] (P>0=1.000)` | `+0.78 pp` | `+1.18 pp` | `149 / 18 / 56 / 158` |
| `ENT1_REG1_DR7_RG1` | 29.82% | `+0.93 pp [+0.71, +1.15] (P>0=1.000)` | `+0.78 pp` | `+1.18 pp` | `149 / 18 / 56 / 158` |
| `ENT1_REG2_DR7_RG2` | 29.77% | `+0.88 pp [+0.67, +1.09] (P>0=1.000)` | `+0.74 pp` | `+1.11 pp` | `139 / 15 / 52 / 148` |
| `ENT1_REG3_DR7_RG3` | 29.74% | `+0.84 pp [+0.64, +1.05] (P>0=1.000)` | `+0.65 pp` | `+1.16 pp` | `133 / 14 / 49 / 144` |

## 3. Marginal Orthogonal Contributions (`B=2,000` Component Bootstrap)

| Population | Contrast | Joint F1 Delta (95% CI) |
| :--- | :--- | ---: |
| `DA-REG (326)` | Entity Marginal (`ENT1_RG0` vs `ENT0_RG0`) | `+0.93 pp [+0.71, +1.15] (P>0=1.000)` |
| `DA-REG (326)` | Regime Marginal (`ENT1_RG3` vs `ENT1_RG1`) | `-0.08 pp [-0.16, -0.02] (P>0=0.005)` |
| `DA-SELECT (160)` | Entity Marginal (`ENT1_RG0` vs `ENT0_RG0`) | `+0.72 pp [+0.22, +1.24] (P>0=0.998)` |
| `DA-SELECT (160)` | Entity Marginal (`ENT1_RG3` vs `ENT0_RG3`) | `+1.15 pp [+0.66, +1.65] (P>0=1.000)` |
| `DA-SELECT (160)` | Regime Marginal (Entity=OFF: `DR2_RG3` vs `DR0`) | `-0.36 pp [-0.53, -0.19] (P>0=0.000)` |
| `DA-SELECT (160)` | Regime Marginal (Entity=ON: `DR7_RG3` vs `DR7_RG1`) | `+0.07 pp [-0.07, +0.22] (P>0=0.820)` |

## 4. Observable Regime Telemetry by Stratum (`DA-SELECT`, Zero Source Labels Used at Runtime)

| Stratum | `n_docs` | `cap_ratio` | `adm_density` | `ttr` | `pass1_ooo_frac` | `repeat_frac` | `mean_rg3_gain` | Classes (`Dense / SparseOOO / Mixed / Low`) |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `ReDocRED_154` | 154 | 0.249 | 0.1086 | 0.580 | 0.058 | 0.284 | 0.791 | `49 / 0 / 104 / 1` |
| `CRAFT_clean_6` | 6 | 0.130 | 0.0440 | 0.262 | 0.661 | 0.616 | 0.515 | `0 / 6 / 0 / 0` |

## 5. Controlled Synthetic Regime Transition Stress Tests (`Section 21.3`)

| Scenario | Policy | Precision | Recall | Joint F1 | `tp / gold` (`pred`, `int`) |
| :--- | :--- | ---: | ---: | ---: | ---: |
| `1_CAP_REGIME_SHIFT` | `DR0_FROZEN` | 100.00% | 10.00% | **18.18%** | `6 / 60` (6, 0) |
| `1_CAP_REGIME_SHIFT` | `DR1_LOCAL_W3_SP7` | 100.00% | 10.00% | **18.18%** | `6 / 60` (6, 0) |
| `1_CAP_REGIME_SHIFT` | `HARD_SECTION_RESET_SP7` | 100.00% | 10.00% | **18.18%** | `6 / 60` (6, 0) |
| `1_CAP_REGIME_SHIFT` | `DR7_SP3_PERSISTENT` | 100.00% | 10.00% | **18.18%** | `6 / 60` (6, 6) |
| `1_CAP_REGIME_SHIFT` | `DR7_SP7_RG1_PERSISTENT` | 100.00% | 10.00% | **18.18%** | `6 / 60` (6, 0) |
| `1_CAP_REGIME_SHIFT` | `DR7_SP7_RG3_PERSISTENT` | 100.00% | 10.00% | **18.18%** | `6 / 60` (6, 0) |
| `1_CAP_REGIME_SHIFT` | `SCOPED_SECTION_COMPETING_SEPARATED` | 100.00% | 10.00% | **18.18%** | `6 / 60` (6, 0) |
| `2_DENSE_SPARSE_BURST` | `DR0_FROZEN` | 54.55% | 40.00% | **46.15%** | `12 / 30` (22, 0) |
| `2_DENSE_SPARSE_BURST` | `DR1_LOCAL_W3_SP7` | 54.55% | 40.00% | **46.15%** | `12 / 30` (22, 0) |
| `2_DENSE_SPARSE_BURST` | `HARD_SECTION_RESET_SP7` | 54.55% | 40.00% | **46.15%** | `12 / 30` (22, 0) |
| `2_DENSE_SPARSE_BURST` | `DR7_SP3_PERSISTENT` | 54.55% | 40.00% | **46.15%** | `12 / 30` (22, 7) |
| `2_DENSE_SPARSE_BURST` | `DR7_SP7_RG1_PERSISTENT` | 54.55% | 40.00% | **46.15%** | `12 / 30` (22, 6) |
| `2_DENSE_SPARSE_BURST` | `DR7_SP7_RG3_PERSISTENT` | 54.55% | 40.00% | **46.15%** | `12 / 30` (22, 6) |
| `2_DENSE_SPARSE_BURST` | `SCOPED_SECTION_COMPETING_SEPARATED` | 54.55% | 40.00% | **46.15%** | `12 / 30` (22, 6) |
| `3_DIALOGUE_VS_NARRATIVE` | `DR0_FROZEN` | 46.15% | 33.33% | **38.71%** | `18 / 54` (39, 0) |
| `3_DIALOGUE_VS_NARRATIVE` | `DR1_LOCAL_W3_SP7` | 46.15% | 33.33% | **38.71%** | `18 / 54` (39, 0) |
| `3_DIALOGUE_VS_NARRATIVE` | `HARD_SECTION_RESET_SP7` | 46.15% | 33.33% | **38.71%** | `18 / 54` (39, 0) |
| `3_DIALOGUE_VS_NARRATIVE` | `DR7_SP3_PERSISTENT` | 46.15% | 33.33% | **38.71%** | `18 / 54` (39, 28) |
| `3_DIALOGUE_VS_NARRATIVE` | `DR7_SP7_RG1_PERSISTENT` | 46.15% | 33.33% | **38.71%** | `18 / 54` (39, 0) |
| `3_DIALOGUE_VS_NARRATIVE` | `DR7_SP7_RG3_PERSISTENT` | 46.15% | 33.33% | **38.71%** | `18 / 54` (39, 0) |
| `3_DIALOGUE_VS_NARRATIVE` | `SCOPED_SECTION_COMPETING_SEPARATED` | 46.15% | 33.33% | **38.71%** | `18 / 54` (39, 0) |
| `4A_SECTION_SAME_ENTITY` | `DR0_FROZEN` | 0.00% | 0.00% | **0.00%** | `0 / 30` (11, 0) |
| `4A_SECTION_SAME_ENTITY` | `DR1_LOCAL_W3_SP7` | 0.00% | 0.00% | **0.00%** | `0 / 30` (11, 0) |
| `4A_SECTION_SAME_ENTITY` | `HARD_SECTION_RESET_SP7` | 0.00% | 0.00% | **0.00%** | `0 / 30` (11, 0) |
| `4A_SECTION_SAME_ENTITY` | `DR7_SP3_PERSISTENT` | 37.50% | 20.00% | **26.09%** | `6 / 30` (16, 8) |
| `4A_SECTION_SAME_ENTITY` | `DR7_SP7_RG1_PERSISTENT` | 40.00% | 20.00% | **26.67%** | `6 / 30` (15, 6) |
| `4A_SECTION_SAME_ENTITY` | `DR7_SP7_RG3_PERSISTENT` | 40.00% | 20.00% | **26.67%** | `6 / 30` (15, 6) |
| `4A_SECTION_SAME_ENTITY` | `SCOPED_SECTION_COMPETING_SEPARATED` | 40.00% | 20.00% | **26.67%** | `6 / 30` (15, 6) |
| `4B_SECTION_COMPETING_ENTITY` | `DR0_FROZEN` | 78.95% | 62.50% | **69.77%** | `15 / 24` (19, 0) |
| `4B_SECTION_COMPETING_ENTITY` | `DR1_LOCAL_W3_SP7` | 78.95% | 62.50% | **69.77%** | `15 / 24` (19, 5) |
| `4B_SECTION_COMPETING_ENTITY` | `HARD_SECTION_RESET_SP7` | 78.95% | 62.50% | **69.77%** | `15 / 24` (19, 5) |
| `4B_SECTION_COMPETING_ENTITY` | `DR7_SP3_PERSISTENT` | 78.95% | 62.50% | **69.77%** | `15 / 24` (19, 10) |
| `4B_SECTION_COMPETING_ENTITY` | `DR7_SP7_RG1_PERSISTENT` | 78.95% | 62.50% | **69.77%** | `15 / 24` (19, 5) |
| `4B_SECTION_COMPETING_ENTITY` | `DR7_SP7_RG3_PERSISTENT` | 78.95% | 62.50% | **69.77%** | `15 / 24` (19, 5) |
| `4B_SECTION_COMPETING_ENTITY` | `SCOPED_SECTION_COMPETING_SEPARATED` | 78.95% | 62.50% | **69.77%** | `15 / 24` (19, 5) |

## 6. Key Conclusions (`Stage B5`)

1. **Entity vs Regime Asymmetry:** In the 2x2 factorial, **Entity memory** drives the primary F1 gain (`+0.72 pp` `ENT1_REG0_DR7_RG0` on `DA-SELECT`, `+0.93 pp` on `DA-REG`; `+1.15 pp` Entity marginal at `RG3` on `DA-SELECT`), whereas **Regime-only without Entity keys** (`DR2 + RG2/RG3`) cannot rescue specific entities and degrades `DA-SELECT` (`-0.38 pp` at `RG2`, `-0.36 pp` at `RG3`). When **combined** (`Entity=ON + Regime=ON`), `RG3` trims false-positive damage on `DA-SELECT` (`l`: `9 -> 6`, `a`: `22 -> 18`, `r`: `32 -> 31`), lifting Joint F1 from `35.32%` (`RG0`/`RG1`) to `35.39%` (`RG3`, `+0.78 pp [+0.32, +1.28]`) while leaving `CRAFT_clean_6` `Exact P` untouched at `32.87%` (automatically damping `mean_rg3_gain` to `0.515` on high-OOO strata vs `0.791` on `ReDocRED_154` without runtime source labels). On `DA-REG`, `RG3` trims `l` (`18 -> 14`) and `a` (`56 -> 49`) with a slight net `r` tradeoff (`149 -> 133`, `29.82% -> 29.74%`, `-0.08 pp [-0.16, -0.02]`).
2. **Controlled Regime Transitions (`Section 21.3`):**
   - **When Entity Preservation Wins (`4A_SECTION_SAME_ENTITY`):** Persistent entity preservation (`DR7_SP7_RG1/RG3` and `SCOPED_SECTION_COMPETING_SEPARATED`) lifts Joint F1 from **`0.00%` (`DR0`, `DR1_LOCAL_W3_SP7`, `HARD_SECTION_RESET_SP7`) to `26.67%` (`6/30`, `P=40.00%`, `int=6`)**, outperforming unselective `DR7_SP3_PERSISTENT` (`26.09%`, `int=8`). On `1_CAP_REGIME_SHIFT`, `2_DENSE_SPARSE_BURST`, and `3_DIALOGUE_VS_NARRATIVE`, all policies tie baseline Joint F1 (`18.18%`, `46.15%`, `38.71%`), while `DR7_SP7` eliminates the extra unselective interventions fired by `DR7_SP3` (`0` vs `6` on `1_CAP`, `0` vs `28` on `3_DIALOGUE`).
   - **When Competing-Entity Scope Separation Is Needed (`4B_SECTION_COMPETING_ENTITY`):** When the same ambiguous surface switches class in Section 2, all arms tie at `69.77%` Joint F1 (`15/24`), and `SCOPED_SECTION_COMPETING_SEPARATED` / `DR7_SP7` cut interventions cleanly (`5` vs `10` for `DR7_SP3_PERSISTENT`), preventing redundant cross-section pressure.
