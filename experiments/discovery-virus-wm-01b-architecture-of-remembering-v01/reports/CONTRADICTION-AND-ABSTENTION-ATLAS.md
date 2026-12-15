# Contradiction and Abstention Atlas (`SP4`, `SP6`, `AQ7`, `DR6`)

- **Campaign:** `discovery-virus-wm-01b-architecture-of-remembering-v01`
- **Source Receipts:** `receipts/DA-REG-SCREENING-SUMMARY.json`, `receipts/EXACT-OCCURRENCE-TRANSITION-LEDGER.json`

## 1. Competing-Evidence Design Lesson from `DA-REG` Screening

During `DA-REG` exploration (prior to prospective freeze), naive binary conflict gating (`has_local_conflict = active_competing_hyps > 1 || has_aq7_conflict`) caused severe over-abstention (`r` collapsed from `162` to `5` on `DR7`, `Delta Joint F1 = +0.00 pp`) because a single weak or noisy outlier in a long document froze all corrections on that surface key.

Replacing binary conflict triggers with **weighted hypothesis balance** (`runner_up_sum_cw >= conflict_ratio * top_sum_cw` with `conflict_ratio = 0.42` and `runner_up_max_cw >= 0.55`) restored full recovery while preserving abstention on genuine twin/polysemy conflicts.

## 2. Contradiction & Abstention Policies (`DR7`, Offline)

| Policy | Corpus | `r` (Rescued TP) | `l` (Lost TP) | `a` (Added FP) | `f` (Fixed FP) | Damage `D = l+a` | `Delta Joint F1 (95% CI)` |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| `SP1_NAIVE_NEAREST` | `DA-REG (326)` | 296 | 201 | 297 | 311 | 498 | `+0.61 pp [+0.09, +1.12]` |
| `SP3` / `SP7` reference: `SP4_COMPETING_ABSTENTION` | `DA-REG (326)` | 119 | 24 | 92 | 128 | 116 | `+0.64 pp [+0.48, +0.81]` |
| `SP6_CONTRADICTORY_CORRECTION` | `DA-REG (326)` | 77 | 1 | 69 | 70 | 70 | `+0.47 pp [+0.34, +0.61]` |
| `SP7_SELECTIVE_PRESERVATION` | `DA-REG (326)` | 149 | 18 | 56 | 158 | 74 | `+0.93 pp [+0.71, +1.15]` |
| `SP1_NAIVE_NEAREST` | `DA-SELECT (160)` | 94 | 70 | 114 | 97 | 184 | `+0.53 pp [-0.48, +1.55]` |
| `SP4_COMPETING_ABSTENTION` | `DA-SELECT (160)` | 46 | 18 | 44 | 48 | 62 | `+0.79 pp [+0.30, +1.32]` |
| `SP6_CONTRADICTORY_CORRECTION` | `DA-SELECT (160)` | 18 | 3 | 30 | 12 | 33 | `+0.29 pp [-0.07, +0.68]` |
| `SP7_RG3_MODULATED` | `DA-SELECT (160)` | 31 | 6 | 18 | 34 | 24 | `+0.78 pp [+0.32, +1.28]` |

## 3. Key Findings

1. **Naive nearest (`SP1`) is statistically unstable on `DA-SELECT` (`95% CI [-0.48, +1.55] pp`)** because uncontrolled injection destroys `l=70` baseline TPs and adds `a=114` FPs (`D=184`).
2. **Contradiction-aware `SP6` achieves ultra-low TP loss (`l=1` on `DA-REG`, `l=3` on `DA-SELECT`)** when overriding only low/mid-confidence local predictions contradicted by `>= 80%` witness consensus.
3. **`SP4` and `SP7_RG3` combine safety with positive 95% CIs on `DA-SELECT`:** `SP7_RG3_CONTINUOUS_MODULATED_OFFLINE` reduces damage by **`7.7x`** vs `SP1` (`D=24` vs `184`) while achieving `+0.78 pp [+0.32, +1.28]` (`100.0%` of 2,000 bootstrap draws positive).
