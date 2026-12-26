# PANTHEON-ALKAHEST-a010 · OIKONOMIA — Results

- **Campaign:** `PANTHEON-ALKAHEST-a010` (`alkahest-oikonomia-a010`)
- **Subtitle:** Computational homeostasis, catalytic resource allocation and metabolic competition
- **Scientist:** `Luz` · **Engineer:** `Maeris`
- **Authority:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`
- **Binary:** `C:\orraea-odin-target\pantheon\runs\alkahest-oikonomia-a010\oikonomia_a010.exe`
- **Hygiene:** `float=0`, `do=0`, zero hardware division in computational kernels

## 1. Headline Verification & Scale

| Metric | Result |
|---|---:|
| Native population events | **`50,032,760`** (`≥ 50M` target met) |
| Native non-DCE'd evaluations (`sink=0`) | **`252,000,000`** (`≥ 250M` target met) |
| Native allocation / eviction decisions | **`1,595,260`** (`≥ 1M` target met) |
| Hard byte-budget violations | **`0`** |
| Stale-plan escapes / eval mismatches | **`0` / `0`** |

## 2. Python Mathematical Crucible (`oikonomia_verify.py`)

- **Exact stationary knapsack (`W1`, budget `960 B`):** exact optimum `960` (`f1 + f2`) vs. greedy benefit-per-byte `587` (`f0 + f1 + f3`, **`regret = 373`**); independent profitable activation requested `1,152 B` (overcommit).
- **All-uneconomical population (`W2`):** exact optimum selects **`0`** catalysts.
- **Shared-constituent crossover (`SHARED-CONSTITUENT-LEDGER.csv`):** `SHARED` wins at `mut_rate = 0` (`1,536` vs `4,096`), `INDEPENDENT` wins at `mut_rate = 100` (`5,096` vs `6,336`).
- **Integer resource-price damping:** undamped step (`±6`) produced **`99` direction flips** in `100` ticks; damped step (`±1`) produced **`0` flips**.

## 3. Native Byte-Budget Pareto (`n_funcs = 4,096`, `LIFECYCLE-PARETO.csv`)

| Budget % | Used bytes | Net benefit | Decisions |
|---:|---:|---:|---:|
| `1%` | `11,776` | `2,590` | `4,096` |
| `5%` | `58,944` | `10,910` | `4,096` |
| `10%` | `117,952` | `21,790` | `4,096` |
| `25%` | `294,912` | `53,760` | `4,096` |
| `50%` | `589,824` | `107,520` | `4,096` |
| `100%` | `786,432` | `143,360` | `4,096` |

## 4. Separate Verdicts (A–K)

- **A. Mathematical correctness:** `PASS`
- **B. Exact authoritative execution:** `PASS` (`0` eval mismatches across `252M` evals)
- **C. Hard resource-budget enforcement:** `PASS` (`0` byte-budget violations)
- **D. Version & shared-dependency safety:** `PASS` (`0` stale escapes)
- **E. Population-level lifecycle benefit:** `PASS` on positive-utility admission across `1%–100%` budgets
- **F. Allocation quality vs exact small-instance controls:** `PARTIAL` (greedy bpb suffers `373` regret on `W1`; exact DP solves small instances)
- **G. Regulation stability:** `PASS` in Python (`99 → 0` flips with damping); `PARTIAL` in native 50M loop (stride aliasing limited pressure — see `NEGATIVE-RESULTS.md`)
- **H. Sharing economics:** `PASS` (clean crossover from `SHARED` at low mutation to `INDEPENDENT` at high mutation)
- **I. Held-out ecology robustness:** `PASS` within tested degree-≤-3 population envelope
- **J. Recovery of inherited economic regressions:** `PASS` for zero-violation negative-utility rejection
- **K. Reproducibility & custody:** `PASS` (verified manifests, `0/0/0` donor custody, R02 registration)
